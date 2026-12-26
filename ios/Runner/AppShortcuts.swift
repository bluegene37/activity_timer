// Gene - Dec, 26, 2026: Siri and Apple Shortcuts AppIntents for starting quick timers and opening tabs
import Foundation

#if canImport(AppIntents)
import AppIntents

@available(iOS 16.0, *)
struct StartQuickTimerIntent: AppIntent {
  static var title: LocalizedStringResource = "Start Quick Timer"
  static var description = IntentDescription("Starts an offline countdown timer in Activity Timer.")
  static var openAppWhenRun: Bool = true

  @Parameter(title: "Minutes", default: 5)
  var minutes: Int

  func perform() async throws -> some IntentResult {
    let clamped = min(max(minutes, 1), 180)
    LiveSurfaceBridge.shared.enqueueLaunchAction([
      "action": "quick_timer",
      "minutes": clamped,
    ])
    return .result()
  }
}

@available(iOS 16.0, *)
struct OpenBrewTimersIntent: AppIntent {
  static var title: LocalizedStringResource = "Open Coffee Brew Timers"
  static var description = IntentDescription("Opens the pour-over brew timer list in Activity Timer.")
  static var openAppWhenRun: Bool = true

  func perform() async throws -> some IntentResult {
    LiveSurfaceBridge.shared.enqueueLaunchAction([
      "action": "open_tab",
      "tab": "brew",
    ])
    return .result()
  }
}

@available(iOS 16.0, *)
struct OpenRoutinesIntent: AppIntent {
  static var title: LocalizedStringResource = "Open Activity Routines"
  static var description = IntentDescription("Opens your saved activity routines in Activity Timer.")
  static var openAppWhenRun: Bool = true

  func perform() async throws -> some IntentResult {
    LiveSurfaceBridge.shared.enqueueLaunchAction([
      "action": "open_tab",
      "tab": "activities",
    ])
    return .result()
  }
}

@available(iOS 16.0, *)
struct ActivityTimerShortcuts: AppShortcutsProvider {
  static var appShortcuts: [AppShortcut] {
    AppShortcut(
      intent: StartQuickTimerIntent(),
      phrases: [
        "Start a quick timer in \(.applicationName)",
        "Start a timer in \(.applicationName)",
      ],
      shortTitle: "Quick Timer",
      systemImageName: "timer"
    )
    AppShortcut(
      intent: OpenBrewTimersIntent(),
      phrases: [
        "Open coffee brew in \(.applicationName)",
        "Start a brew in \(.applicationName)",
      ],
      shortTitle: "Coffee Brew",
      systemImageName: "cup.and.saucer.fill"
    )
    AppShortcut(
      intent: OpenRoutinesIntent(),
      phrases: [
        "Open routines in \(.applicationName)",
      ],
      shortTitle: "Routines",
      systemImageName: "list.bullet"
    )
  }
}
#endif
