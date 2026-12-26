import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:signals/signals_flutter.dart';

import '../controllers/activity_list_controller.dart';
import '../controllers/activity_run_controller.dart';
// Gene - Dec, 26, 2026: import AppController to observe selectedTab changes from OS shortcuts/Siri
import '../controllers/app_controller.dart';
import '../controllers/brew_controller.dart';
import '../controllers/brew_run_controller.dart';
import '../controllers/interval_run_controller.dart';
import '../controllers/interval_timer_controller.dart';
import '../routes/app_pages.dart';
import '../routes/app_routes.dart';
import '../screens/activity_list_screen.dart';
import '../screens/brew_list_screen.dart';
import '../screens/interval_timer_list_screen.dart';
import '../screens/settings_screen.dart';
import '../services/activity_session_service.dart';
// Gene - Nov, 22, 2026: Wire foreground/background lifecycle state into LocalNotificationAlarmScheduler to eliminate Android double audio.
import '../services/alarm_scheduler.dart';
import '../services/brew_session_service.dart';
import '../services/interval_session_service.dart';
import '../services/locator.dart';
import '../theme/app_theme.dart';
import '../theme/brew_theme.dart';

class MainNavigation extends StatefulWidget {
  const MainNavigation({super.key});

  @override
  State<MainNavigation> createState() => _MainNavigationState();
}

