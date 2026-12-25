# Store Listing — Activity Timer

App identity: **Activity Timer** · `dev.genexis.activitytimer` · publisher **genexis.dev**

---

## App Name (≤30 characters)

<!-- Gene - Dec, 2, 2026: use unique App Store name since plain Activity Timer is taken; keep short name for Play and Home Screen -->
<!-- Activity Timer -->
- **App Store:** `Activity Timer: Routine & Brew` *(30 characters)*
- **Google Play / Home Screen Icon:** `Activity Timer` *(14 characters)*

---

## Subtitle (App Store, ≤30 characters)

<!-- Gene - Dec, 2, 2026: pair subtitle with new App Store name to avoid repeating Routine and Brew -->
<!-- Interval, routine & brew timer -->
Offline HIIT & interval alerts

*(30 characters)*

---

## Short Description (Google Play, ≤80 characters)

Offline activity, interval & coffee pour-over timer with custom sound alerts.

*(77 characters)*

---

## Full Description (Both Stores)

Take control of your time with Activity Timer — the versatile, privacy-focused offline timer designed for workouts, multi-step routines, productivity, and precision coffee brewing.

No subscriptions. No advertisements. No accounts. Every feature works completely offline from the moment you install.

---

### 🔥 INTERVAL TIMER (HIIT & WORKOUTS)
- Configure custom Work, Rest, and Prep intervals with round counters.
- Ideal for High-Intensity Interval Training (HIIT), Tabata, boxing rounds, calisthenics, and circuit training.
- Clean high-contrast display with instant color-coded visual cues (green for work, amber for rest).
- Background audio cues: listen to countdown beeps and completion chimes without staring at your screen.

---

### 📋 STEP-BY-STEP ACTIVITY ROUTINES
- Build multi-step routines with personalized names and custom durations for each stage.
- Perfect for morning habits, cooking recipes, yoga sequences, physiotherapy, stretching, and study sessions.
- Reorder steps effortlessly with drag-and-drop.
- Auto-advance or pause between steps depending on your preferred workflow.

---

### ☕ SPECIALTY COFFEE POUR-OVER TIMER
- Dial in your daily brew with a dedicated pour-over mode.
- Calculate exact brew ratios, coffee dose, and water targets in grams.
- Program bloom duration, multi-stage pour intervals, and drawdown times.
- Real-time pour rate guidance to master consistent extraction every morning.

---

### 🔊 AUDIO CUES & BACKGROUND ALARMS
- High-quality audio alert sounds designed to be heard over music or across the room.
- Runs reliably when your phone is locked or while multitasking in other apps.
- Optional screen wake-lock keeps the timer visible without auto-dimming.
- Haptic and vibration feedback for silent gym sessions.

---

### 🎨 REFINED, INTUITIVE DESIGN
- Elegant, minimalist interface that feels right at home on modern devices.
- Seamless Dark Mode and Light Mode support.
- Fast, fluid 120Hz animations with responsive controls.

---

### 🔒 100% PRIVATE & OFFLINE
- Activity Timer collects zero personal data, contains no trackers, and makes zero network requests.
- All routines, workouts, and settings are saved locally on your device.

---

## Keywords (App Store, ≤100 characters)

timer,interval timer,workout timer,hiit,tabata,routine,coffee timer,pour over,study,fitness timer

*(98 characters)*

---

## Category

- **Google Play:** Health & Fitness (Secondary / Alternative: Productivity)
- **App Store:** Health & Fitness (Secondary: Productivity)

---

## Content Rating (Google Play Questionnaire)

- **Violence / Sensitive Content:** None
- **User-to-User Interaction / UGC:** None
- **Location Sharing:** None
- **Digital Purchases:** None
- **Expected Rating:** Everyone (PEGI 3 / USK 0)

---

<!-- Gene - Dec, 25, 2026: replace outdated USE_EXACT_ALARM note with SCHEDULE_EXACT_ALARM and USE_FULL_SCREEN_INTENT -->
<!--
## Google Play Console: Exact Alarm Declaration (`USE_EXACT_ALARM`)

