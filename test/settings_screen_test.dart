import 'dart:io';

import 'package:activity_timer/controllers/app_controller.dart';
import 'package:activity_timer/models/settings.dart';
import 'package:activity_timer/screens/settings_screen.dart';
import 'package:activity_timer/services/locator.dart';
// Gene - Dec, 8, 2026: test fallback snackbar on url launch failure
import 'package:activity_timer/services/ui_messenger.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    // Silence the audioplayers platform channels so constructing players in
    // controllers does not raise MissingPluginException in tests.
    for (final channel in const [
      MethodChannel('xyz.luan/audioplayers'),
      MethodChannel('xyz.luan/audioplayers.global'),
    ]) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
    }

    tempDir = await Directory.systemTemp.createTemp('settings_test');
    Hive.init(tempDir.path);
    Hive.registerAdapter(AppSettingsDataAdapter());
  });

  tearDown(() async {
    UiMessenger().recorder = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.genexis.activitytimer/platform'),
          null,
        );
    await resetLocator();
  });

  tearDownAll(() async {
    await Hive.close();
    await tempDir.delete(recursive: true);
  });

  testWidgets('SettingsScreen renders theme mode selector and sections', (
    tester,
  ) async {
    setUpLocator();

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    // Three-way theme selector
    expect(find.text('Theme Mode'), findsOneWidget);
    expect(find.text('System'), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    // Coffee is the default style, and its washi palette is fixed, so the
    // accent color picker stays hidden until the iOS style is selected.
    expect(find.text('Accent Color'), findsNothing);
    final appController = locator<AppController>();
    appController.themeStyle.value = AppThemeStyle.ios;
    await tester.pumpAndSettle();
    expect(find.text('Accent Color'), findsOneWidget);
    appController.themeStyle.value = AppThemeStyle.coffee;
    await tester.pumpAndSettle();

    // Notification settings
    expect(find.text('Sound Alerts'), findsOneWidget);
    expect(find.text('Vibration'), findsOneWidget);
    expect(find.text('Default Alarm Sound'), findsOneWidget);

    // App Info
    expect(find.text('Version'), findsOneWidget);
    // Gene - Nov 3, 2026: Updated version expectation to 1.0.3 for release
    // expect(find.text('1.0.0'), findsOneWidget);
    // expect(find.text('1.0.3'), findsOneWidget);
    // Gene - Nov 6, 2026: Updated version expectation to 1.0.4 for release
    // Gene - Dec, 6, 2026: expect 1.0.5 in about section
    // expect(find.text('1.0.4'), findsOneWidget);
    // Gene - Dec, 21, 2026: expect 1.0.6 in about section
    // expect(find.text('1.0.5'), findsOneWidget);
    expect(find.text('1.0.6'), findsOneWidget);
    expect(find.text('Developer'), findsOneWidget);
    expect(find.text('genexis.dev'), findsOneWidget);

    // Gene - Nov 5, 2026: Default theme mode is light mode; verify initial light mode then test Dark, System, and Light transitions
    // Switching theme mode updates the controller
    // await tester.tap(find.text('Light'));
    // await tester.pumpAndSettle();
    // expect(appController.themeMode.value, ThemeMode.light);
    //
    // await tester.tap(find.text('System'));
    // await tester.pumpAndSettle();
    // expect(appController.themeMode.value, ThemeMode.system);
    expect(appController.themeMode.value, ThemeMode.light);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(appController.themeMode.value, ThemeMode.dark);

    await tester.tap(find.text('System'));
    await tester.pumpAndSettle();
    expect(appController.themeMode.value, ThemeMode.system);

    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(appController.themeMode.value, ThemeMode.light);
  });

  // Gene - Dec, 8, 2026: cover developer link tap, failure fallback, and small-screen layout
  testWidgets('tapping Developer row opens genexis.dev via platform channel', (
    tester,
  ) async {
    final openUrlCalls = <Map<Object?, Object?>>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('dev.genexis.activitytimer/platform'),
          (call) async {
            if (call.method == 'openUrl') {
              openUrlCalls.add(
                Map<Object?, Object?>.from(
                  call.arguments as Map<Object?, Object?>,
                ),
              );
              return true;
            }
            return null;
          },
        );
    UiMessenger().recorder = <String>[];
    setUpLocator();

    await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
    await tester.pumpAndSettle();

    final linkTile = find.byKey(const Key('settings-developer-link'));
    await tester.scrollUntilVisible(linkTile, 200);
    expect(linkTile, findsOneWidget);

    final semanticsFinder = find.ancestor(
      of: linkTile,
      matching: find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.link == true,
      ),
    );
    expect(semanticsFinder, findsOneWidget);

    await tester.tap(linkTile);
    await tester.pumpAndSettle();

    expect(openUrlCalls, hasLength(1));
    expect(openUrlCalls.single, <Object?, Object?>{
      'url': 'https://genexis.dev',
    });
    expect(UiMessenger().recorder, isEmpty);
  });

  testWidgets(
    'tapping Developer row shows fallback message when launch fails',
    (tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('dev.genexis.activitytimer/platform'),
            (call) async {
              if (call.method == 'openUrl') {
                return false;
              }
              return null;
            },
          );
      final messages = <String>[];
      UiMessenger().recorder = messages;
      setUpLocator();

      await tester.pumpWidget(const MaterialApp(home: SettingsScreen()));
      await tester.pumpAndSettle();

      final linkTile = find.byKey(const Key('settings-developer-link'));
      await tester.scrollUntilVisible(linkTile, 200);

      await tester.tap(linkTile);
      await tester.pumpAndSettle();

      expect(messages, contains('Could not open genexis.dev'));
    },
  );

  testWidgets(
    'Developer link renders without overflow at 320x568 @ 2.0x text scale',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      setUpLocator();

      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(2.0),
          ),
          child: MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final linkTile = find.byKey(const Key('settings-developer-link'));
      await tester.scrollUntilVisible(linkTile, 200);
      expect(linkTile, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
