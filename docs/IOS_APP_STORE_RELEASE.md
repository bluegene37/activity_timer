<!-- Gene - Dec, 2, 2026: Updated iOS App Store Production Release Guide from 1.0.3 to 1.0.4+6, scrubbed hardcoded Apple Team ID, corrected Export Compliance guidance, and added iOS notification sound bundling & Time-Sensitive entitlement verification -->
<!-- Gene - Dec, 25, 2026: update iOS release guide to 1.0.6+10 and include Android closed testing dispatch commands -->
# Activity Timer - iOS App Store Production Release Guide

This document provides step-by-step instructions for launching **Activity Timer** (`1.0.6`, build `1.0.6+10`) on the Apple App Store and shipping Android Closed Testing (`alpha`).

---

## 📋 Release Summary & Identity

<!-- Gene - Dec, 2, 2026: update App Store name and paired subtitle -->
<!-- Previous values: App Name = `Activity Timer` (14 / 30 chars), Subtitle = `Interval, routine & brew timer` (30 / 30 chars) -->
| Attribute | Value |
|---|---|
| **App Name** | `Activity Timer: Routine & Brew` (30 / 30 chars; Home Screen icon stays `Activity Timer`) |
| **Subtitle** | `Offline HIIT & interval alerts` (30 / 30 chars) |
| **Bundle ID** | `dev.genexis.activitytimer` |
| **Release Version** | `1.0.6` (`pubspec.yaml`: `1.0.6+10`) |
| **Git Tag** | `v1.0.6+10` (or `v1.0.6` for clean semver tag) |
| **Apple Developer Team** | `<YOUR_APPLE_TEAM_ID>` *(configured locally in gitignored `ios/Flutter/LocalSigning.xcconfig` and extracted automatically in CI from `BUILD_PROVISION_PROFILE_BASE64`)* |
| **Device Family** | Universal (`iPhone` & `iPad`) |
| **Minimum OS** | iOS 15.0 |
| **Primary Category** | Health & Fitness |
| **Secondary Category** | Productivity |
| **Age Rating** | 4+ |
| **Privacy Policy URL** | `https://genexis.dev/privacy` *(verified HTTP 200)* |
| **Support URL** | `https://genexis.dev` *(verified HTTP 200; Email: `support@genexis.dev`)* |
| **Marketing URL** | `https://genexis.dev` |

---

## ✅ Technical Readiness Verification (iOS)

- **App Icons & Launch Screen:** All required iPhone, iPad, and `1024×1024` App Store marketing icon PNGs present with zero alpha channel; dark/light `LaunchScreen.storyboard` configured.
- **UIScene Lifecycle:** `UIApplicationSceneManifest` + `FlutterImplicitEngineDelegate` configured in `Info.plist` and `AppDelegate.swift` (iOS 26 / Xcode 27 compliant).
- **Custom Background Notification Sounds:** Xcode `Copy iOS Notification Sounds` build phase bundles all 9 uncompressed 16-bit Linear PCM `.wav` cues (< 30s) directly into `Runner.app/` root so `UNNotificationSound(named:)` plays each custom alarm sound reliably.
- **Privacy Manifests:** `ios/Runner/PrivacyInfo.xcprivacy` (`NSPrivacyTracking = false`, zero collected data) plus SPM plugin manifests (`flutter_local_notifications`, `wakelock_plus`, `package_info_plus`) bundled into `Runner.app`.
- **Export Compliance:** `ITSAppUsesNonExemptEncryption = false` pre-declared in `ios/Runner/Info.plist`.
- **Swift Package Manager:** iOS plugins (`audioplayers_darwin`, `flutter_local_notifications`, `package_info_plus`, `wakelock_plus`) resolved via Flutter 3.50.0 SPM (`FlutterGeneratedPluginSwiftPackage`).