When prompted on the App Content → Exact Alarms page in Play Console:

1. **Category:** Choose **Alarms or Timers**.
2. **Core Use Case Explanation:**  
   > "Activity Timer is a dedicated workout interval, routine, and coffee pour-over timer. The USE_EXACT_ALARM permission is critical to ensure that time-sensitive interval transitions and completion alerts ring at the exact second configured by the user, even when the device is in Doze or deep sleep mode."
-->
## Google Play Console: Exact Alarm & Full-Screen Intent Permissions

`android/app/src/main/AndroidManifest.xml` uses `SCHEDULE_EXACT_ALARM` and `USE_FULL_SCREEN_INTENT` (it does not declare `USE_EXACT_ALARM`).

1. **Exact Alarms (`SCHEDULE_EXACT_ALARM`):** Users can grant or revoke exact timing from Android Settings. If Play Console asks why it is declared, explain that interval transitions and countdown completion alerts need second-level accuracy even in Doze mode.
2. **Full-Screen Intent (`USE_FULL_SCREEN_INTENT`):** Declared only for lock-screen completion alerts on Android 14+. If Play Console asks for a core use case, select **Alarms and Timers**.

---

## Google Play Console: Data Safety Declarations

- **Does your app collect or share any user data?**  
  Select **No**.
- **Is all user data encrypted in transit?**  
  Select **N/A** (app does not transfer data to external servers).
- **Does your app provide a way for users to request data deletion?**  
  Select **No** (data is stored only locally; uninstalling or clearing app data deletes all local files).

---

## Assets Ready for Upload

- [x] **App Icon (512×512 PNG, 32-bit, no transparency):** `store/play_store_icon_512.png`
- [x] **Feature Graphic (1024×500 PNG, RGB):** `store/feature_graphic_1024x500.png`
- [x] **Screenshots (10 captures):** `~/Documents/personal_projects/screenshots/activity_timer/1.png` through `10.png`
- [x] **Privacy Policy Source:** `store/privacy_policy.md` (host on genexis.dev or github.io)
- [x] **Production App Bundle (.aab):** `build/app/outputs/bundle/release/app-release.aab`

<!-- Gene - Nov 5, 2026: Added Apple App Store Connect configuration, metadata, and screenshot asset paths for iOS production release -->
---

## 🍎 Apple App Store Connect Release Metadata

<!-- Gene - Dec, 2, 2026: update App Store name and paired subtitle -->
<!-- Previous values: App Name = `Activity Timer` (14/30), Subtitle = `Interval, routine & brew timer` (30/30) -->
| Field | Value / Setting |
|---|---|
| **App Name** | `Activity Timer: Routine & Brew` *(30/30 characters; Home Screen stays `Activity Timer`)* |
| **Subtitle** | `Offline HIIT & interval alerts` *(30/30 characters)* |
| **Bundle ID** | `dev.genexis.activitytimer` |
| **SKU** | `dev.genexis.activitytimer` |
| **Primary Language** | English (U.S.) |
| **Primary Category** | Health & Fitness |
| **Secondary Category** | Productivity |
| **Keywords** | `timer,interval timer,workout timer,hiit,tabata,routine,coffee timer,pour over,study,fitness timer` *(98/100 characters)* |
| **Support URL** | `https://genexis.dev` |
| **Marketing URL** | `https://genexis.dev` |
| **Privacy Policy URL** | `https://genexis.dev/privacy` |
| **Copyright** | `2026 genexis.dev` |

### 🔒 App Privacy (App Store Connect Questionnaire)
- **Data Collection:** Select **"No, we do not collect data from this app"**.
- **Tracking:** No data is used to track users across third-party websites or apps.
- **Privacy Manifest:** Configured via `ios/Runner/PrivacyInfo.xcprivacy` with `NSPrivacyTracking = false`.

