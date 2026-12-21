package com.localtify.localtify

import android.media.MediaMetadataRetriever
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

object Mp3TagHelper {
    private val replacedFrameIds = setOf("TIT2", "TPE1", "TALB", "TCON")

    /**
     * Rewrites ID3v2 text frames (TIT2, TPE1, TALB, TCON) into [outputFile] while
     * preserving APIC artwork and all other frames intact.
     * Supports MP3s with no ID3v2 tag, ID3v2.3, and ID3v2.4 (without unsync/ext/footer flags).
     */
    fun writeTagsToFile(
        sourceMp3: File,
        outputFile: File,
        title: String,
        artist: String,
        album: String,
        genre: String?,
    ): Boolean {
        if (!sourceMp3.exists() || sourceMp3.length() == 0L) return false
        return try {
            val header = ByteArray(10)
            val audioOffset: Long
            val majorVersion: Int
            val minorVersion: Int
            val flags: Int
            val keptFrames = ByteArrayOutputStream()

            FileInputStream(sourceMp3).use { input ->
                val headerRead = input.read(header)
                val hasId3 = headerRead == 10 &&
                    header[0] == 'I'.code.toByte() &&
                    header[1] == 'D'.code.toByte() &&
                    header[2] == '3'.code.toByte()

                if (hasId3) {
                    majorVersion = header[3].toInt() and 0xFF
                    minorVersion = header[4].toInt() and 0xFF
                    flags = header[5].toInt() and 0xFF
                    if ((majorVersion != 3 && majorVersion != 4) || (flags and 0xD0) != 0) {
                        return false
                    }
                    val tagSize = decodeSyncSafe(header, 6) ?: return false
                    if (tagSize < 0 || 10L + tagSize > sourceMp3.length()) return false
                    val body = ByteArray(tagSize)
                    if (!readFully(input, body)) return false
                    if (!filterOutTextFrames(body, majorVersion, keptFrames)) return false
                    audioOffset = 10L + tagSize
                } else {
                    majorVersion = 3
                    minorVersion = 0
                    flags = 0
                    audioOffset = 0L
                }
            }

            val newFrames = ByteArrayOutputStream()
            val cleanTitle = title.trim()
            val cleanArtist = artist.trim()
            val cleanAlbum = album.trim()
            val cleanGenre = genre?.trim().orEmpty()

            if (cleanTitle.isNotEmpty()) {
                newFrames.write(buildTextFrame("TIT2", cleanTitle, majorVersion))
            }
            if (cleanArtist.isNotEmpty()) {
                newFrames.write(buildTextFrame("TPE1", cleanArtist, majorVersion))
            }
            if (cleanAlbum.isNotEmpty()) {
                newFrames.write(buildTextFrame("TALB", cleanAlbum, majorVersion))
            }
            if (cleanGenre.isNotEmpty()) {
                newFrames.write(buildTextFrame("TCON", cleanGenre, majorVersion))
            }
            keptFrames.writeTo(newFrames)

            val bodyBytes = newFrames.toByteArray()
            val newHeader = ByteArray(10).apply {
                this[0] = 'I'.code.toByte()
                this[1] = 'D'.code.toByte()
                this[2] = '3'.code.toByte()
                this[3] = majorVersion.toByte()
                this[4] = minorVersion.toByte()
                this[5] = flags.toByte()
                encodeSyncSafe(bodyBytes.size, this, 6)
            }

            FileOutputStream(outputFile).use { out ->
                out.write(newHeader)
                out.write(bodyBytes)
                FileInputStream(sourceMp3).use { input ->
                    skipFully(input, audioOffset)
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buffer)
                        if (n <= 0) break
                        out.write(buffer, 0, n)
                    }
                }
            }

