import 'dart:io';

import 'package:activity_timer/controllers/app_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/live_surface_snapshot.dart';
import 'package:activity_timer/services/activity_session_service.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/launch_action_router.dart';
import 'package:activity_timer/services/live_surface_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

class _FakeGateway implements LiveSurfaceGateway {
  final List<LiveSurfaceSnapshot> upserts = [];
  int endCalls = 0;
  Map<String, dynamic>? pendingAction;
  void Function(Map<String, dynamic> action)? handler;

  @override
  Future<void> upsertLiveTimer(LiveSurfaceSnapshot snapshot) async =>
      upserts.add(snapshot);

  @override
  Future<void> endLiveTimer() async => endCalls++;

  @override
  Future<void> syncQuickActions(QuickActionCatalog catalog) async {}

  @override
  Future<Map<String, dynamic>?> consumePendingLaunchAction() async {
    final next = pendingAction;
    pendingAction = null;
    return next;
  }

  @override
  void setActionHandler(void Function(Map<String, dynamic> action)? handler) {
    this.handler = handler;
  }
}

class _NoopCue implements CuePlayer {
  @override
  Future<void> playAlarm(AlarmSound sound) async {}

  @override
  Future<void> playCompletion() async {}

  @override
  Future<void> playStart() async {}

  @override
  Future<void> dispose() async {}
}

class _NoopScheduler implements AlarmScheduler {
  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<void> schedule(List<ScheduledAlarm> alarms) async {}

  @override
  Future<void> cancelAll() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    for (final channel in const [
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('xyz.luan/audioplayers.global'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
    }
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
    tempDir = await Directory.systemTemp.createTemp('launch_router_test');
    Hive.init(tempDir.path);
    Hive.registerAdapters();
  });

  tearDown(() async {
    LiveSurfaceCoordinator().dispose();
    ActivitySessionService().clear();
    await resetLocator();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  group('LaunchActionRouter', () {
    testWidgets(
      'handles quick_timer, toggle_pause, extend_1m, stop_session, open_tab, and cold-start drain',
      (tester) async {
        await tester.runAsync(() async {
          await DatabaseService().init();
        });
        setUpLocator();
        final gateway = _FakeGateway();
        LiveSurfaceCoordinator().start(gateway: gateway);
        final router = LaunchActionRouter(
          gateway: gateway,
          cuePlayerFactory: () => _NoopCue(),
          schedulerFactory: () => _NoopScheduler(),
        );

        // 1. open_tab switches AppController.selectedTab.
        await router.handle({'action': 'open_tab', 'tab': 'brew'});
        expect(locator<AppController>().selectedTab.value, 1);
        await router.handle({'action': 'open_tab', 'tab': 'intervals'});
        expect(locator<AppController>().selectedTab.value, 2);
        await router.handle({'action': 'open_tab', 'tab': 'activities'});
        expect(locator<AppController>().selectedTab.value, 0);

        // 2. quick_timer starts a 5m countdown session.
        await router.handle({'action': 'quick_timer', 'minutes': 5});
        await tester.pump();
        final active = ActivitySessionService().active.value;
        expect(active, isNotNull);
        expect(active!.timers.single.durationInSeconds, 300);
        expect(active.isRunning.value, isTrue);

        // 3. toggle_pause pauses and resumes it.
        await router.handle({
          'action': 'toggle_pause',
          'sessionType': 'activity',
        });
        await tester.pump();
        expect(active.isRunning.value, isFalse);

        await router.handle({
          'action': 'toggle_pause',
          'sessionType': 'activity',
        });
        await tester.pump();
        expect(active.isRunning.value, isTrue);

        // 4. extend_1m adds 60 seconds and updates live surface.
        final remainingBefore = active.remainingMsNow;
        await router.handle({'action': 'extend_1m', 'sessionType': 'activity'});
        await tester.pump();
        expect(active.remainingMsNow, greaterThan(remainingBefore + 50000));

        // 5. stop_session clears the active session.
        await router.handle({
          'action': 'stop_session',
          'sessionType': 'activity',
        });
        await tester.pump();
        expect(ActivitySessionService().active.value, isNull);

        // 6. Cold-start drainPendingAction executes queued native action.
        gateway.pendingAction = {'action': 'quick_timer', 'minutes': 15};
        await router.drainPendingAction();
        await tester.pump();
        expect(
          ActivitySessionService()
              .active
              .value
              ?.timers
              .single
              .durationInSeconds,
          900,
        );

        // 7. Existing active session stays safe if open_routine targets missing id.
        ActivitySessionService().clear();
        await tester.pump();
        await router.handle({'action': 'open_routine', 'id': 'missing'});

        final seq = TimerSequence(
          name: 'Saved Routine',
          timers: [
            ActivityTimer(
              name: 'Work',
              durationInSeconds: 30,
              phase: IntervalPhase.work,
            ),
          ],
        );
        await tester.runAsync(() async {
          await DatabaseService().createActivitySequence(seq);
        });
        await expectLater(
          router.handle({'action': 'open_routine', 'id': seq.id}),
          completes,
        );
      },
    );
  });
}
