package com.localtify.localtify

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream

object Mp3ArtworkHelper {
    private const val MAX_ARTWORK_DIM = 800
    private const val JPEG_QUALITY = 88

    fun hasEmbeddedArtwork(file: File): Boolean {
        if (!file.exists() || file.length() == 0L) return false
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(file.absolutePath)
            val pic = retriever.embeddedPicture
            pic != null && pic.isNotEmpty()
        } catch (_: Exception) {
            false
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    fun convertImageToJpeg(imageFile: File, maxDim: Int = MAX_ARTWORK_DIM): ByteArray? {
        if (!imageFile.exists() || imageFile.length() == 0L) return null
        return try {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(imageFile.absolutePath, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

            var sampleSize = 1
            while (bounds.outWidth / sampleSize > maxDim * 2 ||
                bounds.outHeight / sampleSize > maxDim * 2
            ) {
                sampleSize *= 2
            }

            val opts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
            val decoded = BitmapFactory.decodeFile(imageFile.absolutePath, opts) ?: return null
            val scaled = if (decoded.width > maxDim || decoded.height > maxDim) {
                val ratio = minOf(
                    maxDim.toFloat() / decoded.width.toFloat(),
                    maxDim.toFloat() / decoded.height.toFloat(),
                )
                val targetW = maxOf(1, (decoded.width * ratio).toInt())
                val targetH = maxOf(1, (decoded.height * ratio).toInt())
                Bitmap.createScaledBitmap(decoded, targetW, targetH, true).also {
                    if (it !== decoded) decoded.recycle()
                }
            } else {
                decoded
            }

            try {
                ByteArrayOutputStream().use { out ->
                    if (!scaled.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)) {
                        return null
                    }
                    out.toByteArray()
                }
            } finally {
                scaled.recycle()
            }
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Builds a new MP3 at [outputFile] containing [jpegBytes] as an ID3v2 APIC front-cover frame.
     * Supports files with no ID3v2 tag, ID3v2.3 tags, and ID3v2.4 tags (without unsync/ext/footer flags).
     * Verifies the resulting file with [MediaMetadataRetriever] before returning true.
     */
    fun embedJpegIntoMp3ToFile(
        sourceMp3: File,
        jpegBytes: ByteArray,
        outputFile: File,
    ): Boolean {
        if (!sourceMp3.exists() || jpegBytes.isEmpty()) return false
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
                    // Skip unsynchronized, extended-header, or footer tags to avoid corrupting frames.
                    if ((majorVersion != 3 && majorVersion != 4) || (flags and 0xD0) != 0) {
                        return false
                    }
                    val tagSize = decodeSyncSafe(header, 6) ?: return false
                    if (tagSize < 0 || 10L + tagSize > sourceMp3.length()) return false
                    val body = ByteArray(tagSize)
                    if (!readFully(input, body)) return false
                    if (!filterOutApicFrames(body, majorVersion, keptFrames)) return false
                    audioOffset = 10L + tagSize
                } else {
                    majorVersion = 3
                    minorVersion = 0
                    flags = 0
                    audioOffset = 0L
                }
            }

            val apicFrame = buildApicFrame(jpegBytes, majorVersion)
            val newBodySize = keptFrames.size() + apicFrame.size
            val newHeader = ByteArray(10).apply {
                this[0] = 'I'.code.toByte()
                this[1] = 'D'.code.toByte()
                this[2] = '3'.code.toByte()
                this[3] = majorVersion.toByte()
                this[4] = minorVersion.toByte()
                this[5] = flags.toByte()
                encodeSyncSafe(newBodySize, this, 6)
            }

            FileOutputStream(outputFile).use { out ->
                out.write(newHeader)
                keptFrames.writeTo(out)
                out.write(apicFrame)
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

            if (!hasEmbeddedArtwork(outputFile)) {
                outputFile.delete()
                return false
            }
            true
        } catch (_: Exception) {
            outputFile.delete()
            false
        }
    }

    private fun filterOutApicFrames(
        body: ByteArray,
        majorVersion: Int,
        out: ByteArrayOutputStream,
    ): Boolean {
        var pos = 0
        while (pos + 10 <= body.size) {
            // Padding starts at the first zero byte.
            if (body[pos] == 0.toByte()) break
            val frameId = String(body, pos, 4, Charsets.ISO_8859_1)
            val frameSize = if (majorVersion == 4) {
                decodeSyncSafe(body, pos + 4) ?: return false
            } else {
                decodeBigEndian(body, pos + 4)
            }
            if (frameSize < 0 || pos + 10 + frameSize > body.size) return false
            val totalFrameLen = 10 + frameSize
            if (frameId != "APIC") {
                out.write(body, pos, totalFrameLen)
            }
            pos += totalFrameLen
        }
        return true
    }

    private fun buildApicFrame(jpegBytes: ByteArray, majorVersion: Int): ByteArray {
        val mimeBytes = "image/jpeg".toByteArray(Charsets.ISO_8859_1)
        // encoding (1) + mime + NUL (1) + picture type front cover (1) + empty desc NUL (1) + image bytes
        val payloadLen = 1 + mimeBytes.size + 1 + 1 + 1 + jpegBytes.size
        val frame = ByteArray(10 + payloadLen)
        frame[0] = 'A'.code.toByte()
        frame[1] = 'P'.code.toByte()
        frame[2] = 'I'.code.toByte()
        frame[3] = 'C'.code.toByte()
        if (majorVersion == 4) {
            encodeSyncSafe(payloadLen, frame, 4)
        } else {
            encodeBigEndian(payloadLen, frame, 4)
        }
        frame[8] = 0
        frame[9] = 0
        var offset = 10
        frame[offset++] = 0x00 // ISO-8859-1
        System.arraycopy(mimeBytes, 0, frame, offset, mimeBytes.size)
        offset += mimeBytes.size
        frame[offset++] = 0x00 // mime terminator
        frame[offset++] = 0x03 // Cover (front)
        frame[offset++] = 0x00 // empty description terminator
        System.arraycopy(jpegBytes, 0, frame, offset, jpegBytes.size)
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
