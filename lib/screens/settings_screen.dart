// Gene - Nov, 22, 2026: Convert SettingsScreen to StatefulWidget with WidgetsBindingObserver so notification permission status refreshes on open/resume, and display Notification Permissions tile.
import 'dart:async';

import 'package:flutter/cupertino.dart';
// Gene - Dec, 21, 2026: check TargetPlatform for iOS silent-switch note
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';

import '../components/color_selector.dart';
// Gene - Dec, 26, 2026: import StatsBottomSheet for Settings Stats & History entry
import '../components/stats_bottom_sheet.dart';
import '../controllers/app_controller.dart';
import '../controllers/settings_controller.dart';
import '../models/settings.dart';
import '../services/locator.dart';
import '../theme/app_theme.dart';

// class SettingsScreen extends StatelessWidget {
//   const SettingsScreen({super.key});
//
//   @override
//   Widget build(BuildContext context) {
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (locator.isRegistered<SettingsController>()) {
      unawaited(locator<SettingsController>().refreshNotificationStatus());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        locator.isRegistered<SettingsController>()) {
      unawaited(locator<SettingsController>().refreshNotificationStatus());
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = locator<SettingsController>();
    final appController = locator<AppController>();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;
    final isDark = theme.brightness == Brightness.dark;
    // Gene - Dec, 8, 2026: keep developer link accent readable in light and dark themes
    final linkColor = AppTheme.readableAccent(
      colorScheme.primary,
      isDark: isDark,
    );

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(
            left: 20.0,
            right: 20.0,
            top: 12.0,
            // Gene - Dec, 25, 2026: match other tabs' bottom padding so stacked floaters don't cover Theme Preview
            // bottom: 100.0,
            bottom: 140.0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          colorScheme.primary,
                          colorScheme.primary.withValues(alpha: 0.8),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: colorScheme.primary.withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    // Gene - Dec, 25, 2026: use contrast-safe icon ink on primary gear badge
                    // child: const Icon(
                    //   CupertinoIcons.gear_alt_fill,
                    //   color: Colors.white,
                    //   size: 26,
                    // ),
                    child: Icon(
                      CupertinoIcons.gear_alt_fill,
                      color: AppTheme.onColor(colorScheme.primary),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Settings',
                          style: textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          'Configure your app',
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // APPEARANCE SECTION
              _buildSectionHeader('Appearance', textTheme),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'App Theme',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Coffee wears the washi look everywhere',
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: 14),
                          SignalBuilder(
                            builder:
                                (_) => SizedBox(
                                  width: double.infinity,
                                  // Gene - Nov, 14, 2026: Prevent segment wrapping/overflow at larger text scales and compact viewports.
                                  // child: SegmentedButton<AppThemeStyle>(
                                  //   segments: const [
                                  //     ButtonSegment(
                                  //       value: AppThemeStyle.ios,
                                  //       label: Text('Modern'),
                                  //       icon: Icon(
                                  //         CupertinoIcons.device_phone_portrait,
                                  //         size: 16,
                                  //       ),
                                  //     ),
                                  //     ButtonSegment(
                                  //       value: AppThemeStyle.coffee,
                                  //       label: Text('Coffee'),
                                  //       icon: Icon(Icons.coffee, size: 16),
                                  //     ),
                                  //   ],
                                  //   selected: {appController.themeStyle.value},
                                  //   onSelectionChanged: (selection) {
                                  //     HapticFeedback.selectionClick();
                                  //     appController.setThemeStyle(
                                  //       selection.first,
                                  //     );
                                  //   },
                                  //   style: SegmentedButton.styleFrom(
                                  //     selectedBackgroundColor: colorScheme
                                  //         .primary
                                  //         .withValues(alpha: 0.18),
                                  //     selectedForegroundColor:
                                  //         colorScheme.primary,
                                  //     side: BorderSide(
                                  //       color: AppTheme.separator(
                                  //         isDark: isDark,
                                  //       ),
                                  //       width: 0.8,
                                  //     ),
                                  //     shape: RoundedRectangleBorder(
                                  //       borderRadius: BorderRadius.circular(10),
                                  //     ),
                                  //   ),
                                  // ),
                                  child: SegmentedButton<AppThemeStyle>(
                                    segments: const [
                                      ButtonSegment(
                                        value: AppThemeStyle.ios,
                                        label: Text(
                                          'Modern',
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        icon: Icon(
                                          CupertinoIcons.device_phone_portrait,
                                          size: 16,
                                        ),
                                      ),
                                      ButtonSegment(
                                        value: AppThemeStyle.coffee,
                                        label: Text(
                                          'Coffee',
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        icon: Icon(Icons.coffee, size: 16),
                                      ),
                                    ],
                                    selected: {appController.themeStyle.value},
                                    onSelectionChanged: (selection) {
                                      HapticFeedback.selectionClick();
                                      appController.setThemeStyle(
                                        selection.first,
                                      );
                                    },
                                    style: SegmentedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      selectedBackgroundColor: colorScheme
                                          .primary
                                          .withValues(alpha: 0.18),
                                      selectedForegroundColor:
                                          AppTheme.readableAccent(
                                            colorScheme.primary,
                                            isDark: isDark,
                                          ),
                                      side: BorderSide(
                                        color: AppTheme.separator(
                                          isDark: isDark,
                                        ),
                                        width: 0.8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            'Theme Mode',
                            style: textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 3),
                          // Gene - Nov, 14, 2026: Clarify that Light is the default while System matches device appearance.
                          // Text(
                          //   'System follows your device setting',
                          //   style: textTheme.bodySmall,
                          // ),
                          Text(
                            'Defaults to Light; choose System to match device',
                            style: textTheme.bodySmall,
                          ),
                          const SizedBox(height: 14),
                          SignalBuilder(
                            builder:
                                (_) => SizedBox(
                                  width: double.infinity,
                                  // Gene - Nov, 14, 2026: Prevent theme mode segment label wrapping and overflow on 320px/Ahem/large text.
                                  // child: SegmentedButton<ThemeMode>(
                                  //   segments: const [
                                  //     ButtonSegment(
                                  //       value: ThemeMode.system,
                                  //       label: Text('System'),
                                  //       icon: Icon(
                                  //         CupertinoIcons.device_phone_portrait,
                                  //         size: 16,
                                  //       ),
                                  //     ),
                                  //     ButtonSegment(
                                  //       value: ThemeMode.light,
                                  //       label: Text('Light'),
                                  //       icon: Icon(
                                  //         CupertinoIcons.sun_max_fill,
                                  //         size: 16,
                                  //       ),
                                  //     ),
                                  //     ButtonSegment(
                                  //       value: ThemeMode.dark,
                                  //       label: Text('Dark'),
                                  //       icon: Icon(
                                  //         CupertinoIcons.moon_fill,
                                  //         size: 16,
                                  //       ),
                                  //     ),
                                  //   ],
                                  //   selected: {appController.themeMode.value},
                                  //   onSelectionChanged: (selection) {
                                  //     HapticFeedback.selectionClick();
                                  //     appController.setThemeMode(
                                  //       selection.first,
                                  //     );
                                  //   },
                                  //   style: SegmentedButton.styleFrom(
                                  //     selectedBackgroundColor: colorScheme
                                  //         .primary
                                  //         .withValues(alpha: 0.18),
                                  //     selectedForegroundColor:
                                  //         colorScheme.primary,
                                  //     side: BorderSide(
                                  //       color: AppTheme.separator(
                                  //         isDark: isDark,
                                  //       ),
                                  //       width: 0.8,
                                  //     ),
                                  //     shape: RoundedRectangleBorder(
                                  //       borderRadius: BorderRadius.circular(10),
                                  //     ),
                                  //   ),
                                  // ),
                                  child: SegmentedButton<ThemeMode>(
                                    segments: const [
                                      ButtonSegment(
                                        value: ThemeMode.system,
                                        label: Text(
                                          'System',
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        icon: Icon(
                                          CupertinoIcons.device_phone_portrait,
                                          size: 16,
                                        ),
                                      ),
                                      ButtonSegment(
                                        value: ThemeMode.light,
                                        label: Text(
                                          'Light',
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        icon: Icon(
                                          CupertinoIcons.sun_max_fill,
                                          size: 16,
                                        ),
                                      ),
                                      ButtonSegment(
                                        value: ThemeMode.dark,
                                        label: Text(
                                          'Dark',
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        icon: Icon(
                                          CupertinoIcons.moon_fill,
                                          size: 16,
                                        ),
                                      ),
                                    ],
                                    selected: {appController.themeMode.value},
                                    onSelectionChanged: (selection) {
                                      HapticFeedback.selectionClick();
                                      appController.setThemeMode(
                                        selection.first,
                                      );
                                    },
                                    style: SegmentedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                      ),
                                      selectedBackgroundColor: colorScheme
                                          .primary
                                          .withValues(alpha: 0.18),
                                      selectedForegroundColor:
                                          AppTheme.readableAccent(
                                            colorScheme.primary,
                                            isDark: isDark,
                                          ),
                                      side: BorderSide(
                                        color: AppTheme.separator(
                                          isDark: isDark,
                                        ),
                                        width: 0.8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                          ),
                        ],
                      ),
                    ),
                    // The accent color only drives the iOS theme; Coffee has
                    // its own fixed washi palette.
                    SignalBuilder(
                      builder:
                          (_) =>
                              appController.themeStyle.value ==
                                      AppThemeStyle.coffee
                                  ? const SizedBox.shrink()
                                  : Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Divider(
                                        height: 1,
                                        color: AppTheme.separator(
                                          isDark: isDark,
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(18),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Accent Color',
                                              style: textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                            const SizedBox(height: 12),
                                            ColorSelector(
                                              selectedColor:
                                                  appController
                                                      .themeColor
                                                      .value,
                                              onColorSelected:
                                                  controller.setThemeColor,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),

              // NOTIFICATIONS SECTION
              _buildSectionHeader('Notifications', textTheme),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: Material(
                  // Gives the ListTiles a Material below the painted background so
                  // their ink splashes stay visible.
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      // Gene - Nov, 14, 2026: Merge label and toggle semantics on all four notification switch rows.
                      // SignalBuilder(
                      //   builder:
                      //       (_) => Padding(
                      //         padding: const EdgeInsets.symmetric(
                      //           horizontal: 18,
                      //           vertical: 12,
                      //         ),
                      //         child: Row(
                      //           children: [
                      //             Expanded(
                      //               child: Column(
                      //                 crossAxisAlignment:
                      //                     CrossAxisAlignment.start,
                      //                 children: [
                      //                   Text(
                      //                     'Sound Alerts',
                      //                     style: textTheme.titleSmall?.copyWith(
                      //                       fontWeight: FontWeight.w600,
                      //                     ),
                      //                   ),
                      //                   const SizedBox(height: 2),
                      //                   Text(
                      //                     'Play sound when timer completes',
                      //                     style: textTheme.bodySmall,
                      //                   ),
                      //                 ],
                      //               ),
                      //             ),
                      //             CupertinoSwitch(
                      //               value: appController.soundEnabled.value,
                      //               activeTrackColor: colorScheme.primary,
                      //               onChanged: (value) {
                      //                 HapticFeedback.selectionClick();
                      //                 controller.toggleSound(value);
                      //               },
                      //             ),
                      //           ],
                      //         ),
                      //       ),
                      // ),
                      // Gene - Dec, 25, 2026: make the whole notification switch row tappable for >=48dp touch area
                      SignalBuilder(
                        builder:
                            (_) => MergeSemantics(
                              child: InkWell(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  controller.toggleSound(
                                    !appController.soundEnabled.value,
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Sound Alerts',
                                              style: textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Play sound for step transitions and completed timers',
                                              style: textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Gene - Dec, 25, 2026: drop duplicate keyboard focus stop inside tappable switch row
                                      ExcludeFocus(
                                        child: CupertinoSwitch(
                                          value:
                                              appController.soundEnabled.value,
                                          activeTrackColor: colorScheme.primary,
                                          onChanged: (value) {
                                            HapticFeedback.selectionClick();
                                            controller.toggleSound(value);
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      // SignalBuilder(
                      //   builder:
                      //       (_) => Padding(
                      //         padding: const EdgeInsets.symmetric(
                      //           horizontal: 18,
                      //           vertical: 12,
                      //         ),
                      //         child: Row(
                      //           children: [
                      //             Expanded(
                      //               child: Column(
                      //                 crossAxisAlignment:
                      //                     CrossAxisAlignment.start,
                      //                 children: [
                      //                   Text(
                      //                     'Vibration',
                      //                     style: textTheme.titleSmall?.copyWith(
                      //                       fontWeight: FontWeight.w600,
                      //                     ),
                      //                   ),
                      //                   const SizedBox(height: 2),
                      //                   Text(
                      //                     'Vibrate when timer completes',
                      //                     style: textTheme.bodySmall,
                      //                   ),
                      //                 ],
                      //               ),
                      //             ),
                      //             CupertinoSwitch(
                      //               value: appController.vibrationEnabled.value,
                      //               activeTrackColor: colorScheme.primary,
                      //               onChanged: (value) {
                      //                 HapticFeedback.selectionClick();
                      //                 controller.toggleVibration(value);
                      //               },
                      //             ),
                      //           ],
                      //         ),
                      //       ),
                      // ),
                      SignalBuilder(
                        builder:
                            (_) => MergeSemantics(
                              child: InkWell(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  controller.toggleVibration(
                                    !appController.vibrationEnabled.value,
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Vibration',
                                              style: textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Vibrate when timer completes',
                                              style: textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Gene - Dec, 25, 2026: drop duplicate keyboard focus stop inside tappable switch row
                                      ExcludeFocus(
                                        child: CupertinoSwitch(
                                          value:
                                              appController
                                                  .vibrationEnabled
                                                  .value,
                                          activeTrackColor: colorScheme.primary,
                                          onChanged: (value) {
                                            HapticFeedback.selectionClick();
                                            controller.toggleVibration(value);
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      // Gene - Nov, 8, 2026: Added Countdown Beeps (3-2-1) and Halfway Alert (50%) toggles to SettingsScreen.
                      // SignalBuilder(
                      //   builder:
                      //       (_) => Padding(
                      //         padding: const EdgeInsets.symmetric(
                      //           horizontal: 18,
                      //           vertical: 12,
                      //         ),
                      //         child: Row(
                      //           children: [
                      //             Expanded(
                      //               child: Column(
                      //                 crossAxisAlignment:
                      //                     CrossAxisAlignment.start,
                      //                 children: [
                      //                   Text(
                      //                     'Countdown Beeps (3-2-1)',
                      //                     style: textTheme.titleSmall?.copyWith(
                      //                       fontWeight: FontWeight.w600,
                      //                     ),
                      //                   ),
                      //                   const SizedBox(height: 2),
                      //                   Text(
                      //                     'Short ticks on the final 3 seconds',
                      //                     style: textTheme.bodySmall,
                      //                   ),
                      //                 ],
                      //               ),
                      //             ),
                      //             CupertinoSwitch(
                      //               key: const Key('settings-countdown-beeps'),
                      //               value:
                      //                   appController
                      //                       .countdownBeepsEnabled
                      //                       .value,
                      //               activeTrackColor: colorScheme.primary,
                      //               onChanged: (value) {
                      //                 HapticFeedback.selectionClick();
                      //                 controller.toggleCountdownBeeps(value);
                      //               },
                      //             ),
                      //           ],
                      //         ),
                      //       ),
                      // ),
                      SignalBuilder(
                        builder:
                            (_) => MergeSemantics(
                              child: InkWell(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  controller.toggleCountdownBeeps(
                                    !appController.countdownBeepsEnabled.value,
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Countdown Beeps (3-2-1)',
                                              style: textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Short ticks on final 3s of foreground activity steps',
                                              style: textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Gene - Dec, 25, 2026: drop duplicate keyboard focus stop inside tappable switch row
                                      ExcludeFocus(
                                        child: CupertinoSwitch(
                                          key: const Key(
                                            'settings-countdown-beeps',
                                          ),
                                          value:
                                              appController
                                                  .countdownBeepsEnabled
                                                  .value,
                                          activeTrackColor: colorScheme.primary,
                                          onChanged: (value) {
                                            HapticFeedback.selectionClick();
                                            controller.toggleCountdownBeeps(
                                              value,
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      // SignalBuilder(
                      //   builder:
                      //       (_) => Padding(
                      //         padding: const EdgeInsets.symmetric(
                      //           horizontal: 18,
                      //           vertical: 12,
                      //         ),
                      //         child: Row(
                      //           children: [
                      //             Expanded(
                      //               child: Column(
                      //                 crossAxisAlignment:
                      //                     CrossAxisAlignment.start,
                      //                 children: [
                      //                   Text(
                      //                     'Halfway Alert (50%)',
                      //                     style: textTheme.titleSmall?.copyWith(
                      //                       fontWeight: FontWeight.w600,
                      //                     ),
                      //                   ),
                      //                   const SizedBox(height: 2),
                      //                   Text(
                      //                     'Gentle chime at the midpoint of steps',
                      //                     style: textTheme.bodySmall,
                      //                   ),
                      //                 ],
                      //               ),
                      //             ),
                      //             CupertinoSwitch(
                      //               key: const Key('settings-halfway-warning'),
                      //               value:
                      //                   appController
                      //                       .halfwayWarningEnabled
                      //                       .value,
                      //               activeTrackColor: colorScheme.primary,
                      //               onChanged: (value) {
                      //                 HapticFeedback.selectionClick();
                      //                 controller.toggleHalfwayWarning(value);
                      //               },
                      //             ),
                      //           ],
                      //         ),
                      //       ),
                      // ),
                      SignalBuilder(
                        builder:
                            (_) => MergeSemantics(
                              child: InkWell(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  controller.toggleHalfwayWarning(
                                    !appController.halfwayWarningEnabled.value,
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Halfway Alert (50%)',
                                              style: textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Gentle chime at midpoint of foreground activity steps',
                                              style: textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      // Gene - Dec, 25, 2026: drop duplicate keyboard focus stop inside tappable switch row
                                      ExcludeFocus(
                                        child: CupertinoSwitch(
                                          key: const Key(
                                            'settings-halfway-warning',
                                          ),
                                          value:
                                              appController
                                                  .halfwayWarningEnabled
                                                  .value,
                                          activeTrackColor: colorScheme.primary,
                                          onChanged: (value) {
                                            HapticFeedback.selectionClick();
                                            controller.toggleHalfwayWarning(
                                              value,
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      // Gene - Dec, 26, 2026: add offline voice coaching toggle, speech rate picker, and visual pulse toggle
                      SignalBuilder(
                        builder: (_) {
                          final voiceOn =
                              appController.voiceCoachingEnabled.value;
                          final rate = appController.voiceSpeechRate.value;
                          final selectedRate =
                              rate <= 0.44 ? 0.4 : (rate >= 0.56 ? 0.62 : 0.5);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              MergeSemantics(
                                child: InkWell(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    controller.toggleVoiceCoaching(!voiceOn);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 18,
                                      vertical: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Voice Coaching',
                                                style: textTheme.titleSmall
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Speak steps, pour targets, and 3-2-1 offline',
                                                style: textTheme.bodySmall,
                                              ),
                                            ],
                                          ),
                                        ),
                                        ExcludeFocus(
                                          child: CupertinoSwitch(
                                            key: const Key(
                                              'settings-voice-coaching',
                                            ),
                                            value: voiceOn,
                                            activeTrackColor:
                                                colorScheme.primary,
                                            onChanged: (value) {
                                              HapticFeedback.selectionClick();
                                              controller.toggleVoiceCoaching(
                                                value,
                                              );
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              if (voiceOn)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    0,
                                    18,
                                    14,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        width: double.infinity,
                                        child: SegmentedButton<double>(
                                          segments: const [
                                            ButtonSegment(
                                              value: 0.4,
                                              label: Text(
                                                'Slow',
                                                maxLines: 1,
                                                softWrap: false,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            ButtonSegment(
                                              value: 0.5,
                                              label: Text(
                                                'Normal',
                                                maxLines: 1,
                                                softWrap: false,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            ButtonSegment(
                                              value: 0.62,
                                              label: Text(
                                                'Brisk',
                                                maxLines: 1,
                                                softWrap: false,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ],
                                          selected: {selectedRate},
                                          onSelectionChanged: (selection) {
                                            HapticFeedback.selectionClick();
                                            controller.setVoiceSpeechRate(
                                              selection.first,
                                            );
                                          },
                                          style: SegmentedButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                            ),
                                            selectedBackgroundColor: colorScheme
                                                .primary
                                                .withValues(alpha: 0.18),
                                            selectedForegroundColor:
                                                AppTheme.readableAccent(
                                                  colorScheme.primary,
                                                  isDark: isDark,
                                                ),
                                            side: BorderSide(
                                              color: AppTheme.separator(
                                                isDark: isDark,
                                              ),
                                              width: 0.8,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: TextButton.icon(
                                          key: const Key('settings-test-voice'),
                                          onPressed: () {
                                            HapticFeedback.selectionClick();
                                            controller.previewVoiceCoaching();
                                          },
                                          icon: Icon(
                                            CupertinoIcons.speaker_2_fill,
                                            size: 16,
                                            color: linkColor,
                                          ),
                                          label: Text(
                                            'Test Voice',
                                            style: TextStyle(
                                              color: linkColor,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      SignalBuilder(
                        builder:
                            (_) => MergeSemantics(
                              child: InkWell(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  controller.toggleVisualPulse(
                                    !appController.visualPulseEnabled.value,
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 18,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Visual Pulse Cues',
                                              style: textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Flash screen edges on step changes and 3-2-1',
                                              style: textTheme.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                      ExcludeFocus(
                                        child: CupertinoSwitch(
                                          key: const Key(
                                            'settings-visual-pulse',
                                          ),
                                          value:
                                              appController
                                                  .visualPulseEnabled
                                                  .value,
                                          activeTrackColor: colorScheme.primary,
                                          onChanged: (value) {
                                            HapticFeedback.selectionClick();
                                            controller.toggleVisualPulse(value);
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      SignalBuilder(
                        builder:
                            (_) => ListTile(
                              title: Text(
                                'Default Alarm Sound',
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                appController
                                    .defaultAlarmSound
                                    .value
                                    .displayName,
                                style: textTheme.bodySmall,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 6,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: Icon(
                                      CupertinoIcons.play_circle_fill,
                                      color: AppTheme.readableAccent(
                                        colorScheme.primary,
                                        isDark: isDark,
                                      ),
                                      size: 28,
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      controller.previewAlarmSound(
                                        appController.defaultAlarmSound.value,
                                      );
                                    },
                                    tooltip: 'Preview sound',
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      CupertinoIcons.pencil,
                                      color: colorScheme.onSurfaceVariant,
                                      size: 20,
                                    ),
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      controller.selectDefaultAlarmSound();
                                    },
                                    tooltip: 'Change sound',
                                  ),
                                ],
                              ),
                            ),
                      ),
                      // Gene - Nov, 22, 2026: Added Notification Permissions inspection & system settings deep-link tile.
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      SignalBuilder(
                        builder: (_) {
                          final status = controller.notificationStatus.value;
                          final String subtitleText;
                          final Color? indicatorColor;
                          // Gene - Dec, 21, 2026: show specific iOS alert/sound/provisional and Android full-screen intent states
                          // if (status.notificationsEnabled == false) {
                          //   subtitleText =
                          //       'Disabled — tap to enable timer alerts';
                          //   indicatorColor = colorScheme.error;
                          // } else if (status.exactAlarmsEnabled == false) {
                          //   subtitleText =
                          //       'Exact alarms off — tap to allow precise timing';
                          //   indicatorColor = Colors.orange.shade700;
                          // } else if (status.notificationsEnabled == true) {
                          //   subtitleText =
                          //       'Allowed for background timer alerts';
                          //   indicatorColor = Colors.green.shade600;
                          // } else {
                          //   subtitleText =
                          //       'Manage system notification settings';
                          //   indicatorColor = null;
                          // }
                          if (status.notificationsEnabled == false) {
                            subtitleText =
                                status.iosAlertsEnabled == false
                                    ? 'Alerts off in Settings — tap to enable timer alerts'
                                    : 'Disabled — tap to enable timer alerts';
                            indicatorColor = colorScheme.error;
                          } else if (status.iosProvisionalOnly == true) {
                            subtitleText =
                                'Quiet delivery only — tap to allow alerts and sounds';
                            indicatorColor = Colors.orange.shade700;
                          } else if (status.iosSoundsEnabled == false) {
                            subtitleText =
                                'Sounds off in Settings — tap to enable alert audio';
                            indicatorColor = Colors.orange.shade700;
                          } else if (status.exactAlarmsEnabled == false) {
                            subtitleText =
                                'Exact alarms off — tap to allow precise timing';
                            indicatorColor = Colors.orange.shade700;
                          } else if (status.fullScreenIntentEnabled == false) {
                            subtitleText =
                                'Full-screen alerts off — tap to allow lock-screen alarms';
                            indicatorColor = Colors.orange.shade700;
                          } else if (status.notificationsEnabled == true) {
                            subtitleText =
                                'Allowed for background timer alerts';
                            indicatorColor = Colors.green.shade600;
                          } else {
                            subtitleText =
                                'Manage system notification settings';
                            indicatorColor = null;
                          }

                          return MergeSemantics(
                            child: ListTile(
                              key: const Key(
                                'settings-notification-permissions',
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 6,
                              ),
                              title: Text(
                                'Notification Permissions',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                subtitleText,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall,
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (indicatorColor != null) ...[
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: indicatorColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  Icon(
                                    CupertinoIcons.chevron_right,
                                    size: 18,
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                unawaited(
                                  controller.handleNotificationAccessTap(),
                                );
                              },
                            ),
                          );
                        },
                      ),
                      if (defaultTargetPlatform == TargetPlatform.iOS) ...[
                        Divider(
                          height: 1,
                          color: AppTheme.separator(isDark: isDark),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          child: Text(
                            'Note: background iOS alerts follow your Silent switch and Focus mode settings.',
                            style: textTheme.bodySmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // Gene - Dec, 26, 2026: Data & Backup section for Stats & History plus offline full-app backup/restore
              _buildSectionHeader('Data & Backup', textTheme),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      ListTile(
                        key: const Key('settings-stats-history'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 4,
                        ),
                        leading: Icon(
                          CupertinoIcons.chart_bar_fill,
                          color: AppTheme.readableAccent(
                            colorScheme.primary,
                            isDark: isDark,
                          ),
                        ),
                        title: Text(
                          'Stats & History',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Streaks, 7-day chart, mode totals, and CSV export',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall,
                        ),
                        trailing: Icon(
                          CupertinoIcons.chevron_right,
                          size: 18,
                          color: colorScheme.onSurfaceVariant,
                        ),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(StatsBottomSheet.show(context));
                        },
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      ListTile(
                        key: const Key('settings-export-backup'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 4,
                        ),
                        leading: Icon(
                          CupertinoIcons.share,
                          color: AppTheme.readableAccent(
                            colorScheme.primary,
                            isDark: isDark,
                          ),
                        ),
                        title: Text(
                          'Export Full Backup',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Save routines, brews, logs, alerts, and history (.json)',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall,
                        ),
                        trailing: IconButton(
                          key: const Key('settings-copy-backup'),
                          tooltip: 'Copy backup JSON',
                          icon: Icon(
                            CupertinoIcons.doc_on_doc,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            unawaited(controller.copyFullBackupToClipboard());
                          },
                        ),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(controller.exportFullBackup());
                        },
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      ListTile(
                        key: const Key('settings-restore-backup'),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 4,
                        ),
                        leading: Icon(
                          CupertinoIcons.arrow_down_doc,
                          color: AppTheme.readableAccent(
                            colorScheme.primary,
                            isDark: isDark,
                          ),
                        ),
                        title: Text(
                          'Restore Backup',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Merge or replace from a saved .json backup file',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall,
                        ),
                        trailing: IconButton(
                          key: const Key('settings-paste-backup'),
                          tooltip: 'Paste backup JSON',
                          icon: Icon(
                            CupertinoIcons.doc_on_clipboard,
                            size: 20,
                            color: colorScheme.onSurfaceVariant,
                          ),
                          onPressed: () {
                            HapticFeedback.selectionClick();
                            unawaited(controller.startRestoreFromPaste());
                          },
                        ),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          unawaited(controller.startRestoreFromFile());
                        },
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // ABOUT SECTION
              _buildSectionHeader('About', textTheme),
              const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: Material(
                  // Gives the ListTiles a Material below the painted background so
                  // their ink splashes stay visible.
                  type: MaterialType.transparency,
                  child: Column(
                    children: [
                      ListTile(
                        title: Text(
                          'Version',
                          style: textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        // ListTile gives its trailing widget the width it
                        // asks for, so at accessibility text sizes this value
                        // claimed the whole tile and the title vanished.
                        trailing: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 140),
                          // Gene - Nov 3, 2026: Updated display version string to 1.0.3 for TestFlight release
                          // child: Text(
                          //   '1.0.0',
                          //   textAlign: TextAlign.end,
                          //   overflow: TextOverflow.ellipsis,
                          //   style: textTheme.bodyMedium?.copyWith(
                          //     fontWeight: FontWeight.w700,
                          //   ),
                          // ),
                          // Gene - Nov 6, 2026: Updated display version string to 1.0.4 for Android Closed Testing and iOS TestFlight release
                          // child: Text(
                          //   '1.0.3',
                          //   textAlign: TextAlign.end,
                          //   overflow: TextOverflow.ellipsis,
                          //   style: textTheme.bodyMedium?.copyWith(
                          //     fontWeight: FontWeight.w700,
                          //   ),
                          // ),
                          // Gene - Dec, 6, 2026: bump about card version to 1.0.5
                          // child: Text(
                          //   '1.0.4',
                          //   textAlign: TextAlign.end,
                          //   overflow: TextOverflow.ellipsis,
                          //   style: textTheme.bodyMedium?.copyWith(
                          //     fontWeight: FontWeight.w700,
                          //   ),
                          // ),
                          // Gene - Dec, 21, 2026: bump about card version to 1.0.6
                          // child: Text(
                          //   '1.0.5',
                          //   textAlign: TextAlign.end,
                          //   overflow: TextOverflow.ellipsis,
                          //   style: textTheme.bodyMedium?.copyWith(
                          //     fontWeight: FontWeight.w700,
                          //   ),
                          // ),
                          child: Text(
                            '1.0.6',
                            textAlign: TextAlign.end,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 2,
                        ),
                      ),
                      Divider(
                        height: 1,
                        color: AppTheme.separator(isDark: isDark),
                      ),
                      // ListTile(
                      //   title: Text(
                      //     'Developer',
                      //     style: textTheme.titleSmall?.copyWith(
                      //       fontWeight: FontWeight.w600,
                      //     ),
                      //   ),
                      //   // ListTile gives its trailing widget the width it
                      //   // asks for, so at accessibility text sizes this value
                      //   // claimed the whole tile and the title vanished.
                      //   trailing: ConstrainedBox(
                      //     constraints: const BoxConstraints(maxWidth: 140),
                      //     child: Text(
                      //       'genexis.dev',
                      //       textAlign: TextAlign.end,
                      //       overflow: TextOverflow.ellipsis,
                      //       style: textTheme.bodyMedium?.copyWith(
                      //         fontWeight: FontWeight.w700,
                      //       ),
                      //     ),
                      //   ),
                      //   contentPadding: const EdgeInsets.symmetric(
                      //     horizontal: 18,
                      //     vertical: 2,
                      //   ),
                      // ),
                      // Gene - Dec, 8, 2026: make developer row open genexis.dev in browser
                      Semantics(
                        link: true,
                        child: MergeSemantics(
                          child: ListTile(
                            key: const Key('settings-developer-link'),
                            title: Text(
                              'Developer',
                              style: textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            // Gene - Dec, 25, 2026: widen trailing cap slightly so developer link fits better at large text scale
                            trailing: ConstrainedBox(
                              // constraints: const BoxConstraints(maxWidth: 140),
                              constraints: const BoxConstraints(maxWidth: 168),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Flexible(
                                    child: Text(
                                      SettingsController.developerName,
                                      textAlign: TextAlign.end,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.bodyMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                        color: linkColor,
                                        decoration: TextDecoration.underline,
                                        decorationColor: linkColor,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    CupertinoIcons.arrow_up_right_square,
                                    size: 16,
                                    color: linkColor,
                                  ),
                                ],
                              ),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 2,
                            ),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              unawaited(controller.openDeveloperWebsite());
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 24),

              // THEME PREVIEW SECTION
              _buildSectionHeader('Theme Preview', textTheme),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground(isDark: isDark),
                  borderRadius: BorderRadius.circular(AppTheme.cardRadius),
                  border: Border.all(
                    color: AppTheme.separator(isDark: isDark),
                    width: 0.8,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Theme Sample',
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'This is how your app buttons and highlights look with your chosen accent color.',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () {},
                            child: const Text('Primary Button'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () {},
                            child: const Text('Outlined Button'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title, TextTheme textTheme) {
    // Gene - Dec, 25, 2026: mark section titles as headings for screen readers
    return Semantics(
      header: true,
      child: Text(
        title,
        style: textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}
