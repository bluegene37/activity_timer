// Gene - Dec, 26, 2026: silent ongoing lock-screen chronometer notification for active timers on Android
package dev.genexis.activitytimer

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

object LiveTimerNotificationManager {
  const val CHANNEL_ID = "activity_timer_live_surface"
  const val NOTIFICATION_ID = 99001

  private const val REQUEST_OPEN = 99100
  private const val REQUEST_TOGGLE_PAUSE = 99101
  private const val REQUEST_EXTEND = 99102
  private const val REQUEST_STOP = 99103

  fun ensureChannel(context: Context) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
      return
    }
    val manager =
      context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
    val existing = manager.getNotificationChannel(CHANNEL_ID)
    if (existing != null) {
      return
    }
    val channel =
      NotificationChannel(
        CHANNEL_ID,
        "Live Timer",
        NotificationManager.IMPORTANCE_LOW,
      ).apply {
        description = "Live countdown banner on the lock screen and notification shade"
        setShowBadge(false)
        setSound(null, null)
        enableVibration(false)
        lockscreenVisibility = Notification.VISIBILITY_PUBLIC
      }
    manager.createNotificationChannel(channel)
  }

  fun upsert(context: Context, payload: Map<String, Any?>) {
    try {
      ensureChannel(context)
      val manager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return

      val sessionType = (payload["sessionType"] as? String) ?: "activity"
      val sessionId = (payload["sessionId"] as? String) ?: ""
      val title = (payload["title"] as? String)?.ifBlank { "Activity Timer" } ?: "Activity Timer"
      val subtitle = (payload["subtitle"] as? String) ?: ""
      val endsAtMs = (payload["endsAtEpochMs"] as? Number)?.toLong()
      val remainingSec = ((payload["remainingSeconds"] as? Number)?.toInt() ?: 0).coerceAtLeast(0)
      val isPaused = (payload["isPaused"] as? Boolean) ?: false
      val accentHex = (payload["accentHex"] as? Number)?.toInt() ?: 0xFF4A6FFF.toInt()
      val supportsExtend = (payload["supportsExtend"] as? Boolean) ?: false

      val openIntent =
        Intent(context, MainActivity::class.java).apply {
          action = MainActivity.ACTION_LIVE_SURFACE
          flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
          putExtra(MainActivity.EXTRA_ACTION, "open_session")
          putExtra(MainActivity.EXTRA_SESSION_TYPE, sessionType)
          putExtra(MainActivity.EXTRA_SESSION_ID, sessionId)
        }
      val openPending =
        PendingIntent.getActivity(
          context,
          REQUEST_OPEN,
          openIntent,
          PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

      val builder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
          Notification.Builder(context, CHANNEL_ID)
        } else {
          @Suppress("DEPRECATION")
          Notification.Builder(context)
        }

      val contentText =
        if (isPaused) {
          val frozen = formatClock(remainingSec)
          if (subtitle.isNotBlank()) "Paused · $frozen · $subtitle" else "Paused · $frozen"
        } else {
          subtitle.ifBlank { "Running" }
        }

      builder
        .setSmallIcon(R.drawable.ic_stat_timer)
        .setContentTitle(title)
        .setContentText(contentText)
        .setOngoing(true)
        .setOnlyAlertOnce(true)
        .setVisibility(Notification.VISIBILITY_PUBLIC)
        .setCategory(Notification.CATEGORY_PROGRESS)
        .setColor(accentHex)
        .setContentIntent(openPending)

      if (!isPaused && endsAtMs != null && endsAtMs > System.currentTimeMillis()) {
        builder.setShowWhen(true)
        builder.setWhen(endsAtMs)
        builder.setUsesChronometer(true)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
          builder.setChronometerCountDown(true)
        }
      } else {
        builder.setUsesChronometer(false)
        builder.setShowWhen(false)
      }

      // Action 1: Pause / Resume
      val pauseAction =
        buildAction(
          context = context,
          requestCode = REQUEST_TOGGLE_PAUSE,
          label = if (isPaused) "Resume" else "Pause",
          actionName = "toggle_pause",
          sessionType = sessionType,
          sessionId = sessionId,
        )
      builder.addAction(pauseAction)

      // Action 2: +1m (Activity & Interval)
      if (supportsExtend) {
        builder.addAction(
          buildAction(
            context = context,
            requestCode = REQUEST_EXTEND,
            label = "+1m",
            actionName = "extend_1m",
            sessionType = sessionType,
            sessionId = sessionId,
          ),
        )
      }

      // Action 3: Stop
      builder.addAction(
        buildAction(
          context = context,
          requestCode = REQUEST_STOP,
          label = "Stop",
          actionName = "stop_session",
          sessionType = sessionType,
          sessionId = sessionId,
        ),
      )

      manager.notify(NOTIFICATION_ID, builder.build())
    } catch (_: SecurityException) {
      // POST_NOTIFICATIONS denied on Android 13+; degrade cleanly.
    } catch (_: Throwable) {}
  }

  fun cancel(context: Context) {
    try {
      val manager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
      manager.cancel(NOTIFICATION_ID)
    } catch (_: Throwable) {}
  }

  @Suppress("DEPRECATION")
  private fun buildAction(
    context: Context,
    requestCode: Int,
    label: String,
    actionName: String,
    sessionType: String,
    sessionId: String,
  ): Notification.Action {
    val intent =
      Intent(context, LiveTimerActionReceiver::class.java).apply {
        action = LiveTimerActionReceiver.ACTION_CONTROL
        putExtra(MainActivity.EXTRA_ACTION, actionName)
        putExtra(MainActivity.EXTRA_SESSION_TYPE, sessionType)
        putExtra(MainActivity.EXTRA_SESSION_ID, sessionId)
      }
    val pending =
      PendingIntent.getBroadcast(
        context,
        requestCode,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
      )
    return Notification.Action.Builder(0, label, pending).build()
  }

  private fun formatClock(totalSeconds: Int): String {
    val safe = totalSeconds.coerceAtLeast(0)
    val hours = safe / 3600
    val minutes = (safe % 3600) / 60
    val seconds = safe % 60
    return if (hours > 0) {
      "%d:%02d:%02d".format(hours, minutes, seconds)
    } else {
      "%02d:%02d".format(minutes, seconds)
    }
  }
}
