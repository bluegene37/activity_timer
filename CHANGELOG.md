# Changelog

All notable changes to **Activity Timer** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

<!-- Gene - Dec, 21, 2026: add 1.0.6 release notes -->
<!-- Gene - Dec, 25, 2026: update 1.0.6 notes with interval card redesign, pause fix, isolate sync, accessibility fixes, and drop inaccurate battery prompt note -->
<!--
## [1.0.6] - 2026-12-21

### Added
- **Settings Developer Link**:
  - Tapping the Developer row in Settings now opens `genexis.dev` in the default browser, with a fallback message if the link fails to open.
- **Alert Permission Checks**:
  - Added in-app guidance for iOS and Android notification permissions, an Android exact-alarm settings shortcut, and an Android battery optimization prompt.
- **iOS CI Entitlement Check**:
  - Added a build-time check for TestFlight and release workflows that strips the Time Sensitive Notifications entitlement only when the provisioning profile does not include it yet, so builds still sign cleanly until the profile is updated.

### Fixed
- **Alert Scheduling and Notification Handling**:
  - Fixed iOS and Android background notification scheduling, timezone handling, notification sound channels, and snooze or dismiss action callbacks across routines, intervals, and coffee brew timers.
- **Interval Recurrence and Duplicates**:
  - Fixed interval recurrence rollover, one-time alert disarming, duplicate alert firing, and foreground versus background alert suppression.
- **Run Screen Lifecycle and Audio**:
  - Fixed run-screen recovery after backgrounding or resuming the app, along with wake-lock and audio focus handling.
-->
## [1.0.6] - 2026-12-25

### Added
- **Settings Developer Link**:
  - Tapping the Developer row in Settings opens `genexis.dev` in the default browser, with a fallback message if the link cannot open.
- **Alert Permission Checks**:
  - Added in-app checks and shortcuts for iOS and Android notification permissions, Android exact alarms, and Android lock-screen full-screen alerts.
- **Interval Status Cards**:
  - Replaced the interval card toggle switch with clear Running and Paused status badges plus Start, Open, and Stop buttons.
- **iOS CI Entitlement Check**:
  - Added a build-time check for TestFlight and release workflows that strips the Time Sensitive Notifications entitlement only when the provisioning profile does not include it yet.

### Fixed
- **Background Snooze and Dismiss Sync**:
  - Routed background notification actions back to the running main isolate (with a journal fallback when frozen) so Snooze and Dismiss stay in sync across resume without concurrent Hive writes.
- **Interval Pause, Recurrence, and Alarm Limits**:
  - Froze paused countdowns on interval timers, kept recurring schedules armed after snoozing, kept background-armed interval slots intact on resume, rescheduled armed slots when sound or vibration settings change, and capped interval windows at 1440 alarms.
- **Alert Scheduling and Notification Handling**:
  - Fixed iOS and Android background notification scheduling, timezone handling, notification sound channels, and foreground versus background alert suppression across routines, intervals, and coffee brew timers.
- **Run Screen, History, and Accessibility**:
  - Fixed Restart Activity to start right away, cleared active sessions if all steps are deleted, fixed tab switching in the Preset Library sheet, showed a coffee icon for completed brews in history, raised light and dark accent contrast, expanded floater close and weekday tap targets to 44pt, and added missing modal close labels and screen-reader semantics.

<!-- Gene - Dec, 6, 2026: add 1.0.5 release notes and move Dec 6 entries from 1.0.4 -->
## [1.0.5] - 2026-12-06

### Added
- **Empty Custom Phases & Step Icon Picker**:
  - Replaced forced `+ Work / + Rest / + Cool` buttons with a single **Add Phase** action that opens with an empty `None` phase, blank name, and `No Icon` by default.
  - Added a `None` phase option and an icon picker with `No Icon` plus 30 selectable Material icons for user-defined routine steps.

### Changed
- **iOS CI Version Check**:
  - Added an automated App Store Connect released-version check to the iOS release and TestFlight workflows so builds bump the patch version automatically when `pubspec.yaml` matches or trails a live App Store version.

