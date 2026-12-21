package dev.genexis.activitytimer

import io.flutter.embedding.android.FlutterActivity

// Gene - Nov, 22, 2026: Preserved original minimal MainActivity and added platform MethodChannel for local timezone lookup and system notification settings deep link.
// class MainActivity : FlutterActivity()
import android.content.Context
import android.content.Intent
import android.app.NotificationManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
// Gene - Dec, 8, 2026: import Locale for scheme check
import java.util.Locale
import java.util.TimeZone

class MainActivity : FlutterActivity() {
  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(
      flutterEngine.dartExecutor.binaryMessenger,
      "dev.genexis.activitytimer/platform",
    ).setMethodCallHandler { call, result ->
      when (call.method) {
        "getLocalTimezone" -> {
          result.success(TimeZone.getDefault().id)
        }
        "openNotificationSettings" -> {
          result.success(openAppNotificationSettings())
        }
        // Gene - Dec, 8, 2026: open http/https links from settings
        "openUrl" -> {
          val rawUrl = call.argument<String>("url")
          result.success(openExternalUrl(rawUrl))
        }
        // Gene - Dec, 21, 2026: native alarm vibration and Android 14+ full-screen intent helpers
        "vibrate" -> {
          val count = call.argument<Int>("count") ?: 1
          val durationMs = (call.argument<Number>("durationMs")?.toLong()) ?: 180L
          val pauseMs = (call.argument<Number>("pauseMs")?.toLong()) ?: 140L
          result.success(triggerAlarmVibration(count, durationMs, pauseMs))
        }
        "canUseFullScreenIntent" -> {
          result.success(canUseFullScreenIntent())
        }
        "openFullScreenIntentSettings" -> {
          result.success(openFullScreenIntentSettings())
        }
        else -> result.notImplemented()
      }
    }
  }

  private fun openAppNotificationSettings(): Boolean {
    return try {
      val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
          putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        }
      } else {
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
          data = Uri.fromParts("package", packageName, null)
        }
      }
      intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      startActivity(intent)
      true
    } catch (_: Throwable) {
      try {
        val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
          data = Uri.fromParts("package", packageName, null)
          addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(fallback)
        true
      } catch (_: Throwable) {
        false
      }
    }
  }

  // Gene - Dec, 21, 2026: vibrate with alarm usage so cues work even when touch feedback is off
  @Suppress("DEPRECATION")
  private fun triggerAlarmVibration(count: Int, durationMs: Long, pauseMs: Long): Boolean {
    if (count <= 0 || durationMs <= 0L) {
      return false
    }
    return try {
      val vibrator: Vibrator? =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
          val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
          manager?.defaultVibrator
        } else {
          getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
        }
      if (vibrator == null || !vibrator.hasVibrator()) {
        return false
      }
      val safeCount = count.coerceIn(1, 5)
      val safeDuration = durationMs.coerceIn(20L, 1000L)
      val safePause = pauseMs.coerceIn(20L, 1000L)
      val timings = LongArray(safeCount * 2)
      for (i in 0 until safeCount) {
        timings[i * 2] = if (i == 0) 0L else safePause
        timings[i * 2 + 1] = safeDuration
      }
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        val effect = VibrationEffect.createWaveform(timings, -1)
        val attrs =
          VibrationAttributes.Builder()
            .setUsage(VibrationAttributes.USAGE_ALARM)
            .build()
        vibrator.vibrate(effect, attrs)
      } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val effect = VibrationEffect.createWaveform(timings, -1)
        val attrs =
          AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        vibrator.vibrate(effect, attrs)
      } else {
        vibrator.vibrate(timings, -1)
      }
      true
    } catch (_: Throwable) {
      false
    }
  }

  private fun canUseFullScreenIntent(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
      return true
    }
    return try {
      val manager = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
      manager?.canUseFullScreenIntent() ?: true
    } catch (_: Throwable) {
      true
    }
  }

  private fun openFullScreenIntentSettings(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
      return openAppNotificationSettings()
    }
    return try {
      val intent =
        Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
          data = Uri.fromParts("package", packageName, null)
          addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
      startActivity(intent)
      true
    } catch (_: Throwable) {
      openAppNotificationSettings()
    }
  }

  // Gene - Dec, 8, 2026: launch external browser for http/https urls
  private fun openExternalUrl(rawUrl: String?): Boolean {
    if (rawUrl.isNullOrBlank()) {
      return false
    }
    return try {
      val uri = Uri.parse(rawUrl)
      val scheme = uri.scheme?.lowercase(Locale.ROOT)
      if (scheme != "https" && scheme != "http") {
        return false
      }
      val intent = Intent(Intent.ACTION_VIEW, uri).apply {
        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      }
      startActivity(intent)
      true
    } catch (_: Throwable) {
      false
    }
  }
}
