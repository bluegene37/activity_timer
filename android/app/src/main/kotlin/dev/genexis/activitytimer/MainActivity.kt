package dev.genexis.activitytimer

import io.flutter.embedding.android.FlutterActivity

// Gene - Nov, 22, 2026: Preserved original minimal MainActivity and added platform MethodChannel for local timezone lookup and system notification settings deep link.
// class MainActivity : FlutterActivity()
import android.content.Context
import android.content.Intent
import android.app.NotificationManager
import android.media.AudioAttributes
// Gene - Dec, 26, 2026: imports for offline Android TextToSpeech and transient audio ducking
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
// Gene - Dec, 8, 2026: import Locale for scheme check
import java.util.Locale
import java.util.TimeZone

class MainActivity : FlutterActivity() {
  // Gene - Dec, 26, 2026: hold lazy TextToSpeech engine and transient audio focus handle
  private var tts: TextToSpeech? = null
  private var ttsReady = false
  private var ttsInitializing = false
  private var pendingSpeechText: String? = null
  private var pendingSpeechRate: Float = 1.0f
  private var ttsFocusRequest: AudioFocusRequest? = null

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
        // Gene - Dec, 26, 2026: offline voice coaching via Android TextToSpeech
        "speak" -> {
          val text = call.argument<String>("text")?.trim()
          val rate = (call.argument<Number>("rate")?.toDouble()) ?: 0.5
          if (text.isNullOrEmpty()) {
            result.success(false)
          } else {
            result.success(speakOffline(text, rate))
          }
        }
        "stopSpeech" -> {
          stopOfflineSpeech()
          result.success(true)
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

  // Gene - Dec, 26, 2026: lazy Android TextToSpeech with alarm audio usage and music ducking
  private fun speakOffline(text: String, requestedRate: Double): Boolean {
    val androidRate = when {
      requestedRate <= 0.44 -> 0.85f
      requestedRate >= 0.56 -> 1.2f
      else -> 1.0f
    }
    if (ttsReady && tts != null) {
      dispatchTtsUtterance(text, androidRate)
      return true
    }
    pendingSpeechText = text
    pendingSpeechRate = androidRate
    if (ttsInitializing) {
      return true
    }
    ttsInitializing = true
    return try {
      tts = TextToSpeech(applicationContext) { status ->
        ttsInitializing = false
        if (status == TextToSpeech.SUCCESS) {
          ttsReady = true
          configureTtsEngine()
          val queuedText = pendingSpeechText
          val queuedRate = pendingSpeechRate
          pendingSpeechText = null
          if (!queuedText.isNullOrEmpty()) {
            dispatchTtsUtterance(queuedText, queuedRate)
          }
        } else {
          ttsReady = false
          pendingSpeechText = null
        }
      }
      true
    } catch (_: Throwable) {
      ttsInitializing = false
      ttsReady = false
      pendingSpeechText = null
      false
    }
  }

  private fun configureTtsEngine() {
    val engine = tts ?: return
    try {
      val locale = Locale.getDefault()
      val availability = engine.isLanguageAvailable(locale)
      if (availability >= TextToSpeech.LANG_AVAILABLE) {
        engine.language = locale
      } else {
        engine.language = Locale.US
      }
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
        val attrs =
          AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        engine.setAudioAttributes(attrs)
      }
      engine.setOnUtteranceProgressListener(
        object : UtteranceProgressListener() {
          override fun onStart(utteranceId: String?) {}

          override fun onDone(utteranceId: String?) {
            abandonTtsAudioFocus()
          }

          @Deprecated("Deprecated in Java")
          override fun onError(utteranceId: String?) {
            abandonTtsAudioFocus()
          }

          override fun onError(utteranceId: String?, errorCode: Int) {
            abandonTtsAudioFocus()
          }
        },
      )
    } catch (_: Throwable) {}
  }

  private fun dispatchTtsUtterance(text: String, speechRate: Float) {
    val engine = tts ?: return
    try {
      requestTtsAudioFocus()
      engine.setSpeechRate(speechRate)
      val params = Bundle().apply {
        putInt(TextToSpeech.Engine.KEY_PARAM_STREAM, AudioManager.STREAM_ALARM)
      }
      engine.speak(
        text,
        TextToSpeech.QUEUE_FLUSH,
        params,
        "activity_timer_cue_${System.currentTimeMillis()}",
      )
    } catch (_: Throwable) {
      abandonTtsAudioFocus()
    }
  }

  private fun stopOfflineSpeech() {
    pendingSpeechText = null
    try {
      tts?.stop()
    } catch (_: Throwable) {}
    abandonTtsAudioFocus()
  }

  @Suppress("DEPRECATION")
  private fun requestTtsAudioFocus() {
    try {
      val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        val attrs =
          AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        val request =
          AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attrs)
            .build()
        ttsFocusRequest = request
        audioManager.requestAudioFocus(request)
      } else {
        audioManager.requestAudioFocus(
          null,
          AudioManager.STREAM_ALARM,
          AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK,
        )
      }
    } catch (_: Throwable) {}
  }

  @Suppress("DEPRECATION")
  private fun abandonTtsAudioFocus() {
    try {
      val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
        ttsFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        ttsFocusRequest = null
      } else {
        audioManager.abandonAudioFocus(null)
      }
    } catch (_: Throwable) {}
  }

  override fun onDestroy() {
    stopOfflineSpeech()
    try {
      tts?.shutdown()
    } catch (_: Throwable) {}
    tts = null
    ttsReady = false
    super.onDestroy()
  }
}
