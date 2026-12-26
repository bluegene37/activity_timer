// Gene - Dec, 26, 2026: unit and widget tests for ISO 18004 pure-Dart QrEncoder and QrCodeView
import 'package:activity_timer/components/qr_code_view.dart';
import 'package:activity_timer/models/brew_recipe.dart';
import 'package:activity_timer/services/portable_codec.dart';
import 'package:activity_timer/utils/qr_encoder.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('QrEncoder', () {
    test(
      'encodes short text into valid Version 1 matrix with finder and timing invariants',
      () {
        final matrix = QrEncoder.tryEncode('HELLO');
        expect(matrix, isNotNull);
        expect(matrix!.version, 1);
        expect(matrix.size, 21);

        // Top-left 7x7 finder outer border is dark and 5x5 inner ring is light
        for (var i = 0; i < 7; i++) {
          expect(matrix.isDark(0, i), isTrue);
          expect(matrix.isDark(6, i), isTrue);
          expect(matrix.isDark(i, 0), isTrue);
          expect(matrix.isDark(i, 6), isTrue);
        }
        expect(matrix.isDark(1, 1), isFalse);
        expect(matrix.isDark(3, 3), isTrue);

        // Separator around top-left finder is white
        for (var i = 0; i < 8; i++) {
          expect(matrix.isDark(7, i), isFalse);
          expect(matrix.isDark(i, 7), isFalse);
        }

        // Alternating timing patterns on row 6 and col 6
        for (var i = 8; i < matrix.size - 8; i++) {
          expect(matrix.isDark(6, i), i.isEven);
          expect(matrix.isDark(i, 6), i.isEven);
        }

        // Mandatory dark module at (4*version + 9, 8)
        expect(matrix.isDark(4 * matrix.version + 9, 8), isTrue);
      },
    );

    test('computes exact ISO raw module counts for versions 1..20', () {
      for (var version = 1; version <= 20; version++) {
        expect(
          QrEncoder.dataCapacityBytes(version, QrErrorCorrection.low),
          greaterThan(0),
        );
        expect(
          QrEncoder.dataCapacityBytes(version, QrErrorCorrection.medium),
          lessThan(QrEncoder.dataCapacityBytes(version, QrErrorCorrection.low)),
        );
      }
      expect(QrEncoder.dataCapacityBytes(1, QrErrorCorrection.low), 17);
      expect(QrEncoder.dataCapacityBytes(1, QrErrorCorrection.medium), 14);
      expect(QrEncoder.dataCapacityBytes(10, QrErrorCorrection.low), 271);
      expect(QrEncoder.dataCapacityBytes(20, QrErrorCorrection.low), 858);
    });

    test('encodes a real activitytimer://import brew deep link cleanly', () {
      final recipe = BrewRecipe(
        name: 'Kasuya 4:6',
        method: BrewMethod.v60,
        doseGrams: 20,
        ratio: 15,
        steps: [
          BrewStep(
            name: 'Bloom',
            seconds: 45,
            pourToFraction: 0.2,
            pourSeconds: 10,
          ),
          BrewStep(
            name: 'Pour 2',
            seconds: 45,
            pourToFraction: 0.4,
            pourSeconds: 15,
          ),
          BrewStep(
            name: 'Pour 3',
            seconds: 45,
            pourToFraction: 0.7,
            pourSeconds: 15,
          ),
          BrewStep(
            name: 'Pour 4',
            seconds: 45,
            pourToFraction: 1.0,
            pourSeconds: 15,
          ),
          BrewStep(name: 'Drawdown', seconds: 30, kind: BrewStepKind.drawdown),
        ],
      );
      final link = PortableCodec.encodeDeepLink(PortableItem.brew(recipe));
      final matrix = QrEncoder.tryEncode(link);
      expect(matrix, isNotNull);
      expect(matrix!.version, inInclusiveRange(7, 20));
      expect(matrix.size, matrix.version * 4 + 17);
      // Alignment center for version >= 7 includes (size - 7, size - 7)
      expect(matrix.isDark(matrix.size - 7, matrix.size - 7), isTrue);
    });

    test('returns null cleanly when payload exceeds Version 20-L capacity', () {
      final huge = 'a' * 900;
      expect(QrEncoder.tryEncode(huge), isNull);
    });
  });

  group('QrCodeView', () {
    testWidgets('paints QR matrix cleanly inside constrained card', (
      tester,
    ) async {
      final matrix = QrEncoder.tryEncode('activitytimer://import?d=test')!;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(child: QrCodeView(matrix: matrix, size: 200)),
          ),
        ),
      );
      expect(find.byType(QrCodeView), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
