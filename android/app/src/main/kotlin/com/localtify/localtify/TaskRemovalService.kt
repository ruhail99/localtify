package com.localtify.localtify

import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.util.Log
import com.ryanheise.audioservice.AudioService

/**
 * Lightweight non-foreground service whose sole job is receiving [onTaskRemoved]
 * reliably when the user removes Localtify from Recents (swipe or Clear All).
 *
 * On Android 14-16 and OEM skins such as OriginOS, active `mediaPlayback`
 * foreground services are often spared from `stopWithTask="true"` and may not
 * receive [onTaskRemoved] before the task disappears. A plain started service
 * receives [onTaskRemoved] consistently without affecting background playback
 * during Home / screen-off / app switching.
 */
class TaskRemovalService : Service() {

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        Log.i(TAG, "onTaskRemoved received; stopping playback and clearing notifications")
        val handler = onTaskRemovedHandler
        if (handler != null) {
            try {
                handler.invoke()
            } catch (e: Exception) {
                Log.w(TAG, "Error invoking Dart onTaskRemoved callback", e)
            }
            // Give Dart a brief window to flush listen time and save state before
            // tearing down AudioService (and disposing the FlutterEngine/ExoPlayer).
            scheduleHardStop(applicationContext, delayMs = 250L)
        } else {
            performHardStop(applicationContext)
        }
        stopSelf()
        super.onTaskRemoved(rootIntent)
    }

    companion object {
        private const val TAG = "LocaltifyAudio"
        private const val AUDIO_SERVICE_NOTIFICATION_ID = 1124

        private val mainHandler = Handler(Looper.getMainLooper())

        @Volatile
        var onTaskRemovedHandler: (() -> Unit)? = null

        @Volatile
        private var pendingStopRunnable: Runnable? = null

        fun start(context: Context) {
            cancelPendingStop()
            try {
                val appContext = context.applicationContext
                appContext.startService(Intent(appContext, TaskRemovalService::class.java))
            } catch (e: Exception) {
                Log.w(TAG, "Unable to start TaskRemovalService", e)
            }
        }

        fun cancelPendingStop() {
            pendingStopRunnable?.let { runnable ->
                mainHandler.removeCallbacks(runnable)
                pendingStopRunnable = null
            }
        }

        private fun scheduleHardStop(context: Context, delayMs: Long) {
            cancelPendingStop()
            val appContext = context.applicationContext
            val runnable = Runnable {
                pendingStopRunnable = null
                performHardStop(appContext)
            }
            pendingStopRunnable = runnable
            mainHandler.postDelayed(runnable, delayMs)
        }

        private fun performHardStop(context: Context) {
            Log.i(TAG, "performHardStop: stopping AudioService and cancelling notifications")
            try {
                context.stopService(Intent(context, AudioService::class.java))
            } catch (e: Exception) {
                Log.w(TAG, "Error stopping AudioService", e)
            }
            try {
                val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                nm?.cancel(AUDIO_SERVICE_NOTIFICATION_ID)
            } catch (e: Exception) {
                Log.w(TAG, "Error cancelling media notification", e)
            }
            DownloadNotificationHelper.clearProgress(context)
        }
    }
}
