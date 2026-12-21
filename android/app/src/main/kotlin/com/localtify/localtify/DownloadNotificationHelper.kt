package com.localtify.localtify

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.os.Build
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import java.lang.ref.WeakReference

class DownloadCancelReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == DownloadNotificationHelper.ACTION_CANCEL_DOWNLOAD) {
            val taskId = intent.getStringExtra(DownloadNotificationHelper.EXTRA_TASK_ID)
            DownloadNotificationHelper.handleCancelAction(context, taskId)
        }
    }
}

object DownloadNotificationHelper {
    private const val CHANNEL_ID = "com.localtify.downloads"
    private const val CHANNEL_NAME = "Localtify Downloads"
    private const val PROGRESS_NOTIFICATION_ID = 4101
    private const val DONE_NOTIFICATION_ID = 4102
    const val ACTION_CANCEL_DOWNLOAD = "com.localtify.action.CANCEL_DOWNLOAD"
    const val EXTRA_TASK_ID = "task_id"

    private const val ACCENT_GREEN = 0xFF1DB954.toInt()
    private const val MIN_UPDATE_INTERVAL_MS = 350L

    @Volatile
    private var lastUpdateAtMs: Long = 0L

    @Volatile
    private var lastPercent: Int = -1

    @Volatile
    private var activeTaskId: String? = null

    @Volatile
    private var cancelHandlerRef: WeakReference<((String) -> Unit)>? = null

    fun registerCancelHandler(handler: (String) -> Unit) {
        cancelHandlerRef = WeakReference(handler)
    }

    fun handleCancelAction(context: Context, taskId: String?) {
        val target = taskId?.takeIf { it.isNotBlank() } ?: activeTaskId
        if (!target.isNullOrBlank()) {
            cancelHandlerRef?.get()?.invoke(target)
        }
        clearProgress(context)
    }

    private fun ensureChannel(context: Context): NotificationManager? {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val existing = manager.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    CHANNEL_NAME,
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "Shows progress for active yt-dlp audio downloads"
                    setShowBadge(false)
                    enableLights(false)
                    enableVibration(false)
                    setSound(null, null)
                }
                manager.createNotificationChannel(channel)
            }
        }
        return manager
    }

    private fun canPostNotifications(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
        } else {
            true
        }
    }

    private fun openAppIntent(context: Context): PendingIntent {
        val launch = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        return PendingIntent.getActivity(
            context,
            0,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun showProgress(
        context: Context,
        taskId: String,
        title: String,
        detail: String,
        percent: Int,
        indeterminate: Boolean,
        force: Boolean = false,
    ) {
        if (!canPostNotifications(context)) return
        val clamped = percent.coerceIn(0, 100)
        val now = SystemClock.uptimeMillis()
        val taskChanged = taskId != activeTaskId
        if (!force && !taskChanged && !indeterminate) {
            val elapsed = now - lastUpdateAtMs
            if (clamped == lastPercent && elapsed < 1000L) return
            if (elapsed < MIN_UPDATE_INTERVAL_MS && clamped < 100) return
        }
        activeTaskId = taskId
        lastUpdateAtMs = now
        lastPercent = if (indeterminate) -1 else clamped

        val manager = ensureChannel(context) ?: return
        val cancelIntent = Intent(context, DownloadCancelReceiver::class.java).apply {
            action = ACTION_CANCEL_DOWNLOAD
            putExtra(EXTRA_TASK_ID, taskId)
        }
        val cancelPendingIntent = PendingIntent.getBroadcast(
            context,
            1,
            cancelIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setColor(ACCENT_GREEN)
            .setContentTitle(title.ifBlank { "Downloading audio..." })
            .setContentText(detail)
            .setSubText("Localtify")
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setContentIntent(openAppIntent(context))
            .setProgress(100, if (indeterminate) 0 else clamped, indeterminate)
            .addAction(0, "Cancel", cancelPendingIntent)

        try {
            manager.notify(PROGRESS_NOTIFICATION_ID, builder.build())
        } catch (_: SecurityException) {
            // Permission revoked at runtime; ignore cleanly.
        }
    }

    fun showFinished(
        context: Context,
        title: String,
        message: String,
        isError: Boolean = false,
    ) {
        clearProgress(context)
        if (!canPostNotifications(context)) return
        val manager = ensureChannel(context) ?: return

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_localtify)
            .setColor(if (isError) Color.parseColor("#FF5252") else ACCENT_GREEN)
            .setContentTitle(title)
            .setContentText(message)
            .setStyle(NotificationCompat.BigTextStyle().bigText(message))
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(openAppIntent(context))

        try {
            manager.notify(DONE_NOTIFICATION_ID, builder.build())
        } catch (_: SecurityException) {
        }
    }

    fun clearProgress(context: Context) {
        activeTaskId = null
        lastPercent = -1
        lastUpdateAtMs = 0L
        try {
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            manager?.cancel(PROGRESS_NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }
}