            if (!verifyReadable(outputFile, cleanTitle)) {
                outputFile.delete()
                return false
            }
            true
        } catch (_: Exception) {
            outputFile.delete()
            false
        }
    }

    private fun verifyReadable(file: File, expectedTitle: String): Boolean {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            val actualTitle = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_TITLE)
            expectedTitle.isEmpty() || actualTitle == expectedTitle
        } catch (_: Exception) {
            false
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun filterOutTextFrames(
        body: ByteArray,
        majorVersion: Int,
        out: ByteArrayOutputStream,
    ): Boolean {
        var pos = 0
        while (pos + 10 <= body.size) {
            if (body[pos] == 0.toByte()) break
            val frameId = String(body, pos, 4, Charsets.ISO_8859_1)
            val frameSize = if (majorVersion == 4) {
                decodeSyncSafe(body, pos + 4) ?: return false
            } else {
                decodeBigEndian(body, pos + 4)
            }
            if (frameSize < 0 || pos + 10 + frameSize > body.size) return false
            val totalLen = 10 + frameSize
            if (frameId !in replacedFrameIds) {
                out.write(body, pos, totalLen)
            }
            pos += totalLen
        }
        return true
    }

    private fun buildTextFrame(frameId: String, text: String, majorVersion: Int): ByteArray {
        val encodingByte: Byte
        val textBytes: ByteArray
        if (majorVersion == 4) {
            // ID3v2.4 supports UTF-8 natively.
            encodingByte = 0x03
            textBytes = text.toByteArray(Charsets.UTF_8)
        } else {
            // ID3v2.3 uses UTF-16LE with BOM for full Unicode (Hindi/Punjabi/Urdu/emoji) support.
            encodingByte = 0x01
            val rawUtf16 = text.toByteArray(Charsets.UTF_16LE)
            textBytes = ByteArray(2 + rawUtf16.size)
            textBytes[0] = 0xFF.toByte()
            textBytes[1] = 0xFE.toByte()
            System.arraycopy(rawUtf16, 0, textBytes, 2, rawUtf16.size)
        }
        val payloadLen = 1 + textBytes.size
        val frame = ByteArray(10 + payloadLen)
        val idBytes = frameId.toByteArray(Charsets.ISO_8859_1)
        System.arraycopy(idBytes, 0, frame, 0, 4)
        if (majorVersion == 4) {
            encodeSyncSafe(payloadLen, frame, 4)
        } else {
            encodeBigEndian(payloadLen, frame, 4)
        }
        frame[8] = 0
        frame[9] = 0
        frame[10] = encodingByte
        System.arraycopy(textBytes, 0, frame, 11, textBytes.size)
        return frame
    }

    private fun decodeSyncSafe(bytes: ByteArray, offset: Int): Int? {
        val b0 = bytes[offset].toInt() and 0xFF
        val b1 = bytes[offset + 1].toInt() and 0xFF
        val b2 = bytes[offset + 2].toInt() and 0xFF
        val b3 = bytes[offset + 3].toInt() and 0xFF
        if (b0 >= 0x80 || b1 >= 0x80 || b2 >= 0x80 || b3 >= 0x80) return null
        return (b0 shl 21) or (b1 shl 14) or (b2 shl 7) or b3
    }

    private fun encodeSyncSafe(value: Int, out: ByteArray, offset: Int) {
        out[offset] = ((value shr 21) and 0x7F).toByte()
        out[offset + 1] = ((value shr 14) and 0x7F).toByte()
        out[offset + 2] = ((value shr 7) and 0x7F).toByte()
        out[offset + 3] = (value and 0x7F).toByte()
    }

    private fun decodeBigEndian(bytes: ByteArray, offset: Int): Int {
        val b0 = bytes[offset].toInt() and 0xFF
        val b1 = bytes[offset + 1].toInt() and 0xFF
        val b2 = bytes[offset + 2].toInt() and 0xFF
        val b3 = bytes[offset + 3].toInt() and 0xFF
        if (b0 >= 0x80) return -1
        return (b0 shl 24) or (b1 shl 16) or (b2 shl 8) or b3
    }

    private fun encodeBigEndian(value: Int, out: ByteArray, offset: Int) {
        out[offset] = ((value shr 24) and 0xFF).toByte()
        out[offset + 1] = ((value shr 16) and 0xFF).toByte()
        out[offset + 2] = ((value shr 8) and 0xFF).toByte()
        out[offset + 3] = (value and 0xFF).toByte()
    }

    private fun readFully(input: FileInputStream, dest: ByteArray): Boolean {
        var total = 0
        while (total < dest.size) {
            val n = input.read(dest, total, dest.size - total)
            if (n <= 0) return false
            total += n
        }
        return true
    }

    private fun skipFully(input: FileInputStream, count: Long) {
        var remaining = count
        while (remaining > 0) {
            val skipped = input.skip(remaining)
            if (skipped > 0) {
                remaining -= skipped
            } else {
                if (input.read() == -1) break
                remaining--
            }
        }
    }
}