### 🛡️ App Review Information
- **Sign-In Required:** **No** (Unchecked).
- **Contact Information:** `<Your Name>` (`support@genexis.dev`).
- **Notes for Reviewer:**  
  > "Activity Timer is an offline utility timer application designed for workouts, habits, and specialty coffee brewing. All routines, intervals, and pour-over timers operate completely offline without user accounts or external network connectivity. Sound cues and timer transitions trigger both in-foreground and via local notifications when backgrounded."

<!-- Gene - Dec, 25, 2026: add 1.0.6 release notes above 1.0.4 history -->
### What's New in 1.0.6 (App Store Connect & Google Play Release Notes)
> - **Interval Cards & Pause Fix:** Clear Running and Paused status badges with Start, Open, and Stop buttons on every interval card, plus paused countdowns now stay frozen until you resume.
> - **Notification & Permission Reliability:** In-app checks for notification, exact-alarm, and Android lock-screen full-screen alert permissions, plus fixes keeping background Snooze, Dismiss, and recurring alerts in sync.
> - **Settings Developer Link:** Tapping Developer in Settings now opens `genexis.dev` in your browser.
> - **Accessibility & Polish:** Better light and dark contrast, larger tap targets on floater close and weekday chips, cleaner Preset Library tab switching, a coffee icon for brew history, and safer interval alarm count limits.

<!-- Gene - Dec, 2, 2026: Added App Store What's New in 1.0.4 copy and corrected Export Compliance guidance for ITSAppUsesNonExemptEncryption = false -->
### ✨ What's New in 1.0.4 (App Store Connect Release Notes)
> - **Quick Countdown Timer:** Launch 1-tap countdowns (`1m`, `3m`, `5m`, `10m`, `15m`, `30m`) or pick a custom `H:M:S` duration straight from the Routines tab.
> - **Alert at Time & Weekday Recurrence:** Schedule single-clock reminders alongside interval windows with Every Day, Weekdays, Weekends, One-time, or custom day-of-week toggles.
> - **Snooze & Extend Controls:** Add `+1m` or `+5m` during an active timer, or trigger `Snooze 5m` and `Dismiss` directly from iOS notifications.
> - **3-2-1 Countdown & Halfway Cues:** Optional final 3-second countdown beeps and 50% halfway warning audio cues in Settings.
> - **iOS Alarm Sound & Session Reliability:** Custom `.wav` alarm sounds now play natively in iOS background notifications, with reliable multi-timer floating restoration across app launches and a 60s pace ring on 1h+ timers.

### ⚖️ Export Compliance & Rights
<!-- - **Does your app use encryption?** Select **Yes**, then select **Yes** for exempt encryption. -->
- **Does your app use encryption?** Handled automatically by `ITSAppUsesNonExemptEncryption = false` in `ios/Runner/Info.plist`. If ever prompted manually in App Store Connect, select **No** (100% offline utility, zero custom encryption or networking).
- **Age Rating:** **4+** (No unrestricted web access, no user content, no gambling, no violence).

<!-- Gene - Dec, 2, 2026: update iOS screenshot paths to fresh 1320x2868 iPhone 6.9 and genuine 2064x2752 iPad 13 captures -->
<!-- Old paths: ios_app_store/iphone/ (1290x2796) and ios_app_store/ipad/ -->
### 📱 iOS Production Screenshots Ready for Upload
- [x] **iPhone 6.9" Display (1320 × 2868 PNG, 24-bit RGB, zero alpha):**  
  `~/Documents/personal_projects/screenshots/activity_timer/ios_app_store/iphone_6.9/` (`01_routines_light.png` – `06_routines_dark.png`)
- [x] **iPad 13" Display (2064 × 2752 PNG, 24-bit RGB, zero alpha):**  
  `~/Documents/personal_projects/screenshots/activity_timer/ios_app_store/ipad_13/` (`01_routines_light.png` – `06_routines_dark.png`)