<!-- Gene - Dec, 25, 2026: note that Runner.entitlements exists and CI strips time-sensitive until profile includes it -->
> [!NOTE]
> **Optional Capability - Time Sensitive Notifications:** `AlarmScheduler` schedules alerts with `InterruptionLevel.timeSensitive`. `ios/Runner/Runner.entitlements` enables `com.apple.developer.usernotifications.time-sensitive`, and `scripts/ios_sync_entitlements.py` automatically strips it in CI if the active provisioning profile does not include it yet so signing still passes. Enable **Time Sensitive Notifications** on the `dev.genexis.activitytimer` App ID in Apple Developer Portal, regenerate the App Store Distribution provisioning profile, and update `BUILD_PROVISION_PROFILE_BASE64` to turn it on.

---

## 🎨 Production Screenshots Prepared

Ready-to-upload screenshot packages verified to Apple App Store Connect specifications:

<!-- Gene - Dec, 2, 2026: point to fresh full-bleed 1320x2868 iPhone 6.9 and genuine 2064x2752 iPad 13 simulator captures -->
<!-- Old Nov 5 paths: ios_app_store/iphone/ (1290x2796 bezel) and ios_app_store/ipad/ (letterboxed phone) -->
- **iPhone 6.9" Display (`1320 × 2868` px, 24-bit RGB PNG, Zero Alpha):**  
  `~/Documents/personal_projects/screenshots/activity_timer/ios_app_store/iphone_6.9/` (`01_routines_light.png` – `06_routines_dark.png`)
- **iPad Pro 13" Display (`2064 × 2752` px, 24-bit RGB PNG, Zero Alpha):**  
  `~/Documents/personal_projects/screenshots/activity_timer/ios_app_store/ipad_13/` (`01_routines_light.png` – `06_routines_dark.png`)

*(Optional: Refresh screenshots on a 6.9" iPhone / 13" iPad simulator if you want to showcase the new 1.0.4 Quick Countdown Timer and Alert-by-Time UI.)*

---

## 🔐 Required Secrets & Local Config

### Local Machine (optional — only needed for local signed Xcode/device builds)
```bash
cp ios/Flutter/LocalSigning.xcconfig.example ios/Flutter/LocalSigning.xcconfig
# Set DEVELOPMENT_TEAM = <YOUR_APPLE_TEAM_ID> inside ios/Flutter/LocalSigning.xcconfig
```

### GitHub Repository Secrets (already configured; verify before release)
- `BUILD_CERTIFICATE_BASE64` — Base64-encoded Apple Distribution `.p12` certificate
- `P12_PASSWORD` — Password for the `.p12` certificate
- `BUILD_PROVISION_PROFILE_BASE64` — Base64-encoded App Store Distribution `.mobileprovision` for `dev.genexis.activitytimer` *(Team ID is extracted automatically)*
- `APPSTORE_ISSUER_ID`, `APPSTORE_KEY_ID`, `APPSTORE_PRIVATE_KEY` — App Store Connect API credentials

---

## 🚀 Execution Steps

### Step 1: Pre-Release Quality Check
```bash
# Verify formatting (0 changes)
dart format --output=none --set-exit-if-changed lib test

# Verify static analysis (0 errors, 0 warnings, 0 infos)
flutter analyze --fatal-infos

# Run full test suite (323 passing Flutter tests + 32 Python script tests)
flutter test
python3 -m unittest discover -s scripts -p "test_*.py" -v

# Optional local unsigned archive sanity check
flutter build ipa --release --no-codesign --obfuscate --split-debug-info=build/symbols/ios
```

### Step 2: Trigger Automated CI Release Pipeline
Dispatch the GitHub Actions production release workflow from terminal (or push tag `v1.0.6+10`):
```bash
# Final iOS App Store submission + Android Closed Testing (alpha):
gh workflow run release.yml -f platform=all -f ios_distribution=submit -f track=alpha

# Or stage iOS App Store metadata/build without submitting yet + Android Closed Testing:
gh workflow run release.yml -f platform=all -f ios_distribution=prepare -f track=alpha

# Or iOS App Store only:
gh workflow run release.yml -f platform=ios -f ios_distribution=submit
```