### Fixed
- **Activity Step Duplication & Drag-and-Drop Reordering**:
  - Fixed a persistence bug in `TimerListController.addTimer` where newly added steps were appended twice with the same ID, causing missing tiles, empty list gaps, and hidden duplicate steps during playback.
  - Added automatic startup and load sanitization to drop exact duplicate steps and re-key any edited copies in existing routines.
  - Replaced the nested `shrinkWrap` reorderable list with a single scrollable `ReorderableListView`, wired interactive drag handles, and removed the double downward index adjustment in `reorderTimers`.

## [1.0.4] - 2026-11-06

### Added
<!-- Gene - Dec, 6, 2026: Document empty custom phase and icon picker added in 1.0.4+7 -->
<!--
- **Empty Custom Phases & Step Icon Picker**:
  - Replaced forced `+ Work / + Rest / + Cool` buttons with a single **Add Phase** action that opens with an empty `None` phase, blank name, and `No Icon` by default.
  - Added a `None` phase option and an icon picker with `No Icon` plus 30 selectable Material icons for user-defined routine steps.
-->
- **Alert by Time Mode & Day-of-Week Recurrence**:
  - Point-in-time single-clock alerts (`Alert at Time`) alongside periodic interval windows, with quick time preset chips (`+15m`, `+30m`, `+1h`, `9:00 AM`, `12:00 PM`, `6:00 PM`).
  - Weekday recurrence selector (`Every Day`, `Weekdays`, `Weekends`, `One-time`, or custom `M–S` days) and a 1-tap armed schedule switch on each interval card.
- **Quick Countdown Timer**:
  - Instant 1-tap countdown chips (`1m`, `3m`, `5m`, `10m`, `15m`, `30m`) and a custom `H:M:S` wheel picker at the top of the Activity Routines tab.
- **Snooze / Extend Controls & Notification Actions**:
  - In-session `+1m` and `+5m` adjustment pills, completion `Snooze +1m` / `Snooze +5m` buttons, and OS notification `Snooze 5m` and `Dismiss` action buttons.
- **3-2-1 Countdown Beeps & 50% Halfway Warning Cue**:
  - Configurable final 3-second countdown ticks and 50% halfway warning audio cue in Settings.

### Changed
- **Android Build Toolchain (Flutter 3.50.0 Compatibility)**:
  - Upgraded Gradle wrapper to `9.5.0`, Android Gradle Plugin to `9.3.1`, Kotlin Gradle Plugin to `2.4.20`, and JVM compilation target to Java 17.

### Fixed
<!-- Gene - Dec, 6, 2026: Document duplicate step persistence fix, auto-sanitization, and drag reorder fixes for 1.0.4+7 -->
<!--
- **Activity Step Duplication & Drag-and-Drop Reordering**:
  - Fixed a persistence bug in `TimerListController.addTimer` where newly added steps were appended twice with the same ID, causing missing tiles, empty list gaps, and hidden duplicate steps during playback.
  - Added automatic startup and load sanitization to drop exact duplicate steps and re-key any edited copies in existing routines.
  - Replaced the nested `shrinkWrap` reorderable list with a single scrollable `ReorderableListView`, wired interactive drag handles, and removed the double downward index adjustment in `reorderTimers`.
-->
<!-- Gene - Dec, 2, 2026: Documented iOS notification sound bundling, iOS foreground alert handling, 1h+ pace ring, and zero-secrets CI signing updates for 1.0.4+6 -->
- **iOS Notification Sound Bundling & Alert Lifecycle**:
  - Added Xcode `Copy iOS Notification Sounds` build phase to bundle all 9 Linear PCM `.wav` cues into `Runner.app/` root so iOS `UNNotificationSound` plays custom alarm sounds reliably instead of falling back to the system default.
  - Converted all bundled alarm cues to 16-bit PCM `.wav` (< 30s), added iOS `AppDelegate` platform MethodChannel (`getLocalTimezone`, `openNotificationSettings`), and suppressed duplicate OS banners while the app is active in foreground.
  - Updated iOS CI pipelines to extract `TeamIdentifier` dynamically from the provisioning profile secret with modern `app-store-connect` export options and no hardcoded Team IDs in source control.
- **1h+ Timer Progress Ring**:
  - Displayed visible progress and a 60-second pace ring on timers lasting 1 hour or longer.
