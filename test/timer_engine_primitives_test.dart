// Gene - Dec, 26, 2026: unit tests for shared SessionTicker, VisualPulseTrigger, and SafeHistoryLogger primitives
import 'package:activity_timer/models/session_history.dart';
import 'package:activity_timer/services/timer_engine_primitives.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SessionTicker', () {
    testWidgets(
      'starts, ticks periodically, restarts safely, and stops idempotently',
      (tester) async {
        final ticker = SessionTicker();
        var count = 0;

        expect(ticker.isActive, isFalse);
        ticker.start(const Duration(milliseconds: 100), () => count++);
        expect(ticker.isActive, isTrue);

        await tester.pump(const Duration(milliseconds: 350));
        expect(count, 3);

        // Restarting replaces previous timer without double-ticking
        ticker.start(const Duration(milliseconds: 100), () => count += 10);
        await tester.pump(const Duration(milliseconds: 250));
        expect(count, 23);

        ticker.stop();
        ticker.stop(); // idempotent
        expect(ticker.isActive, isFalse);

        await tester.pump(const Duration(milliseconds: 300));
        expect(count, 23);
      },
    );
  });

  group('VisualPulseTrigger', () {
    test('increments signal only when visual pulse is enabled', () {
      var enabled = false;
      final pulse = VisualPulseTrigger(isEnabled: () => enabled);
      expect(pulse.tick.value, 0);

      pulse.fire();
      expect(pulse.tick.value, 0);

      enabled = true;
      pulse.fire();
      pulse.fire();
      expect(pulse.tick.value, 2);
    });
  });

  group('SafeHistoryLogger', () {
    test(
      'forwards entries and swallows synchronous and asynchronous failures',
      () async {
        final recorded = <SessionHistory>[];
        final okLogger = SafeHistoryLogger(
          (entry) async => recorded.add(entry),
        );
        final entry = SessionHistory(
          title: 'Test',
          totalDurationInSeconds: 60,
          sessionType: 'activity',
        );

        okLogger.record(entry);
        await Future<void>.delayed(Duration.zero);
        expect(recorded, hasLength(1));

        final syncThrow = SafeHistoryLogger(
          (_) => throw StateError('sync boom'),
        );
        expect(() => syncThrow.record(entry), returnsNormally);

        final asyncThrow = SafeHistoryLogger(
          (_) => Future<void>.error(StateError('async boom')),
        );
        expect(() => asyncThrow.record(entry), returnsNormally);
        await Future<void>.delayed(Duration.zero);
      },
    );
  });
}
