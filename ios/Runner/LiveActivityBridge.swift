// Gene - Dec, 26, 2026: ActivityKit host bridge, dynamic Quick Actions, and launch-action queue for iOS
import Flutter
import Foundation
import UIKit

#if canImport(ActivityKit)
import ActivityKit
#endif

final class LiveSurfaceBridge {
  static let shared = LiveSurfaceBridge()

  private var channel: FlutterMethodChannel?
  private var dartReady = false
  private var pendingAction: [String: Any]?
  private var currentSessionKey: String?

  private init() {}

  func attach(messenger: FlutterBinaryMessenger) {
    let liveChannel = FlutterMethodChannel(
      name: "dev.genexis.activitytimer/live_surface",
      binaryMessenger: messenger
    )
    liveChannel.setMethodCallHandler { [weak self] (call, result) in
      guard let self = self else {
        result(false)
        return
      }
      switch call.method {
      case "upsertLiveTimer":
        guard let args = call.arguments as? [String: Any] else {
          result(false)
          return
        }
        self.upsertLiveTimer(args)
        result(true)
      case "endLiveTimer":
        self.endLiveTimer()
        result(true)
      case "syncQuickActions":
        let args = call.arguments as? [String: Any]
        self.syncQuickActions(args)
        result(true)
      case "consumePendingLaunchAction":
        self.dartReady = true
        let queued = self.pendingAction
        self.pendingAction = nil
        result(queued)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.dartReady = false
    self.channel = liveChannel
  }

  func enqueueLaunchAction(_ payload: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else { return }
      if self.dartReady, let channel = self.channel {
        channel.invokeMethod("onLaunchAction", arguments: payload)
      } else {
        self.pendingAction = payload
      }
    }
  }

  func handleIncomingUrl(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == "activitytimer" else {
      return false
    }
    let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
    let queryItems = components?.queryItems ?? []
    // Gene - Dec, 26, 2026: handle activitytimer://import?d=... QR deep links
    if url.host?.lowercased() == "import" {
      if let data = queryItems.first(where: { $0.name == "d" })?.value, !data.isEmpty {
        enqueueLaunchAction([
          "action": "import_payload",
          "data": data,
        ])
        return true
      }
      return false
    }
    let type = queryItems.first(where: { $0.name == "type" })?.value ?? "activity"
    let id = queryItems.first(where: { $0.name == "id" })?.value ?? ""
    var payload: [String: Any] = [
      "action": "open_session",
      "sessionType": type,
    ]
    if !id.isEmpty {
      payload["sessionId"] = id
    }
    enqueueLaunchAction(payload)
    return true
  }

  func handleShortcutItem(_ item: UIApplicationShortcutItem) -> Bool {
    switch item.type {
    case "quick_5m":
      enqueueLaunchAction(["action": "quick_timer", "minutes": 5])
      return true
    case "quick_15m":
      enqueueLaunchAction(["action": "quick_timer", "minutes": 15])
      return true
    case "top_routine":
      if let id = item.userInfo?["id"] as? String {
        enqueueLaunchAction(["action": "open_routine", "id": id])
      } else {
        enqueueLaunchAction(["action": "open_tab", "tab": "activities"])
      }
      return true
    case "top_brew":
      if let id = item.userInfo?["id"] as? String {
        enqueueLaunchAction(["action": "open_brew", "id": id])
      } else {
        enqueueLaunchAction(["action": "open_tab", "tab": "brew"])
      }
      return true
    default:
      return false
    }
  }

  private func syncQuickActions(_ catalog: [String: Any]?) {
    DispatchQueue.main.async {
      var items: [UIApplicationShortcutItem] = [
        UIApplicationShortcutItem(
          type: "quick_5m",
          localizedTitle: "Quick 5m Timer",
          localizedSubtitle: "Start 5 min countdown",
          icon: UIApplicationShortcutIcon(systemImageName: "timer"),
          userInfo: nil
        ),
        UIApplicationShortcutItem(
          type: "quick_15m",
          localizedTitle: "Quick 15m Timer",
          localizedSubtitle: "Start 15 min countdown",
          icon: UIApplicationShortcutIcon(systemImageName: "timer"),
          userInfo: nil
        ),
      ]

      if let routineId = catalog?["topRoutineId"] as? String,
         let routineName = (catalog?["topRoutineName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
         !routineId.isEmpty, !routineName.isEmpty
      {
        items.append(
          UIApplicationShortcutItem(
            type: "top_routine",
            localizedTitle: routineName,
            localizedSubtitle: "Open routine",
            icon: UIApplicationShortcutIcon(systemImageName: "list.bullet"),
            userInfo: ["id": routineId as NSSecureCoding]
          )
        )
      }

      if let brewId = catalog?["topBrewId"] as? String,
         let brewName = (catalog?["topBrewName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
         !brewId.isEmpty, !brewName.isEmpty
      {
        items.append(
          UIApplicationShortcutItem(
            type: "top_brew",
            localizedTitle: brewName,
            localizedSubtitle: "Start pour-over brew",
            icon: UIApplicationShortcutIcon(systemImageName: "cup.and.saucer.fill"),
            userInfo: ["id": brewId as NSSecureCoding]
          )
        )
      }

      UIApplication.shared.shortcutItems = items
    }
  }

  private func upsertLiveTimer(_ args: [String: Any]) {
    #if canImport(ActivityKit)
    guard #available(iOS 16.1, *) else { return }
    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }

    let sessionType = (args["sessionType"] as? String) ?? "activity"
    let sessionId = (args["sessionId"] as? String) ?? ""
    let title = (args["title"] as? String) ?? "Activity Timer"
    let subtitle = (args["subtitle"] as? String) ?? ""
    let endsAtMs = (args["endsAtEpochMs"] as? NSNumber)?.doubleValue
    let endsAt: Date? = endsAtMs != nil ? Date(timeIntervalSince1970: endsAtMs! / 1000.0) : nil
    let remainingSeconds = (args["remainingSeconds"] as? NSNumber)?.intValue ?? 0
    let totalSeconds = max(1, (args["totalSeconds"] as? NSNumber)?.intValue ?? 1)
    let isPaused = (args["isPaused"] as? Bool) ?? false
    let accentHex = (args["accentHex"] as? NSNumber)?.intValue ?? 0xFF4A6FFF

    let state = TimerLiveActivityAttributes.ContentState(
      subtitle: subtitle,
      endsAt: endsAt,
      remainingSeconds: remainingSeconds,
      totalSeconds: totalSeconds,
      isPaused: isPaused,
      accentHex: accentHex
    )
    let sessionKey = "\(sessionType):\(sessionId):\(title)"

    Task {
      let existing = Activity<TimerLiveActivityAttributes>.activities
      if let matching = existing.first(where: {
        "\($0.attributes.sessionType):\($0.attributes.sessionId):\($0.attributes.title)" == sessionKey
      }) {
        if #available(iOS 16.2, *) {
          await matching.update(ActivityContent(state: state, staleDate: endsAt))
        } else {
          await matching.update(using: state)
        }
        for stale in existing where stale.id != matching.id {
          if #available(iOS 16.2, *) {
            await stale.end(nil, dismissalPolicy: .immediate)
          } else {
            await stale.end(dismissalPolicy: .immediate)
          }
        }
        self.currentSessionKey = sessionKey
        return
      }

      for stale in existing {
        if #available(iOS 16.2, *) {
          await stale.end(nil, dismissalPolicy: .immediate)
        } else {
          await stale.end(dismissalPolicy: .immediate)
        }
      }

      let attributes = TimerLiveActivityAttributes(
        sessionType: sessionType,
        sessionId: sessionId,
        title: title
      )
      do {
        if #available(iOS 16.2, *) {
          _ = try Activity<TimerLiveActivityAttributes>.request(
            attributes: attributes,
            content: ActivityContent(state: state, staleDate: endsAt),
            pushType: nil
          )
        } else {
          _ = try Activity<TimerLiveActivityAttributes>.request(
            attributes: attributes,
            contentState: state,
            pushType: nil
          )
        }
        self.currentSessionKey = sessionKey
      } catch {}
    }
    #endif
  }

  private func endLiveTimer() {
    currentSessionKey = nil
    #if canImport(ActivityKit)
    guard #available(iOS 16.1, *) else { return }
    Task {
      for activity in Activity<TimerLiveActivityAttributes>.activities {
        if #available(iOS 16.2, *) {
          await activity.end(nil, dismissalPolicy: .immediate)
        } else {
          await activity.end(dismissalPolicy: .immediate)
        }
      }
    }
    #endif
  }
}