// Gene - Nov, 7, 2026: Preserved original _MainNavigationState declaration without WidgetsBindingObserver.
// class _MainNavigationState extends State<MainNavigation> {
// Gene - Nov, 7, 2026: Added WidgetsBindingObserver to persist active sessions when backgrounded and sync/restore running floaters immediately upon resuming to foreground.
class _MainNavigationState extends State<MainNavigation>
    with WidgetsBindingObserver {
  int _currentIndex = 0;
  // Gene - Dec, 26, 2026: keep selected tab synced with AppController.selectedTab for OS shortcuts
  EffectCleanup? _tabSyncCleanup;

  // Gene - Nov, 22, 2026: Track app foreground state in LocalNotificationAlarmScheduler and flush/suppress Android OS alarms across lifecycle transitions.
  // @override
  // void initState() {
  //   super.initState();
  //   WidgetsBinding.instance.addObserver(this);
  // }
  //
  // @override
  // void dispose() {
  //   WidgetsBinding.instance.removeObserver(this);
  //   super.dispose();
  // }
  //
  // @override
  // void didChangeAppLifecycleState(AppLifecycleState state) {
  //   if (state == AppLifecycleState.inactive) {
  //     unawaited(ActivitySessionService().persistActiveSession());
  //     unawaited(IntervalSessionService().persistActiveSession());
  //     unawaited(BrewSessionService().persistActiveSession());
  //   } else if (state == AppLifecycleState.hidden ||
  //       state == AppLifecycleState.paused) {
  //     unawaited(ActivitySessionService().onEnterBackground());
  //     unawaited(IntervalSessionService().onEnterBackground());
  //     unawaited(BrewSessionService().onEnterBackground());
  //   } else if (state == AppLifecycleState.resumed) {
  //     unawaited(ActivitySessionService().syncOrRestore());
  //     unawaited(IntervalSessionService().syncOrRestore());
  //     unawaited(BrewSessionService().syncOrRestore());
  //   }
  // }
  // Gene - Dec, 21, 2026: cancel stale unfired alarms on startup, stop flushing Android alarms on inactive, and catch up missed cues after resume
  // @override
  // void initState() {
  //   super.initState();
  //   WidgetsBinding.instance.addObserver(this);
  //   LocalNotificationAlarmScheduler.setAppInForeground(true);
  // }
  //
  // @override
  // void dispose() {
  //   LocalNotificationAlarmScheduler.setAppInForeground(false);
  //   WidgetsBinding.instance.removeObserver(this);
  //   super.dispose();
  // }
  //
  // @override
  // void didChangeAppLifecycleState(AppLifecycleState state) {
  //   if (state == AppLifecycleState.inactive) {
  //     unawaited(ActivitySessionService().persistActiveSession());
  //     unawaited(IntervalSessionService().persistActiveSession());
  //     unawaited(BrewSessionService().persistActiveSession());
  //     unawaited(LocalNotificationAlarmScheduler.onAppBackgrounded());
  //   } else if (state == AppLifecycleState.hidden ||
  //       state == AppLifecycleState.paused) {
  //     unawaited(ActivitySessionService().onEnterBackground());
  //     unawaited(IntervalSessionService().onEnterBackground());
  //     unawaited(BrewSessionService().onEnterBackground());
  //     unawaited(LocalNotificationAlarmScheduler.onAppBackgrounded());
  //   } else if (state == AppLifecycleState.resumed) {
  //     unawaited(LocalNotificationAlarmScheduler.onAppForegrounded());
  //     unawaited(ActivitySessionService().syncOrRestore());
  //     unawaited(IntervalSessionService().syncOrRestore());
  //     unawaited(BrewSessionService().syncOrRestore());
  //   }
  // }
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(LocalNotificationAlarmScheduler.onAppForegrounded());
    if (locator.isRegistered<AppController>()) {
      final appController = locator<AppController>();
      _currentIndex = appController.selectedTab.value.clamp(
        0,
        _screens.length - 1,
      );
      _tabSyncCleanup = effect(() {
        final next = appController.selectedTab.value.clamp(
          0,
          _screens.length - 1,
        );
        if (mounted && _currentIndex != next) {
          setState(() {
            _currentIndex = next;
          });
        }
      });
    }
  }

  @override
  void dispose() {
    _tabSyncCleanup?.call();
    _tabSyncCleanup = null;
    LocalNotificationAlarmScheduler.setAppInForeground(false);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      unawaited(ActivitySessionService().persistActiveSession());
      unawaited(IntervalSessionService().persistActiveSession());
      unawaited(BrewSessionService().persistActiveSession());
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      unawaited(ActivitySessionService().onEnterBackground());
      unawaited(IntervalSessionService().onEnterBackground());
      unawaited(BrewSessionService().onEnterBackground());
      unawaited(LocalNotificationAlarmScheduler.onAppBackgrounded());
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_handleAppResumed());
    }
  }

  Future<void> _handleAppResumed() async {
    // Gene - Dec, 25, 2026: replay any Hive-free background snooze/dismiss before onAppForegrounded touches alarms
    await LocalNotificationAlarmScheduler.drainPendingBackgroundActionJournal();
    await LocalNotificationAlarmScheduler.onAppForegrounded();
    final playMissedActivity =
        LocalNotificationAlarmScheduler.consumeUnfiredCancelledOnResume(
          LocalNotificationAlarmScheduler.activityIdBase,
        );
    final playMissedInterval =
        LocalNotificationAlarmScheduler.consumeUnfiredCancelledOnResume(
          LocalNotificationAlarmScheduler.intervalIdBase,
        );
    final playMissedBrew =
        LocalNotificationAlarmScheduler.consumeUnfiredCancelledOnResume(
          LocalNotificationAlarmScheduler.brewIdBase,
        );
    await ActivitySessionService().syncOrRestore(
      playMissedCue: playMissedActivity,
    );
    await IntervalSessionService().syncOrRestore(
      playMissedCue: playMissedInterval,
    );
    await BrewSessionService().syncOrRestore(playMissedCue: playMissedBrew);
  }

  final List<Widget> _screens = [
    const ActivityListScreen(),
    const BrewListScreen(),
    const IntervalTimerListScreen(),
    const SettingsScreen(),
  ];

  void _onTabSelected(int index) {
    if (_currentIndex != index) {
      HapticFeedback.selectionClick();
      setState(() {
        _currentIndex = index;
      });
      if (locator.isRegistered<AppController>()) {
        locator<AppController>().selectedTab.value = index;
      }
    }
  }

  // Gene - Oct, 9, 2026: Preserved original _buildFloatingActionButton implementation.
  // Widget? _buildFloatingActionButton(ColorScheme colorScheme) {
  //   if (_currentIndex == 0) {
  //     return FloatingActionButton.extended(
  //       heroTag: 'activity_list_fab',
  //       onPressed: () {
  //         HapticFeedback.selectionClick();
  //         locator<ActivityListController>().addNewSequence();
  //       },
  //       backgroundColor: colorScheme.primary,
  //       foregroundColor: Colors.white,
  //       elevation: 4,
  //       icon: const Icon(CupertinoIcons.plus, size: 18),
  //       label: const Text(
  //         'New Routine',
  //         style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.2),
  //       ),
  //     );
  //   } else if (_currentIndex == 1) {
  //     return FloatingActionButton.extended(
  //       heroTag: 'brew_list_fab',
  //       onPressed: () {
  //         HapticFeedback.selectionClick();
  //         unawaited(locator<BrewController>().addNewBrew());
  //       },
  //       backgroundColor: colorScheme.primary,
  //       foregroundColor: Colors.white,
  //       elevation: 4,
  //       icon: const Icon(CupertinoIcons.plus, size: 18),
  //       label: const Text(
  //         'New Brew',
  //         style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.2),
  //       ),
  //     );
  //   } else if (_currentIndex == 2) {
  //     return FloatingActionButton.extended(
  //       heroTag: 'interval_timer_list_fab',
  //       onPressed: () {
  //         HapticFeedback.selectionClick();
  //         locator<IntervalTimerController>().addNewIntervalTimer();
  //       },
  //       backgroundColor: colorScheme.primary,
  //       foregroundColor: Colors.white,
  //       elevation: 4,
  //       icon: const Icon(CupertinoIcons.plus, size: 18),
  //       label: const Text(
  //         'New Interval',
  //         style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: -0.2),
  //       ),
  //     );
  //   }
  //   return null;
  // }

  // Gene - Oct, 9, 2026: Made the create/add action buttons ("New Routine", "New Brew", "New Interval")
  // a smaller oblong pill size (40pt height) with StadiumBorder for proportional rounded corners,
  // refined 16pt horizontal padding, 6pt icon-label spacing, and 16pt plus icon.
  Widget? _buildFloatingActionButton(ColorScheme colorScheme) {
    if (_currentIndex == 0) {
      return SizedBox(
        // Gene - Nov, 14, 2026: Raise FAB height from 40 to 48pt for >= 44pt tap target compliance.
        // height: 40,
        height: 48,
        child: FloatingActionButton.extended(
          heroTag: 'activity_list_fab',
          onPressed: () {
            HapticFeedback.selectionClick();
            locator<ActivityListController>().addNewSequence();
          },
          backgroundColor: colorScheme.primary,
          // Gene - Nov, 14, 2026: Use luminance-aware foreground contrast on primary accent fill.
          // foregroundColor: Colors.white,
          foregroundColor: AppTheme.onColor(colorScheme.primary),
          elevation: 3,
          shape: const StadiumBorder(),
          extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
          extendedIconLabelSpacing: 6,
          icon: const Icon(CupertinoIcons.plus, size: 16),
          label: const Text(
            'New Routine',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
        ),
      );
    } else if (_currentIndex == 1) {
      return SizedBox(
        // Gene - Nov, 14, 2026: Raise FAB height from 40 to 48pt for >= 44pt tap target compliance.
        // height: 40,
        height: 48,
        child: FloatingActionButton.extended(
          heroTag: 'brew_list_fab',
          onPressed: () {
            HapticFeedback.selectionClick();
            unawaited(locator<BrewController>().addNewBrew());
          },
          backgroundColor: colorScheme.primary,
          // Gene - Nov, 14, 2026: Use luminance-aware foreground contrast on primary accent fill.
          // foregroundColor: Colors.white,
          foregroundColor: AppTheme.onColor(colorScheme.primary),
          elevation: 3,
          shape: const StadiumBorder(),
          extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
          extendedIconLabelSpacing: 6,
          icon: const Icon(CupertinoIcons.plus, size: 16),
          label: const Text(
            'New Brew',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
        ),
      );
    } else if (_currentIndex == 2) {
      return SizedBox(
        // Gene - Nov, 14, 2026: Raise FAB height from 40 to 48pt for >= 44pt tap target compliance.
        // height: 40,
        height: 48,
        child: FloatingActionButton.extended(
          heroTag: 'interval_timer_list_fab',
          onPressed: () {
            HapticFeedback.selectionClick();
            locator<IntervalTimerController>().addNewIntervalTimer();
          },
          backgroundColor: colorScheme.primary,
          // Gene - Nov, 14, 2026: Use luminance-aware foreground contrast on primary accent fill.
          // foregroundColor: Colors.white,
          foregroundColor: AppTheme.onColor(colorScheme.primary),
          elevation: 3,
          shape: const StadiumBorder(),
          extendedPadding: const EdgeInsets.symmetric(horizontal: 16),
          extendedIconLabelSpacing: 6,
          icon: const Icon(CupertinoIcons.plus, size: 16),
          label: const Text(
            'New Interval',
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
        ),
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final barBackground = AppTheme.cardBackground(
      isDark: isDark,
    ).withValues(alpha: isDark ? 0.8 : 0.88);
    final borderColor = AppTheme.separator(isDark: isDark);

    return Scaffold(
      extendBody: true,
      body: IndexedStack(index: _currentIndex, children: _screens),
      floatingActionButton: _buildFloatingActionButton(colorScheme),
      // The session chips live in the bottom bar rather than floating over
      // the body, so the Scaffold lifts the FAB above them instead of
      // letting the two overlap. Each chip renders nothing when its session
      // is idle, so the bar collapses back to the nav strip.
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ActivityFloater(),
                _IntervalFloater(),
                _BrewFloater(),
              ],
            ),
          ),
          ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: barBackground,
                  border: Border(
                    top: BorderSide(color: borderColor, width: 0.6),
                  ),
                ),
                child: SafeArea(
                  top: false,
                  // A minimum, not a fixed height: at 52 the icon-plus-label
                  // column clipped its own labels on 375pt-wide phones at the
                  // default text size, and worse at accessibility scales.
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Row(
                      children: [
                        _buildNavItem(
                          context: context,
                          index: 0,
                          label: 'Activities',
                          icon: CupertinoIcons.timer,
                          selectedIcon: CupertinoIcons.timer_fill,
                          colorScheme: colorScheme,
                        ),
                        _buildNavItem(
                          context: context,
                          index: 1,
                          label: 'Brew',
                          icon: Icons.coffee_outlined,
                          selectedIcon: Icons.coffee,
                          colorScheme: colorScheme,
                        ),
                        _buildNavItem(
                          context: context,
                          index: 2,
                          label: 'Intervals',
                          icon: CupertinoIcons.stopwatch,
                          selectedIcon: CupertinoIcons.stopwatch_fill,
                          colorScheme: colorScheme,
                        ),
                        _buildNavItem(
                          context: context,
                          index: 3,
                          label: 'Settings',
                          icon: CupertinoIcons.gear_alt,
                          selectedIcon: CupertinoIcons.gear_alt_fill,
                          colorScheme: colorScheme,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNavItem({
    required BuildContext context,
    required int index,
    required String label,
    required IconData icon,
    required IconData selectedIcon,
    required ColorScheme colorScheme,
  }) {
    final isSelected = _currentIndex == index;
    // Gene - Dec, 25, 2026: keep active tab color contrast-safe and expose selected tab semantics
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // final activeColor = colorScheme.primary;
    final activeColor = AppTheme.readableAccent(
      colorScheme.primary,
      isDark: isDark,
    );
    final inactiveColor = colorScheme.onSurfaceVariant;

    // Gene - Dec, 25, 2026: keep InkWell in semantics tree so screen readers can tap tabs
    // return Expanded(
    //   child: Semantics(
    //     selected: isSelected,
    //     button: true,
    //     label: '$label, tab ${index + 1} of 4',
    //     excludeSemantics: true,
    //     child: Material(
    //       color: Colors.transparent,
    //       child: InkWell(
    //         onTap: () => _onTabSelected(index),
    //         splashColor: Colors.transparent,
    //         highlightColor: Colors.transparent,
    //         child: Column(
    //           mainAxisAlignment: MainAxisAlignment.center,
    //           children: [
    //             Icon(
    //               isSelected ? selectedIcon : icon,
    //               size: 24,
    //               color: isSelected ? activeColor : inactiveColor,
    //             ),
    //             const SizedBox(height: 3),
    //             Text(
    //               label,
    //               maxLines: 1,
    //               softWrap: false,
    //               overflow: TextOverflow.ellipsis,
    //               textScaler: TextScaler.linear(
    //                 MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3),
    //               ),
    //               style: TextStyle(
    //                 fontSize: 10,
    //                 fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
    //                 color: isSelected ? activeColor : inactiveColor,
    //                 letterSpacing: -0.1,
    //               ),
    //             ),
    //           ],
    //         ),
    //       ),
    //     ),
    //   ),
    // );
    return Expanded(
      child: Semantics(
        selected: isSelected,
        button: true,
        label: '$label, tab ${index + 1} of 4',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _onTabSelected(index),
            splashColor: Colors.transparent,
            highlightColor: Colors.transparent,
            // Gene - Dec, 25, 2026: enforce 52pt tappable height on each tab InkWell so hit target clears 44pt iOS / 48dp Android
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: ExcludeSemantics(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isSelected ? selectedIcon : icon,
                      size: 24,
                      color: isSelected ? activeColor : inactiveColor,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      // The icon already carries the meaning, so the label is
                      // capped well below the system maximum: unbounded scaling
                      // pushes the nav strip over a third of the screen.
                      textScaler: TextScaler.linear(
                        MediaQuery.textScalerOf(
                          context,
                        ).scale(1).clamp(1.0, 1.3),
                      ),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight:
                            isSelected ? FontWeight.w700 : FontWeight.w500,
                        color: isSelected ? activeColor : inactiveColor,
                        letterSpacing: -0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The minimized brew: a washi pill floating above the nav bar whenever a
/// started, unfinished brew lives in [BrewSessionService]. Tapping it
/// reopens the full run screen on the same controller; the close button
/// ends the brew.
class _BrewFloater extends StatelessWidget {
  String _clock(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final session = BrewSessionService();
    // Gene - Oct, 9, 2026: Preserved original palette resolution.
    // final palette = BrewTheme.paletteFor(Theme.of(context).brightness);

    // Gene - Oct, 9, 2026: Resolved palette via BrewTheme.of(context) so the
    // floater chip matches the active app theme (Modern or Coffee).
    final palette = BrewTheme.of(context);

    return SignalBuilder(
      builder: (_) {
        final BrewRunController? controller = session.active.value;
        if (controller == null || !session.hasBrewInProgress) {
          return const SizedBox.shrink();
        }

        final target = controller.currentTarget;
        final label =
            target == null
                ? controller.currentStep.name
                : '${controller.currentStep.name} · pour to ${target}g';

        return Padding(
          // Gap above this chip when it shares the column with another.
          // Gene - Nov, 14, 2026: Tighten vertical spacing and inner padding when 3 floaters stack on compact screens.
          // padding: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.only(top: 6),
          child: Material(
            key: const Key('brew-floater'),
            color: palette.paperRaised,
            elevation: 6,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              side: BorderSide(color: palette.hairline),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              onTap:
                  () => unawaited(
                    AppPages.push<dynamic>(
                      Routes.brew,
                      extra: controller.recipe,
                    ),
                  ),
              child: Padding(
                // padding: const EdgeInsets.symmetric(
                //   horizontal: 14,
                //   vertical: 10,
                // ),
                // padding: const EdgeInsets.symmetric(
                //   horizontal: 14,
                //   vertical: 8,
                // ),
                // Gene - Dec, 25, 2026: trim vertical padding so 44x44 close button keeps floater compact
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Icon(Icons.coffee, size: 18, color: palette.lead),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _clock(controller.stepRemaining),
                      style: TextStyle(
                        // Gene - Dec, 23, 2026: dim brew floater clock while paused
                        // color:
                        //     controller.isPouring
                        //         ? palette.lead
                        //         : palette.inkSoft,
                        color:
                            controller.isRunning.value && controller.isPouring
                                ? palette.lead
                                : palette.inkSoft,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      key: const Key('brew-floater-close'),
                      icon: Icon(Icons.close, size: 16, color: palette.inkSoft),
                      padding: EdgeInsets.zero,
                      // Gene - Dec, 25, 2026: enlarge close target to 44x44 for iOS tap target rules
                      // constraints: const BoxConstraints(
                      //   minWidth: 32,
                      //   minHeight: 32,
                      // ),
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      tooltip: 'End brew',
                      onPressed: session.clear,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The minimized interval schedule: a pill floating above the nav bar
/// whenever an unfinished session lives in [IntervalSessionService].
/// Tapping it reopens the full run screen on the same controller; the close
/// button ends the session.
class _IntervalFloater extends StatelessWidget {
  String _clock(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;
    final seconds = duration.inSeconds % 60;
    final mmss =
        '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
    return hours > 0 ? '$hours:$mmss' : mmss;
  }

  @override
  Widget build(BuildContext context) {
    final session = IntervalSessionService();
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Gene - Dec, 23, 2026: match orange paused accent used on interval cards and run screen
    final pausedAccent = AppTheme.readableAccent(
      AppTheme.iosOrange,
      isDark: isDark,
    );
    // Gene - Dec, 25, 2026: keep interval floater accent readable on light and dark pills
    final activeAccent = AppTheme.readableAccent(
      colorScheme.primary,
      isDark: isDark,
    );

    return SignalBuilder(
      builder: (_) {
        final IntervalRunController? controller = session.active.value;
        if (controller == null || !session.hasSessionInProgress) {
          return const SizedBox.shrink();
        }
        final isRunning = controller.isRunning.value;

        final label =
            '${controller.timer.name} · alarm '
            '${controller.currentAlarmIndex.value + 1} of '
            '${controller.allAlarmTimes.length}';

        return Padding(
          // Gene - Nov, 14, 2026: Tighten vertical spacing and inner padding when 3 floaters stack on compact screens.
          // padding: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.only(top: 6),
          child: Material(
            key: const Key('interval-floater'),
            color: colorScheme.surfaceContainerHigh,
            elevation: 6,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              onTap:
                  () => unawaited(
                    AppPages.push<dynamic>(
                      Routes.intervalTimer,
                      extra: controller.timer,
                    ),
                  ),
              child: Padding(
                // padding: const EdgeInsets.symmetric(
                //   horizontal: 14,
                //   vertical: 10,
                // ),
                // padding: const EdgeInsets.symmetric(
                //   horizontal: 14,
                //   vertical: 8,
                // ),
                // Gene - Dec, 25, 2026: trim vertical padding so 44x44 close button keeps floater compact
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Icon(
                      CupertinoIcons.stopwatch,
                      size: 18,
                      // Gene - Dec, 23, 2026: show paused color and text on the interval floater
                      // color: colorScheme.primary,
                      color: isRunning ? activeAccent : pausedAccent,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Text(
                    //   _clock(controller.untilNextAlarm),
                    //   style: TextStyle(
                    //     color: colorScheme.primary,
                    //     fontWeight: FontWeight.w700,
                    //     fontSize: 14,
                    //     fontFeatures: const [FontFeature.tabularFigures()],
                    //   ),
                    // ),
                    Text(
                      isRunning ? _clock(controller.untilNextAlarm) : 'Paused',
                      style: TextStyle(
                        color: isRunning ? activeAccent : pausedAccent,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      key: const Key('interval-floater-close'),
                      icon: Icon(
                        Icons.close,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      padding: EdgeInsets.zero,
                      // Gene - Dec, 25, 2026: enlarge close target to 44x44 for iOS tap target rules
                      // constraints: const BoxConstraints(
                      //   minWidth: 32,
                      //   minHeight: 32,
                      // ),
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      tooltip: 'End interval timer',
                      onPressed: session.clear,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The minimized activity routine: a pill floating above the nav bar
/// whenever an unfinished routine lives in [ActivitySessionService].
/// Tapping it reopens the full run screen on the same controller; the close
/// button ends the routine.
class _ActivityFloater extends StatelessWidget {
  String _clock(int milliseconds) {
    final total = (milliseconds / 1000).ceil();
    final minutes = total ~/ 60;
    final seconds = total % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final session = ActivitySessionService();
    final colorScheme = Theme.of(context).colorScheme;
    // Gene - Dec, 25, 2026: keep activity floater accent readable on light and dark pills
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeAccent = AppTheme.readableAccent(
      colorScheme.primary,
      isDark: isDark,
    );

    return SignalBuilder(
      builder: (_) {
        final ActivityRunController? controller = session.active.value;
        if (controller == null || !session.hasSessionInProgress) {
          return const SizedBox.shrink();
        }

        final label =
            controller.isPreparing.value
                ? '${controller.sequence.name} · get ready'
                : '${controller.sequence.name} · ${controller.currentTimer.name}';

        return Padding(
          // Gene - Nov, 14, 2026: Tighten vertical spacing and inner padding when 3 floaters stack on compact screens.
          // padding: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.only(top: 6),
          child: Material(
            key: const Key('activity-floater'),
            color: colorScheme.surfaceContainerHigh,
            elevation: 6,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              side: BorderSide(color: colorScheme.outlineVariant),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(AppTheme.pillRadius),
              onTap:
                  () => unawaited(
                    AppPages.push<dynamic>(
                      Routes.timer,
                      extra: controller.sequence,
                    ),
                  ),
              child: Padding(
                // padding: const EdgeInsets.symmetric(
                //   horizontal: 14,
                //   vertical: 10,
                // ),
                // padding: const EdgeInsets.symmetric(
                //   horizontal: 14,
                //   vertical: 8,
                // ),
                // Gene - Dec, 25, 2026: trim vertical padding so 44x44 close button keeps floater compact
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Icon(CupertinoIcons.timer, size: 18, color: activeAccent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      _clock(controller.remainingMs.value),
                      style: TextStyle(
                        color:
                            controller.isRunning.value
                                ? activeAccent
                                : colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      key: const Key('activity-floater-close'),
                      icon: Icon(
                        Icons.close,
                        size: 16,
                        color: colorScheme.onSurfaceVariant,
                      ),
                      padding: EdgeInsets.zero,
                      // Gene - Dec, 25, 2026: enlarge close target to 44x44 for iOS tap target rules
                      // constraints: const BoxConstraints(
                      //   minWidth: 32,
                      //   minHeight: 32,
                      // ),
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      tooltip: 'End routine',
                      onPressed: session.clear,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
