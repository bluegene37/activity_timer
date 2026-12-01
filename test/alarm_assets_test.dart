import 'dart:io';
import 'dart:typed_data';

import 'package:activity_timer/models/alarm_sound.dart';
import 'package:activity_timer/services/cue_player.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

/// Every audible cue the app can play, by asset file name.
Iterable<String> allCueFiles() sync* {
  for (final sound in AlarmSound.values) {
    yield sound.fileName;
  }
  yield AudioCuePlayer.completionSound;
}

/// Reads the leading bytes without pulling the whole file into memory.
Uint8List head(File file, int count) {
  final raf = file.openSync();
  try {
    return raf.readSync(count);
  } finally {
    raf.closeSync();
  }
}

bool isWav(Uint8List b) =>
    b.length >= 12 &&
    String.fromCharCodes(b.sublist(0, 4)) == 'RIFF' &&
    String.fromCharCodes(b.sublist(8, 12)) == 'WAVE';

bool isMp3(Uint8List b) =>
    b.length >= 3 &&
    // Either an ID3 tag or a raw MPEG frame sync.
    (String.fromCharCodes(b.sublist(0, 3)) == 'ID3' ||
        (b[0] == 0xFF && (b[1] & 0xE0) == 0xE0));

void main() {
  // This suite exists because a cue file once shipped as a 154-byte text
  // placeholder named `.mp3`: the code path ran, the exception was
  // swallowed, and the alarm was simply silent. Names and extensions prove
  // nothing — these tests read the bytes.
  group('alarm assets', () {
    for (final fileName in allCueFiles()) {
      test('$fileName exists and is real audio', () {
        final file = File('assets/sounds/$fileName');
        expect(file.existsSync(), isTrue, reason: '$fileName is missing');

        final bytes = file.lengthSync();
        expect(
          bytes,
          greaterThan(4000),
          reason: '$fileName is $bytes bytes — too small to be audio',
        );

        final magic = head(file, 12);
        expect(
          fileName.endsWith('.wav') ? isWav(magic) : isMp3(magic),
          isTrue,
          reason: '$fileName does not start with a valid audio header',
        );
      });
    }

    test('every sound file under assets/sounds is reachable from the app', () {
      final onDisk =
          Directory('assets/sounds')
              .listSync()
              .whereType<File>()
              .map((f) => f.uri.pathSegments.last)
              .where((name) => !name.startsWith('.'))
              .toSet();

      expect(
        onDisk.difference(allCueFiles().toSet()),
        isEmpty,
        reason: 'orphan sound files ship in the bundle but can never play',
      );
      expect(
        allCueFiles().toSet().difference(onDisk),
        isEmpty,
        reason: 'the app references sounds that are not on disk',
      );
    });

    test('assets/sounds is declared in pubspec so the files ship', () {
      final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as Map;
      final assets =
          ((pubspec['flutter'] as Map)['assets'] as List).cast<String>();
      expect(assets, contains('assets/sounds/'));
    });

    test('each sound has a distinct name and a description', () {
      final names = AlarmSound.values.map((s) => s.displayName).toSet();
      expect(names, hasLength(AlarmSound.values.length));

      for (final sound in AlarmSound.values) {
        expect(
          sound.description,
          isNotEmpty,
          reason: '${sound.displayName} needs a hint in the picker',
        );
      }
    });

    // Gene - Nov, 22, 2026: Ensure every bundled & Android raw cue uses an iOS UNNotificationSound-supported Linear PCM .wav format (never .mp3).
    test('every alarm cue uses iOS-compatible .wav format on both platforms', () {
      for (final fileName in allCueFiles()) {
        expect(
          fileName.toLowerCase(),
          endsWith('.wav'),
          reason:
              '$fileName must use .wav (or .caf/.aiff) so iOS UNNotificationSound plays it natively',
        );
        final flutterAsset = File('assets/sounds/$fileName');
        final androidRaw = File('android/app/src/main/res/raw/$fileName');
        expect(isWav(head(flutterAsset, 12)), isTrue);
        expect(
          androidRaw.existsSync(),
          isTrue,
          reason: 'Android res/raw/$fileName must exist alongside asset',
        );
        expect(isWav(head(androidRaw, 12)), isTrue);
      }
    });

    // Gene - Dec, 2, 2026: Verify every .wav cue meets Apple UNNotificationSound requirements (Linear PCM, < 30s) and is copied into iOS Runner.app by Xcode build phase.
    test(
      'every alarm cue is iOS UNNotificationSound-ready (< 30s PCM) and bundled into Runner.app',
      () {
        for (final fileName in allCueFiles()) {
          final bytes = File('assets/sounds/$fileName').readAsBytesSync();
          final data = ByteData.sublistView(bytes);
          expect(bytes.length, greaterThanOrEqualTo(44));

          // Walk RIFF chunks to locate fmt and data subchunks accurately.
          int offset = 12;
          int? audioFormat;
          int? byteRate;
          int? dataSize;
          while (offset + 8 <= bytes.length) {
            final chunkId = String.fromCharCodes(
              bytes.sublist(offset, offset + 4),
            );
            final chunkSize = data.getUint32(offset + 4, Endian.little);
            final payloadStart = offset + 8;
            if (chunkId == 'fmt ' && payloadStart + 16 <= bytes.length) {
              audioFormat = data.getUint16(payloadStart, Endian.little);
              byteRate = data.getUint32(payloadStart + 8, Endian.little);
            } else if (chunkId == 'data') {
              dataSize = chunkSize;
            }
            offset = payloadStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
          }

          expect(
            audioFormat,
            1,
            reason:
                '$fileName must be uncompressed Linear PCM (format 1) for iOS UNNotificationSound',
          );
          expect(byteRate, isNotNull);
          expect(byteRate!, greaterThan(0));
          expect(dataSize, isNotNull);

          final durationSec = dataSize! / byteRate;
          expect(
            durationSec,
            lessThan(30.0),
            reason:
                '$fileName is ${durationSec.toStringAsFixed(2)}s; iOS rejects notification sounds >= 30s',
          );
        }

        final pbxproj =
            File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
        expect(
          pbxproj,
          contains('Copy iOS Notification Sounds'),
          reason:
              'Runner target must copy assets/sounds/*.wav into Runner.app for UNNotificationSound',
        );
        expect(
          pbxproj,
          contains('assets/sounds'),
          reason:
              'iOS notification sound build phase must reference assets/sounds',
        );
        expect(
          pbxproj,
          contains('UNLOCALIZED_RESOURCES_FOLDER_PATH'),
          reason:
              'iOS notification sounds must be copied to the Runner.app main bundle root',
        );
      },
    );
  });
}