To monitor the workflow in real time:
```bash
gh run watch
```

*(Note: CI builds with `BUILD_NUMBER = 50 + github.run_number` so every upload has a strictly increasing `CFBundleVersion` above previous builds, bundles debug symbols in `ios-release` artifacts, and uploads the signed `.ipa` directly to App Store Connect.)*

---

## 🖥️ Step 3: App Store Connect Final Submission (Web Console)

Once the GitHub Actions build finishes and Apple finishes processing the build (typically 5–15 minutes):

1. **Log in to App Store Connect:**  
   Navigate to [appstoreconnect.apple.com/apps](https://appstoreconnect.apple.com/apps).

2. **Select Activity Timer:**  
   Click on **Activity Timer** (`dev.genexis.activitytimer`).

3. **Create or Open Version `1.0.6`:**  
   - Under iOS App on the left sidebar, open **1.0.6 Prepare for Submission** (or click **+** to create version `1.0.6`).

4. **Upload Screenshots:**  
   <!-- Gene - Dec, 2, 2026: use new full-bleed iphone_6.9 (1320x2868) and genuine ipad_13 (2064x2752) captures -->
   <!-- Old paths: ios_app_store/iphone/ and ios_app_store/ipad/ -->
   - Drag & drop `~/Documents/personal_projects/screenshots/activity_timer/ios_app_store/iphone_6.9/` (`01` – `06`) into the **iPhone 6.9" Display** slot.  
   - Drag & drop `~/Documents/personal_projects/screenshots/activity_timer/ios_app_store/ipad_13/` (`01` – `06`) into the **iPad 13" Display** slot.

5. **Enter Metadata & What's New:**  
   <!-- Gene - Dec, 2, 2026: sync App Store name and subtitle with store_listing.md -->
   <!-- - **Subtitle:** `Interval, routine & brew timer` -->
   - **App Name:** `Activity Timer: Routine & Brew`
   - **Subtitle:** `Offline HIIT & interval alerts`
   - **Keywords:** `timer,interval timer,workout timer,hiit,tabata,routine,coffee timer,pour over,study,fitness timer`
   - **Support URL:** `https://genexis.dev`
   - **Marketing URL:** `https://genexis.dev`
   - **Privacy Policy URL:** `https://genexis.dev/privacy`
   - **Description & What's New in 1.0.6:** Copy from `store/store_listing.md` (or `CHANGELOG.md` `## [1.0.6]`).

6. **Select the Uploaded Build:**  
   - Scroll down to the **Build** section.  
   - Click **+ Select Build**, choose version `1.0.6` (build `60+` from CI), and click **Done**.  
   - **Export Compliance:** `ITSAppUsesNonExemptEncryption` is set to `false` in `Info.plist`, so App Store Connect clears compliance automatically. If ever prompted manually, select **None of the algorithms mentioned above / No** (the app is 100% offline with zero custom encryption).

7. **App Review Information:**  
   - **Sign-In Required:** Leave **Unchecked** (App is 100% offline, zero accounts).  
   - **Contact Information:** Enter your Name, Phone Number, and `support@genexis.dev`.  
   - **Notes:**  
     > "Activity Timer is a 100% offline utility timer for routines, interval workouts, scheduled reminders, and pour-over coffee brewing. No user accounts or network access are required. Audio cues play in the foreground, and custom local notification sounds with Snooze/Dismiss actions fire when backgrounded."

8. **Submit for Review:**  
   - Click **Save** in the top right.  
   - Click **Add for Review**, then click **Submit to App Review**.

---

## 📈 Step 4: Release Options

Under **Version Release**:
- Select **Manually release this version** (recommended) so you control the exact moment the app goes live after Apple approval, or **Automatically release this version**.