- **QA Responsiveness, Accessibility, Validation & Interval Session Sync**:
  - Resolved narrow-screen and large accessibility text-scale layout overflows across navigation tabs, floating session pills, run screens, edit screens, and duration dialogs.
  - Synchronized `IntervalTimer.isActive` state with active and restored background interval sessions and tightened timer/brew form validation and semantics labels.
- **Notification Sound & Multi-Floater Restoration**:
  - Added Android R8/ProGuard `keep.xml` rules for raw alarm sounds, upgraded notification channel importance/audio attributes, and suppressed duplicate in-app completion cues when resuming from a fired background notification.
  - Persisted and restored running Interval and Coffee Brew sessions across cold launches alongside Activity routines.
- **Background Session & Floating Run Restoration**:
  - Persisted active routine state to local Hive storage on all lifecycle transitions (start, pause, resume, preparation completion, and step advancement).
  - Automatically restored running activity routines upon cold boot or notification tap, computing precise elapsed wall-clock time and handling step overshoots.
  - Ensured floating run overlay pill (`_ActivityFloater`) renders immediately on launch with the accurate active step and remaining countdown timer.
  - Handled notification click events to direct user directly to the running routine timer screen.
  - Safely cleared active session records and canceled pending alarms upon routine completion or dismissal.

## [1.0.3] - 2026-11-03

### Added
- **Theme & UI Polish**:
  - Dynamically adapt Coffee Brew screens to modern theme styling and iOS accent colors.
  - Enhanced Brew List screen header typography and iconography.
  - Searchable preset bottom sheet and segmented duration controls.

### Changed
- **Dependencies & SDKs**:
  - Upgraded Flutter SDK constraints and external package dependencies.
  - Enhanced TestFlight and Google Play deployment workflows.

### Fixed
- **Notifications & Background Alarms**:
  - Segmented notification ID allocations per session type to eliminate sound cue conflicts.
  - Pre-scheduled full routine alarm timers during preparation countdowns.
- **Layout & Accessibility**:
  - Resolved text clipping in settings list tiles across large accessibility dynamic type sizes.
  - Added safe area padding and scroll insets to edit screens.

## [1.0.0] - 2026-08-26

### Added
- **Activity Routines**:
  - Multi-step timer sequences with customizable duration, step names, colors, and icons.
  - Drag-and-drop step reordering with real-time sequence updates.
  - Optional sequence looping for continuous circuit training and routines.
- **Preset Library**:
  - Built-in templates for Pomodoro (25m / 5m), Tabata (20s / 10s x 8), Box Breathing (4s / 4s / 4s / 4s), and the 7-Minute Workout.
  - One-tap duplicate and customization into user routine library.
- **Interval Timers**:
  - Flexible interval scheduler across designated time windows (e.g., hourly reminder from 8:00 AM to 5:00 PM).
  - Floating persistent progress overlay while background intervals are running.
- **Pour-Over Coffee Brew Timer**:
  - Dedicated pour-over recipe execution with staged blooms, continuous pours, and drawdowns.
  - Dynamic dose-to-water target weight calculation (grams) based on custom brew ratios.
  - Interactive recipe builder with step invariant validation.
- **Wall-Clock Countdown Engine**:
  - Epoch timestamp-based delta calculations ensuring millisecond precision even when the OS background-throttles the app.
  - Automatic missed-step catch-up upon returning from background.
  - Screen wake-lock toggle during active timer sessions.
- **Audio & Haptic Feedback**:
  - Sound alert engine with multiple bundled high-fidelity sound cues (`alert`, `beep`, `bell`, `chime`, `digital`, `gentle`, `marimba`, `siren`, `timer_complete`).
  - Per-timer sound overrides and global default sound picker.
  - Tactile haptic feedback on state changes, selections, and timer expirations.
- **Theming & Design System**:
  - Material 3 theme engine supporting System, Light, and Dark modes.
  - Dynamic iOS accent color customization.
  - Bespoke Japanese Washi-paper aesthetic for the Coffee Brew experience with warm earth tones and custom typography (`Literata`).
- **Session History & Local Stats**:
  - Offline logging of completed routines, intervals, and brews.
  - Summary stats sheet tracking total focus time and session counts.
- **100% Offline Architecture & Privacy**:
  - Zero network permissions, no telemetry, and no third-party trackers.
  - Local database powered by Hive CE.
  - Apple Privacy Manifest (`PrivacyInfo.xcprivacy`) declaring zero data collection.
