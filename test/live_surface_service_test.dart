import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/interval_timer.dart';
import 'package:activity_timer/models/live_surface_snapshot.dart';
import 'package:activity_timer/services/activity_session_service.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/brew_session_service.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/interval_session_service.dart';
import 'package:activity_timer/services/live_surface_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingGateway implements LiveSurfaceGateway {
  final List<LiveSurfaceSnapshot> upserts = [];
  int endCalls = 0;
  final List<QuickActionCatalog> quickActionSyncs = [];
  Map<String, dynamic>? pendingAction;
  void Function(Map<String, dynamic> action)? actionHandler;

  @override
  Future<void> upsertLiveTimer(LiveSurfaceSnapshot snapshot) async {
    upserts.add(snapshot);
  }

  @override
  Future<void> endLiveTimer() async {
    endCalls += 1;
  }

  @override
  Future<void> syncQuickActions(QuickActionCatalog catalog) async {
    quickActionSyncs.add(catalog);
  }

  @override
  Future<Map<String, dynamic>?> consumePendingLaunchAction() async {
    final action = pendingAction;
    pendingAction = null;
    return action;
  }

  @override
  void setActionHandler(void Function(Map<String, dynamic> action)? handler) {
    actionHandler = handler;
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

  setUpAll(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
          'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle',
          (message) async =>
              const StandardMessageCodec().encodeMessage(<Object?>[null]),
        );
  });

  tearDown(() {
    LiveSurfaceCoordinator().dispose();
    ActivitySessionService().clear();
    BrewSessionService().clear();
    IntervalSessionService().clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.genexis.activitytimer/live_surface'),
          null,
        );
  });

  group('LiveSurfaceSnapshot', () {
    test('serializes cleanly and preserves equality', () {
      const a = LiveSurfaceSnapshot(
        sessionType: 'activity',
        sessionId: 'seq-1',
        title: 'Tabata',
        subtitle: 'Round 2 of 4 · Sprint',
        endsAtEpochMs: 1700000030000,
        remainingSeconds: 30,
        totalSeconds: 45,
        isPaused: false,
        accentHex: 0xFFFF9500,
        supportsExtend: true,
      );
      final roundTrip = LiveSurfaceSnapshot.fromMap(a.toMap());
      expect(roundTrip, a);
      expect(roundTrip.hashCode, a.hashCode);
    });
  });

  group('PlatformLiveSurfaceGateway', () {
    test(
      'forwards calls over dev.genexis.activitytimer/live_surface',
      () async {
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('dev.genexis.activitytimer/live_surface'),
              (call) async {
                calls.add(call);
                if (call.method == 'consumePendingLaunchAction') {
                  return <String, Object>{
                    'action': 'quick_timer',
                    'minutes': 5,
                  };
                }
                return true;
              },
            );

        final gateway = PlatformLiveSurfaceGateway();
        await gateway.upsertLiveTimer(
          const LiveSurfaceSnapshot(
            sessionType: 'brew',
            sessionId: 'b1',
            title: 'V60',
            subtitle: 'Bloom · Pour to 60g',
            endsAtEpochMs: 1700000030000,
            remainingSeconds: 30,
            totalSeconds: 45,
            isPaused: false,
            accentHex: 0xFFB4402C,
            supportsExtend: false,
          ),
        );
        await gateway.syncQuickActions(
          const QuickActionCatalog(
            topRoutineId: 'r1',
            topRoutineName: 'Pomodoro',
            topBrewId: 'b1',
            topBrewName: 'V60',
          ),
        );
        final pending = await gateway.consumePendingLaunchAction();
        await gateway.endLiveTimer();

        expect(calls.map((c) => c.method).toList(), [
          'upsertLiveTimer',
          'syncQuickActions',
          'consumePendingLaunchAction',
          'endLiveTimer',
        ]);
        expect(pending, {'action': 'quick_timer', 'minutes': 5});
      },
    );
  });

  group('LiveSurfaceCoordinator', () {
    testWidgets(
      'publishes discrete transitions, enforces Activity > Brew > Interval priority, and deduplicates ticks',
      (tester) async {
        var now = DateTime(2026, 12, 26, 9, 0);
        final gateway = _RecordingGateway();
        final coordinator = LiveSurfaceCoordinator();
        coordinator.start(gateway: gateway, clock: () => now);

        // 1. Start a Brew session -> Brew snapshot published.
        final recipe = BrewRecipe(
          name: 'Morning V60',
          method: BrewMethod.v60,
          doseGrams: 20,
          ratio: 15,
          steps: [
            BrewStep(
              name: 'Bloom',
              seconds: 30,
              pourToFraction: 0.2,
              pourSeconds: 10,
            ),
            BrewStep(
              name: 'Main Pour',
              seconds: 40,
              pourToFraction: 1.0,
              pourSeconds: 20,
            ),
          ],
        );
        final brew = BrewSessionService().obtain(
          recipe,
          cuePlayer: _NoopCue(),
          scheduler: _NoopScheduler(),
          clock: () => now,
        );
        brew.start();
        await tester.pump();
        expect(gateway.upserts.last.sessionType, 'brew');
        expect(gateway.upserts.last.subtitle, 'Bloom · Pour to 60g');
        expect(gateway.upserts.last.supportsExtend, isFalse);

        // Ticking 2 seconds inside Bloom must NOT spam native bridge.
        final countBeforeTicks = gateway.upserts.length;
        now = now.add(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        expect(gateway.upserts.length, countBeforeTicks);

        // 2. Start an Activity routine -> Activity preempts Brew.
        final seq = TimerSequence(
          name: 'Tabata',
          preparationSeconds: 0,
          targetRounds: 4,
          timers: [
            ActivityTimer(
              name: 'Sprint',
              durationInSeconds: 20,
              phase: IntervalPhase.work,
            ),
          ],
        );
        final act = ActivitySessionService().obtain(
          seq,
          cuePlayer: _NoopCue(),
          scheduler: _NoopScheduler(),
          clock: () => now,
        );
        await tester.pump();
        expect(gateway.upserts.last.sessionType, 'activity');
        expect(gateway.upserts.last.subtitle, 'Round 1 of 4 · Sprint');
        expect(gateway.upserts.last.supportsExtend, isTrue);

        // Pause Activity -> pushes paused snapshot with null endsAtEpochMs.
        act.pause();
        await tester.pump();
        expect(gateway.upserts.last.isPaused, isTrue);
        expect(gateway.upserts.last.endsAtEpochMs, isNull);

        // Clear Activity -> automatically falls back to still-running Brew!
        ActivitySessionService().clear();
        await tester.pump();
        expect(gateway.upserts.last.sessionType, 'brew');

        // Clear Brew -> dismisses live surface once.
        final endsBefore = gateway.endCalls;
        BrewSessionService().clear();
        await tester.pump();
        expect(gateway.endCalls, endsBefore + 1);

        // 3. Interval session publishes when alone.
        final interval = IntervalTimer(
          name: 'Hydrate',
          startTime: now.add(const Duration(minutes: 5)),
          endTime: now.add(const Duration(minutes: 30)),
          intervalValue: 5,
          intervalType: IntervalType.minute,
        );
        IntervalSessionService().obtain(
          interval,
          cuePlayer: _NoopCue(),
          scheduler: _NoopScheduler(),
          clock: () => now,
        );
        await tester.pump();
        expect(gateway.upserts.last.sessionType, 'interval');
        expect(gateway.upserts.last.title, 'Hydrate');
        expect(gateway.upserts.last.supportsExtend, isTrue);

        IntervalSessionService().clear();
        await tester.pump();
      },
    );
  });
}
