package dev.genexis.activitytimer

import io.flutter.embedding.android.FlutterActivity

// Gene - Nov, 22, 2026: Preserved original minimal MainActivity and added platform MethodChannel for local timezone lookup and system notification settings deep link.
// class MainActivity : FlutterActivity()
import android.app.Activity
import android.content.Context
import android.content.Intent
// Gene - Dec, 26, 2026: imports for dynamic app-icon launcher shortcuts, FileProvider sharing, and live surface main-thread dispatch
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import androidx.core.content.FileProvider
import java.io.File
import android.app.NotificationManager
import android.media.AudioAttributes
// Gene - Dec, 26, 2026: imports for offline Android TextToSpeech and transient audio ducking
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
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
  // Gene - Dec, 26, 2026: static live surface channel bridge and intent extras for lock-screen controls and launcher shortcuts
  companion object {
    const val ACTION_LIVE_SURFACE = "dev.genexis.activitytimer.ACTION_LIVE_SURFACE"
    const val EXTRA_ACTION = "live_surface_action"
    const val EXTRA_SESSION_TYPE = "live_surface_session_type"
    const val EXTRA_SESSION_ID = "live_surface_session_id"
    const val EXTRA_MINUTES = "live_surface_minutes"
    const val EXTRA_TARGET_ID = "live_surface_target_id"
    const val EXTRA_TAB = "live_surface_tab"

    @Volatile
    private var liveSurfaceChannel: MethodChannel? = null

    @Volatile
    private var dartReady = false

    @Volatile
    private var pendingLaunchAction: Map<String, Any>? = null

    fun dispatchLiveActionIfAttached(payload: Map<String, Any>): Boolean {
      if (!dartReady) return false
      val channel = liveSurfaceChannel ?: return false
      Handler(Looper.getMainLooper()).post {
        try {
          channel.invokeMethod("onLaunchAction", payload)
        } catch (_: Throwable) {}
      }
      return true
    }
  }

  // Gene - Dec, 26, 2026: hold lazy TextToSpeech engine, transient audio focus handle, and JSON picker callback
  private var tts: TextToSpeech? = null
  private var ttsReady = false
  private var ttsInitializing = false
  private var pendingSpeechText: String? = null
  private var pendingSpeechRate: Float = 1.0f
  private var ttsFocusRequest: AudioFocusRequest? = null
  private var pendingJsonPickerResult: MethodChannel.Result? = null
  private val requestPickJsonFile = 9410

  override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    extractLaunchAction(intent)?.let { pendingLaunchAction = it }
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    extractLaunchAction(intent)?.let { action ->
      if (!dispatchLiveActionIfAttached(action)) {
        pendingLaunchAction = action
      }
    }
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    // Gene - Dec, 26, 2026: live surface MethodChannel for ongoing lock-screen timer and dynamic launcher shortcuts
    val surfaceChannel =
      MethodChannel(
        flutterEngine.dartExecutor.binaryMessenger,
        "dev.genexis.activitytimer/live_surface",
      )
    surfaceChannel.setMethodCallHandler { call, result ->
      when (call.method) {
        "upsertLiveTimer" -> {
          @Suppress("UNCHECKED_CAST")
          val args = call.arguments as? Map<String, Any?>
          if (args != null) {
            LiveTimerNotificationManager.upsert(applicationContext, args)
            result.success(true)
          } else {
            result.success(false)
          }
        }
        "endLiveTimer" -> {
          LiveTimerNotificationManager.cancel(applicationContext)
          result.success(true)
        }
        "syncQuickActions" -> {
          @Suppress("UNCHECKED_CAST")
          val args = call.arguments as? Map<String, Any?>
          syncDynamicShortcuts(args)
          result.success(true)
        }
        "consumePendingLaunchAction" -> {
          dartReady = true
          val action = pendingLaunchAction
          pendingLaunchAction = null
          result.success(action)
        }
        else -> result.notImplemented()
      }
    }
    dartReady = false
    liveSurfaceChannel = surfaceChannel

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
        // Gene - Dec, 26, 2026: native Android FileProvider share sheet and SAF JSON file picker
        "shareFile" -> {
          val fileName = call.argument<String>("fileName")
          val content = call.argument<String>("content")
          val mimeType = call.argument<String>("mimeType") ?: "application/json"
          val subject = call.argument<String>("subject")
          if (fileName.isNullOrBlank() || content == null) {
            result.success(false)
          } else {
            result.success(shareExportFile(fileName, content, mimeType, subject))
          }
        }
        "pickJsonFile" -> {
          launchJsonFilePicker(result)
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
    dartReady = false
    liveSurfaceChannel = null
    stopOfflineSpeech()
    try {
      tts?.shutdown()
    } catch (_: Throwable) {}
    tts = null
    ttsReady = false
    super.onDestroy()
  }

  // Gene - Dec, 26, 2026: share backup/recipe file via FileProvider and read selected JSON via SAF
  private fun shareExportFile(
    fileName: String,
    content: String,
    mimeType: String,
    subject: String?,
  ): Boolean {
    return try {
      val safeName = File(fileName).name.ifBlank { "activity_timer_export.json" }
      val exportDir = File(cacheDir, "exports").apply { mkdirs() }
      val outFile = File(exportDir, safeName)
      outFile.writeText(content, Charsets.UTF_8)

      val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", outFile)
      val shareIntent = Intent(Intent.ACTION_SEND).apply {
        type = mimeType
        putExtra(Intent.EXTRA_STREAM, uri)
        if (!subject.isNullOrBlank()) {
          putExtra(Intent.EXTRA_SUBJECT, subject)
        }
        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
      }
      startActivity(Intent.createChooser(shareIntent, subject ?: "Share"))
      true
    } catch (_: Throwable) {
      false
    }
  }

  private fun launchJsonFilePicker(result: MethodChannel.Result) {
    pendingJsonPickerResult?.success(null)
    pendingJsonPickerResult = result
    try {
      val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
        addCategory(Intent.CATEGORY_OPENABLE)
        type = "*/*"
        putExtra(
          Intent.EXTRA_MIME_TYPES,
          arrayOf("application/json", "text/plain", "application/octet-stream"),
        )
      }
      @Suppress("DEPRECATION")
      startActivityForResult(intent, requestPickJsonFile)
    } catch (_: Throwable) {
      pendingJsonPickerResult = null
      result.success(null)
    }
  }

  @Suppress("DEPRECATION")
  override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
    if (requestCode == requestPickJsonFile) {
      val callback = pendingJsonPickerResult
      pendingJsonPickerResult = null
      if (resultCode != Activity.RESULT_OK || data?.data == null) {
        callback?.success(null)
        return
      }
      try {
        val uri = data.data!!
        val bytes = contentResolver.openInputStream(uri)?.use { stream ->
          val buffer = ByteArray(5 * 1024 * 1024 + 1)
          var total = 0
          while (total < buffer.size) {
            val read = stream.read(buffer, total, buffer.size - total)
            if (read <= 0) break
            total += read
          }
          if (total > 5 * 1024 * 1024) null else buffer.copyOf(total)
        }
        callback?.success(bytes?.toString(Charsets.UTF_8))
      } catch (_: Throwable) {
        callback?.success(null)
      }
      return
    }
    super.onActivityResult(requestCode, resultCode, data)
  }

  // Gene - Dec, 26, 2026: parse launch action extras and activitytimer:// deep links
  private fun extractLaunchAction(intent: Intent?): Map<String, Any>? {
    if (intent == null) {
      return null
    }
    val uri = intent.data
    if (uri != null && uri.scheme?.lowercase(Locale.ROOT) == "activitytimer") {
      intent.data = null
      val host = uri.host?.lowercase(Locale.ROOT)
      if (host == "import") {
        val token = uri.getQueryParameter("d")
        if (!token.isNullOrEmpty()) {
          return mapOf("action" to "import_payload", "data" to token)
        }
        return null
      }
      if (host == "live") {
        val map = mutableMapOf<String, Any>(
          "action" to "open_session",
          "sessionType" to (uri.getQueryParameter("type") ?: "activity"),
        )
        uri.getQueryParameter("id")?.takeIf { it.isNotEmpty() }?.let {
          map["sessionId"] = it
        }
        return map
      }
    }
    val actionName = intent.getStringExtra(EXTRA_ACTION) ?: return null
    val map = mutableMapOf<String, Any>("action" to actionName)
    intent.getStringExtra(EXTRA_SESSION_TYPE)?.takeIf { it.isNotEmpty() }?.let {
      map["sessionType"] = it
    }
    intent.getStringExtra(EXTRA_SESSION_ID)?.takeIf { it.isNotEmpty() }?.let {
      map["sessionId"] = it
    }
    if (intent.hasExtra(EXTRA_MINUTES)) {
      map["minutes"] = intent.getIntExtra(EXTRA_MINUTES, 5)
    }
    intent.getStringExtra(EXTRA_TARGET_ID)?.takeIf { it.isNotEmpty() }?.let {
      map["id"] = it
    }
    intent.getStringExtra(EXTRA_TAB)?.takeIf { it.isNotEmpty() }?.let {
      map["tab"] = it
    }
    intent.removeExtra(EXTRA_ACTION)
    return map
  }

  // Gene - Dec, 26, 2026: publish dynamic app-icon launcher shortcuts (Quick 5m, Quick 15m, top routine, top brew)
  private fun syncDynamicShortcuts(catalog: Map<String, Any?>?) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) {
      return
    }
    try {
      val manager = getSystemService(ShortcutManager::class.java) ?: return
      val shortcuts = mutableListOf<ShortcutInfo>()
      val timerIcon = Icon.createWithResource(applicationContext, R.drawable.ic_stat_timer)

      shortcuts.add(
        ShortcutInfo.Builder(applicationContext, "quick_5m")
          .setShortLabel("Quick 5m")
          .setLongLabel("Start 5 min Timer")
          .setIcon(timerIcon)
          .setIntent(
            Intent(applicationContext, MainActivity::class.java).apply {
              action = Intent.ACTION_VIEW
              putExtra(EXTRA_ACTION, "quick_timer")
              putExtra(EXTRA_MINUTES, 5)
            },
          )
          .build(),
      )

      shortcuts.add(
        ShortcutInfo.Builder(applicationContext, "quick_15m")
          .setShortLabel("Quick 15m")
          .setLongLabel("Start 15 min Timer")
          .setIcon(timerIcon)
          .setIntent(
            Intent(applicationContext, MainActivity::class.java).apply {
              action = Intent.ACTION_VIEW
              putExtra(EXTRA_ACTION, "quick_timer")
              putExtra(EXTRA_MINUTES, 15)
            },
          )
          .build(),
      )

      val routineId = catalog?.get("topRoutineId") as? String
      val routineName = (catalog?.get("topRoutineName") as? String)?.trim()
      if (!routineId.isNullOrEmpty() && !routineName.isNullOrEmpty()) {
        shortcuts.add(
          ShortcutInfo.Builder(applicationContext, "top_routine")
            .setShortLabel(routineName.take(20))
            .setLongLabel("Open $routineName")
            .setIcon(timerIcon)
            .setIntent(
              Intent(applicationContext, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                putExtra(EXTRA_ACTION, "open_routine")
                putExtra(EXTRA_TARGET_ID, routineId)
              },
            )
            .build(),
        )
      }

      val brewId = catalog?.get("topBrewId") as? String
      val brewName = (catalog?.get("topBrewName") as? String)?.trim()
      if (!brewId.isNullOrEmpty() && !brewName.isNullOrEmpty()) {
        shortcuts.add(
          ShortcutInfo.Builder(applicationContext, "top_brew")
            .setShortLabel(brewName.take(20))
            .setLongLabel("Brew $brewName")
            .setIcon(timerIcon)
            .setIntent(
              Intent(applicationContext, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                putExtra(EXTRA_ACTION, "open_brew")
                putExtra(EXTRA_TARGET_ID, brewId)
              },
            )
            .build(),
        )
      }

      manager.dynamicShortcuts = shortcuts.take(manager.maxShortcutCountPerActivity.coerceAtMost(4))
    } catch (_: Throwable) {}
  }
}
