import 'dart:io';

import 'package:activity_timer/controllers/app_controller.dart';
import 'package:activity_timer/hive_registrar.g.dart';
import 'package:activity_timer/models/activity_timer.dart';
import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/models/interval_phase.dart';
import 'package:activity_timer/models/live_surface_snapshot.dart';
import 'package:activity_timer/services/activity_session_service.dart';
import 'package:activity_timer/services/alarm_scheduler.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:activity_timer/services/database_service.dart';
import 'package:activity_timer/services/file_share_service.dart';
import 'package:activity_timer/services/launch_action_router.dart';
import 'package:activity_timer/services/live_surface_service.dart';
import 'package:activity_timer/services/locator.dart';
import 'package:activity_timer/services/portable_codec.dart';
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

    testWidgets(
      'handles import_payload deep links with confirmation, cloning, and cancel safety',
      (tester) async {
        await tester.runAsync(() async {
          await DatabaseService().init();
        });
        setUpLocator();
        final gateway = _FakeGateway();
        LiveSurfaceCoordinator().start(gateway: gateway);

        final sharedBrew = BrewRecipe(
          id: 'orig-brew-id',
          name: 'Shared V60',
          method: BrewMethod.v60,
          doseGrams: 18,
          ratio: 16,
          steps: [
            BrewStep(
              name: 'Bloom',
              seconds: 45,
              pourToFraction: 0.2,
              pourSeconds: 10,
            ),
            BrewStep(
              name: 'Main',
              seconds: 90,
              pourToFraction: 1.0,
              pourSeconds: 30,
            ),
          ],
        );
        final deepLink = PortableCodec.encodeDeepLink(
          PortableItem.brew(sharedBrew),
        );
        final token = Uri.parse(deepLink).queryParameters['d']!;

        // 1. User cancels confirmation -> nothing persisted
        final cancelRouter = LaunchActionRouter(
          gateway: gateway,
          confirmImport: (_) async => false,
        );
        await tester.runAsync(() async {
          await cancelRouter.handle({
            'action': 'import_payload',
            'data': token,
          });
        });
        expect(
          await tester.runAsync(() => DatabaseService().getAllBrewRecipes()),
          isEmpty,
        );

        // 2. User accepts confirmation -> saved with a fresh id and Brew tab selected
        final acceptRouter = LaunchActionRouter(
          gateway: gateway,
          confirmImport: (_) async => true,
        );
        await tester.runAsync(() async {
          await acceptRouter.handle({
            'action': 'import_payload',
            'data': token,
          });
        });
        final saved = await tester.runAsync(
          () => DatabaseService().getAllBrewRecipes(),
        );
        expect(saved, hasLength(1));
        expect(saved!.single.name, 'Shared V60');
        expect(saved.single.id, isNot('orig-brew-id'));
        expect(locator<AppController>().selectedTab.value, 1);

        // 3. Invalid payload does not throw
        await tester.runAsync(() async {
          await acceptRouter.handle({
            'action': 'import_payload',
            'data': 'not-valid-base64!!!',
          });
        });
      },
    );

    test('FileShareService delegates to injectable FileShareGateway', () async {
      final calls = <String>[];
      final fake = _FakeFileShareGateway(
        onShare: (name, content) {
          calls.add('$name:${content.length}');
          return true;
        },
        pickedJson: '{"ok":true}',
      );
      FileShareService().setGatewayForTest(fake);
      addTearDown(FileShareService().resetGateway);

      final shared = await FileShareService().shareFile(
        fileName: 'backup.json',
        content: '{"a":1}',
      );
      final picked = await FileShareService().pickJsonFile();
      expect(shared, isTrue);
      expect(calls, ['backup.json:7']);
      expect(picked, '{"ok":true}');
    });
  });
}

class _FakeFileShareGateway implements FileShareGateway {
  _FakeFileShareGateway({required this.onShare, this.pickedJson});

  final bool Function(String fileName, String content) onShare;
  final String? pickedJson;

  @override
  Future<bool> shareFile({
    required String fileName,
    required String content,
    String mimeType = 'application/json',
    String? subject,
  }) async => onShare(fileName, content);

  @override
  Future<String?> pickJsonFile() async => pickedJson;
}
