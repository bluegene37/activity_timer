// Gene - Dec, 26, 2026: broadcast receiver forwarding lock-screen Pause/Resume, +1m, and Stop buttons to Flutter
package dev.genexis.activitytimer

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class LiveTimerActionReceiver : BroadcastReceiver() {
  companion object {
    const val ACTION_CONTROL = "dev.genexis.activitytimer.ACTION_LIVE_TIMER_CONTROL"
  }

  override fun onReceive(context: Context, intent: Intent) {
    val actionName = intent.getStringExtra(MainActivity.EXTRA_ACTION) ?: return
    val sessionType = intent.getStringExtra(MainActivity.EXTRA_SESSION_TYPE)
    val sessionId = intent.getStringExtra(MainActivity.EXTRA_SESSION_ID)

    val payload = mutableMapOf<String, Any>("action" to actionName)
    if (!sessionType.isNullOrEmpty()) {
      payload["sessionType"] = sessionType
    }
    if (!sessionId.isNullOrEmpty()) {
      payload["sessionId"] = sessionId
    }

    if (actionName == "stop_session") {
      LiveTimerNotificationManager.cancel(context)
    }

    if (MainActivity.dispatchLiveActionIfAttached(payload)) {
      return
    }

    // MainActivity is not currently attached: bring it forward with the queued action.
    val launchIntent =
      Intent(context, MainActivity::class.java).apply {
        action = MainActivity.ACTION_LIVE_SURFACE
        flags =
          Intent.FLAG_ACTIVITY_NEW_TASK or
            Intent.FLAG_ACTIVITY_SINGLE_TOP or
            Intent.FLAG_ACTIVITY_CLEAR_TOP
        putExtra(MainActivity.EXTRA_ACTION, actionName)
        if (!sessionType.isNullOrEmpty()) {
          putExtra(MainActivity.EXTRA_SESSION_TYPE, sessionType)
        }
        if (!sessionId.isNullOrEmpty()) {
          putExtra(MainActivity.EXTRA_SESSION_ID, sessionId)
        }
      }
    try {
      context.startActivity(launchIntent)
    } catch (_: Throwable) {}
  }
}
