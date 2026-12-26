// Gene - Dec, 21, 2026: import AVFoundation to deactivate audio session after cues finish
import AVFoundation
import Flutter
import UIKit
// Gene - Dec, 26, 2026: import UniformTypeIdentifiers for native JSON file picker
import UniformTypeIdentifiers
import UserNotifications
// Gene - Nov, 15, 2026: Import flutter_local_notifications so the UIScene implicit engine delegate can register background notification action plugins.
import flutter_local_notifications

// Gene - Nov, 22, 2026: Preserved original AppDelegate and added platform MethodChannel (timezone + notification settings) and foreground banner/sound suppression via UNUserNotificationCenterDelegate.
// @main
// @objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
//   override func application(
//     _ application: UIApplication,
//     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
//   ) -> Bool {
//     // Show timer alarms even while the app is in the foreground; without a
//     // delegate iOS silently swallows them there.
//     if #available(iOS 10.0, *) {
//       UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
//     }
//     return super.application(application, didFinishLaunchingWithOptions: launchOptions)
//   }
//
//   // Gene - Nov, 15, 2026: Preserved original didInitializeImplicitFlutterEngine without notification registrant callback.
//   // func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
//   //   GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
//   // }
//   func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
//     FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
//       GeneratedPluginRegistrant.register(with: registry)
//     }
//     if #available(iOS 10.0, *) {
//       UNUserNotificationCenter.current().delegate = self as? UNUserNotificationCenterDelegate
//     }
//     GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
//   }
// }
// Gene - Dec, 26, 2026: conform AppDelegate to AVSpeechSynthesizerDelegate for offline voice coaching
// @main
// @objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
//   private var platformChannel: FlutterMethodChannel?
// Gene - Dec, 26, 2026: conform AppDelegate to UIDocumentPickerDelegate for offline JSON restore/import
// @main
// @objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, AVSpeechSynthesizerDelegate {
//   private var platformChannel: FlutterMethodChannel?
//   private var speechSynthesizer: AVSpeechSynthesizer?
@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, AVSpeechSynthesizerDelegate, UIDocumentPickerDelegate {
  private var platformChannel: FlutterMethodChannel?
  private var speechSynthesizer: AVSpeechSynthesizer?
  private var pendingJsonPickerResult: FlutterResult?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
    // Gene - Dec, 26, 2026: capture cold-start quick action or Live Activity URL tap
    if let shortcutItem = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
      _ = LiveSurfaceBridge.shared.handleShortcutItem(shortcutItem)
    }
    if let launchUrl = launchOptions?[.url] as? URL {
      _ = LiveSurfaceBridge.shared.handleIncomingUrl(launchUrl)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Gene - Dec, 26, 2026: route Live Activity taps (activitytimer://) and Home Screen Quick Actions
  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if LiveSurfaceBridge.shared.handleIncomingUrl(url) {
      return true
    }
    return super.application(app, open: url, options: options)
  }

  override func application(
    _ application: UIApplication,
    performActionFor shortcutItem: UIApplicationShortcutItem,
    completionHandler: @escaping (Bool) -> Void
  ) {
    let handled = LiveSurfaceBridge.shared.handleShortcutItem(shortcutItem)
    completionHandler(handled)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    FlutterLocalNotificationsPlugin.setPluginRegistrantCallback { (registry) in
      GeneratedPluginRegistrant.register(with: registry)
    }
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Gene - Dec, 26, 2026: attach LiveSurfaceBridge for ActivityKit, Quick Actions, and Siri AppIntents
    LiveSurfaceBridge.shared.attach(messenger: engineBridge.applicationRegistrar.messenger())

    let channel = FlutterMethodChannel(
      name: "dev.genexis.activitytimer/platform",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
    channel.setMethodCallHandler { (call, result) in
      switch call.method {
      case "getLocalTimezone":
        result(TimeZone.current.identifier)
      case "openNotificationSettings":
        DispatchQueue.main.async {
          let targetUrlString: String
          if #available(iOS 16.0, *) {
            targetUrlString = UIApplication.openNotificationSettingsURLString
          } else {
            targetUrlString = UIApplication.openSettingsURLString
          }
          guard let url = URL(string: targetUrlString) else {
            result(false)
            return
          }
          UIApplication.shared.open(url, options: [:]) { success in
            result(success)
          }
        }
      // Gene - Dec, 8, 2026: open http/https links from settings
      case "openUrl":
        guard
          let args = call.arguments as? [String: Any],
          let rawUrl = args["url"] as? String,
          let url = URL(string: rawUrl),
          let scheme = url.scheme?.lowercased(),
          scheme == "https" || scheme == "http"
        else {
          result(false)
          return
        }
        DispatchQueue.main.async {
          UIApplication.shared.open(url, options: [:]) { success in
            result(success)
          }
        }
      // Gene - Dec, 21, 2026: un-duck other apps after cue playback and check bundled wav files
      // Gene - Dec, 26, 2026: skip deactivating audio session while AVSpeechSynthesizer is still talking
      case "deactivateAudioSession":
        if self.speechSynthesizer?.isSpeaking == true {
          result(true)
          return
        }
        do {
          try AVAudioSession.sharedInstance().setActive(
            false,
            options: .notifyOthersOnDeactivation
          )
          result(true)
        } catch {
          result(false)
        }
      // Gene - Dec, 26, 2026: offline TTS voice cues via AVSpeechSynthesizer with music ducking
      case "speak":
        guard
          let args = call.arguments as? [String: Any],
          let rawText = args["text"] as? String
        else {
          result(false)
          return
        }
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
          result(false)
          return
        }
        let requestedRate = (args["rate"] as? NSNumber)?.doubleValue ?? 0.5
        DispatchQueue.main.async { [weak self] in
          guard let self = self else {
            result(false)
            return
          }
          self.speakOffline(text: text, requestedRate: requestedRate)
          result(true)
        }
      case "stopSpeech":
        DispatchQueue.main.async { [weak self] in
          self?.stopOfflineSpeech()
          result(true)
        }
      case "hasBundledSound":
        guard
          let args = call.arguments as? [String: Any],
          let fileName = args["fileName"] as? String,
          !fileName.isEmpty
        else {
          result(false)
          return
        }
        let nsName = fileName as NSString
        let base = nsName.deletingPathExtension
        let ext = nsName.pathExtension
        result(Bundle.main.path(forResource: base, ofType: ext) != nil)
      // Gene - Dec, 26, 2026: native iOS file share sheet and JSON file picker for offline backup/sharing
      case "shareFile":
        guard
          let args = call.arguments as? [String: Any],
          let fileName = args["fileName"] as? String,
          let content = args["content"] as? String
        else {
          result(false)
          return
        }
        let subject = args["subject"] as? String
        DispatchQueue.main.async { [weak self] in
          guard let self = self else {
            result(false)
            return
          }
          result(self.shareExportFile(fileName: fileName, content: content, subject: subject))
        }
      case "pickJsonFile":
        DispatchQueue.main.async { [weak self] in
          guard let self = self else {
            result(nil)
            return
          }
          self.presentJsonPicker(result: result)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.platformChannel = channel
  }

  @available(iOS 10.0, *)
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    // Suppress OS banner and audio while active in foreground because CuePlayer owns foreground audio.
    if UIApplication.shared.applicationState == .active {
      completionHandler([])
      return
    }

    let userInfo = notification.request.content.userInfo
    let presentSound = (userInfo["presentSound"] as? Bool ?? false) && (notification.request.content.sound != nil)
    let presentAlert = userInfo["presentAlert"] as? Bool ?? true
    let presentBanner = userInfo["presentBanner"] as? Bool ?? true
    let presentList = userInfo["presentList"] as? Bool ?? true

    var options: UNNotificationPresentationOptions = []
    if #available(iOS 14.0, *) {
      if presentBanner {
        options.insert(.banner)
      }
      if presentList {
        options.insert(.list)
      }
    } else if presentAlert {
      options.insert(.alert)
    }
    if presentSound {
      options.insert(.sound)
    }
    completionHandler(options)
  }

  // Gene - Dec, 26, 2026: configure playback+ducking session and speak via AVSpeechSynthesizer
  private func speakOffline(text: String, requestedRate: Double) {
    let synth: AVSpeechSynthesizer
    if let existing = self.speechSynthesizer {
      synth = existing
    } else {
      let created = AVSpeechSynthesizer()
      created.delegate = self
      self.speechSynthesizer = created
      synth = created
    }
    do {
      let session = AVAudioSession.sharedInstance()
      try session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
      try session.setActive(true)
    } catch {}

    if synth.isSpeaking {
      synth.stopSpeaking(at: .immediate)
    }

    let utterance = AVSpeechUtterance(string: text)
    let multiplier: Float
    if requestedRate <= 0.44 {
      multiplier = 0.85
    } else if requestedRate >= 0.56 {
      multiplier = 1.15
    } else {
      multiplier = 1.0
    }
    let scaled = AVSpeechUtteranceDefaultSpeechRate * multiplier
    utterance.rate = min(
      max(scaled, AVSpeechUtteranceMinimumSpeechRate),
      AVSpeechUtteranceMaximumSpeechRate
    )
    synth.speak(utterance)
  }

  private func stopOfflineSpeech() {
    if let synth = self.speechSynthesizer, synth.isSpeaking {
      synth.stopSpeaking(at: .immediate)
    }
    deactivateSpeechAudioSession()
  }

  private func deactivateSpeechAudioSession() {
    do {
      try AVAudioSession.sharedInstance().setActive(
        false,
        options: .notifyOthersOnDeactivation
      )
    } catch {}
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didFinish utterance: AVSpeechUtterance
  ) {
    if !synthesizer.isSpeaking {
      deactivateSpeechAudioSession()
    }
  }

  func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer,
    didCancel utterance: AVSpeechUtterance
  ) {
    if !synthesizer.isSpeaking {
      deactivateSpeechAudioSession()
    }
  }

  // Gene - Dec, 26, 2026: native UIActivityViewController file share and UIDocumentPickerViewController JSON import
  private func topPresentingController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let keyWindow = scenes.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? window
    var top = keyWindow?.rootViewController
    while let presented = top?.presentedViewController {
      top = presented
    }
    return top
  }

  private func shareExportFile(fileName: String, content: String, subject: String?) -> Bool {
    guard let presenter = topPresentingController() else {
      return false
    }
    let safeName = (fileName as NSString).lastPathComponent
    let exportDir = FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: exportDir, withIntermediateDirectories: true)
      let fileUrl = exportDir.appendingPathComponent(safeName.isEmpty ? "activity_timer_export.json" : safeName)
      try content.write(to: fileUrl, atomically: true, encoding: .utf8)

      let activityVC = UIActivityViewController(activityItems: [fileUrl], applicationActivities: nil)
      if let subject = subject, !subject.isEmpty {
        activityVC.setValue(subject, forKey: "subject")
      }
      if let popover = activityVC.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(
          x: presenter.view.bounds.midX,
          y: presenter.view.bounds.midY,
          width: 1,
          height: 1
        )
        popover.permittedArrowDirections = []
      }
      presenter.present(activityVC, animated: true)
      return true
    } catch {
      return false
    }
  }

  private func presentJsonPicker(result: @escaping FlutterResult) {
    guard let presenter = topPresentingController() else {
      result(nil)
      return
    }
    if let existing = pendingJsonPickerResult {
      existing(nil)
      pendingJsonPickerResult = nil
    }
    pendingJsonPickerResult = result
    let types: [UTType] = [.json, .plainText]
    let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    presenter.present(picker, animated: true)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    let callback = pendingJsonPickerResult
    pendingJsonPickerResult = nil
    guard let url = urls.first else {
      callback?(nil)
      return
    }
    let needsSecurityScope = url.startAccessingSecurityScopedResource()
    defer {
      if needsSecurityScope {
        url.stopAccessingSecurityScopedResource()
      }
    }
    do {
      let data = try Data(contentsOf: url)
      if data.count > 5 * 1024 * 1024 {
        callback?(nil)
        return
      }
      callback?(String(data: data, encoding: .utf8))
    } catch {
      callback?(nil)
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let callback = pendingJsonPickerResult
    pendingJsonPickerResult = nil
    callback?(nil)
  }
}
