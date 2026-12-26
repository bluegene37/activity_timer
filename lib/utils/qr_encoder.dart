// Gene - Dec, 26, 2026: pure-Dart ISO/IEC 18004 Byte-mode QR encoder (Versions 1..20, EC L/M)
import 'dart:convert';
import 'dart:typed_data';

enum QrErrorCorrection {
  low(1),
  medium(0);

  const QrErrorCorrection(this.formatBits);

  final int formatBits;
}

class QrMatrix {
  const QrMatrix({
    required this.version,
    required this.size,
    required Uint8List modules,
  }) : _modules = modules;

  final int version;
  final int size;
  final Uint8List _modules;

  bool isDark(int row, int col) => _modules[row * size + col] != 0;
}

class QrEncoder {
  QrEncoder._();

  static const int minVersion = 1;
  static const int maxSupportedVersion = 20;

  // ISO/IEC 18004 Table 9: ECC codewords per block for Versions 1..20 (index 0 unused)
  static const List<int> _eccPerBlockLow = [
    0,
    7,
    10,
    15,
    20,
    26,
    18,
    20,
    24,
    30,
    18,
    20,
    24,
    26,
    30,
    22,
    24,
    28,
    30,
    28,
    28,
  ];
  static const List<int> _eccPerBlockMedium = [
    0,
    10,
    16,
    26,
    18,
    24,
    16,
    18,
    22,
    22,
    26,
    30,
    22,
    22,
    24,
    24,
    28,
    28,
    26,
    26,
    26,
  ];

  // ISO/IEC 18004 Table 9: total error correction blocks for Versions 1..20
  static const List<int> _numBlocksLow = [
    0,
    1,
    1,
    1,
    1,
    1,
    2,
    2,
    2,
    2,
    4,
    4,
    4,
    4,
    4,
    6,
    6,
    6,
    6,
    7,
    8,
  ];
  static const List<int> _numBlocksMedium = [
    0,
    1,
    1,
    1,
    2,
    2,
    4,
    4,
    4,
    5,
    5,
    5,
    8,
    9,
    9,
    10,
    10,
    11,
    13,
    14,
    16,
  ];

  static int _numRawDataModules(int version) {
    var result = (16 * version + 128) * version + 64;
    if (version >= 2) {
      final numAlign = version ~/ 7 + 2;
      result -= (25 * numAlign - 10) * numAlign - 55;
      if (version >= 7) {
        result -= 36;
      }
    }
    return result;
  }

  static int _numDataCodewords(int version, QrErrorCorrection ec) {
    final eccPerBlock =
        ec == QrErrorCorrection.low
            ? _eccPerBlockLow[version]
            : _eccPerBlockMedium[version];
    final numBlocks =
        ec == QrErrorCorrection.low
            ? _numBlocksLow[version]
            : _numBlocksMedium[version];
    return (_numRawDataModules(version) ~/ 8) - eccPerBlock * numBlocks;
  }

  /// Maximum UTF-8 byte length that fits in Byte mode at [version] and [ec].
  static int dataCapacityBytes(int version, QrErrorCorrection ec) {
    final dataCodewords = _numDataCodewords(version, ec);
    final headerBits = version <= 9 ? 4 + 8 : 4 + 16;
    return (dataCodewords * 8 - headerBits) ~/ 8;
  }

  /// Encodes [text] as a UTF-8 Byte-mode QR code, returning `null` if [text]
  /// exceeds [maxVersion] capacity.
  static QrMatrix? tryEncode(
    String text, {
    int maxVersion = maxSupportedVersion,
    QrErrorCorrection? errorCorrection,
  }) {
    final clampedMax = maxVersion.clamp(minVersion, maxSupportedVersion);
    final bytes = utf8.encode(text);
    final ec =
        errorCorrection ??
        (bytes.length <= 120
            ? QrErrorCorrection.medium
            : QrErrorCorrection.low);

    int? selectedVersion;
    for (var v = minVersion; v <= clampedMax; v++) {
      if (bytes.length <= dataCapacityBytes(v, ec)) {
        selectedVersion = v;
        break;
      }
    }
    // Retry at Level L if auto-selected Level M overflowed maxVersion
    var activeEc = ec;
    if (selectedVersion == null &&
        errorCorrection == null &&
        ec == QrErrorCorrection.medium) {
      activeEc = QrErrorCorrection.low;
      for (var v = minVersion; v <= clampedMax; v++) {
        if (bytes.length <= dataCapacityBytes(v, activeEc)) {
          selectedVersion = v;
          break;
        }
      }
    }
    if (selectedVersion == null) {
      return null;
    }

    final dataCodewords = _buildDataCodewords(bytes, selectedVersion, activeEc);
    final allCodewords = _addEccAndInterleave(
      dataCodewords,
      selectedVersion,
      activeEc,
    );
    return _buildMatrix(selectedVersion, activeEc, allCodewords);
  }

  static List<int> _buildDataCodewords(
    List<int> bytes,
    int version,
    QrErrorCorrection ec,
  ) {
    final capacityBits = _numDataCodewords(version, ec) * 8;
    final bits = <int>[];

    void appendBits(int value, int length) {
      for (var i = length - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    // Byte mode indicator (0100) + character count indicator (8 or 16 bits)
    appendBits(0x4, 4);
    appendBits(bytes.length, version <= 9 ? 8 : 16);
    for (final byte in bytes) {
      appendBits(byte, 8);
    }

    // Terminator (up to 4 zero bits) and pad to byte boundary
    final terminatorLen = (capacityBits - bits.length).clamp(0, 4);
    appendBits(0, terminatorLen);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }

    final codewords = <int>[];
    for (var i = 0; i < bits.length; i += 8) {
      var byte = 0;
      for (var j = 0; j < 8; j++) {
        byte = (byte << 1) | bits[i + j];
      }
      codewords.add(byte);
    }

    final dataCapacity = _numDataCodewords(version, ec);
    var padToggle = true;
    while (codewords.length < dataCapacity) {
      codewords.add(padToggle ? 0xEC : 0x11);
      padToggle = !padToggle;
    }
    return codewords;
  }

  static List<int> _addEccAndInterleave(
    List<int> data,
    int version,
    QrErrorCorrection ec,
  ) {
    final numBlocks =
        ec == QrErrorCorrection.low
            ? _numBlocksLow[version]
            : _numBlocksMedium[version];
    final blockEccLen =
        ec == QrErrorCorrection.low
            ? _eccPerBlockLow[version]
            : _eccPerBlockMedium[version];
    final rawCodewords = _numRawDataModules(version) ~/ 8;
    final numShortBlocks = numBlocks - (rawCodewords % numBlocks);
    final shortBlockLen = rawCodewords ~/ numBlocks;

    final divisor = _rsComputeDivisor(blockEccLen);
    final blocks = <List<int>>[];
    var offset = 0;
    for (var i = 0; i < numBlocks; i++) {
      final dataLen =
          shortBlockLen - blockEccLen + (i < numShortBlocks ? 0 : 1);
      final chunk = data.sublist(offset, offset + dataLen);
      offset += dataLen;
      final ecc = _rsComputeRemainder(chunk, divisor);
      blocks.add([...chunk, if (i < numShortBlocks) -1, ...ecc]);
    }

    final result = <int>[];
    final maxBlockLen = blocks.first.length;
    for (var i = 0; i < maxBlockLen; i++) {
      for (final block in blocks) {
        final value = block[i];
        if (value != -1) {
          result.add(value);
        }
      }
    }
    return result;
  }

  static List<int> _rsComputeDivisor(int degree) {
    final result = List<int>.filled(degree, 0);
    result[degree - 1] = 1;
    var root = 1;
    for (var i = 0; i < degree; i++) {
      for (var j = 0; j < degree; j++) {
        result[j] = _gfMultiply(result[j], root);
        if (j + 1 < degree) {
          result[j] ^= result[j + 1];
        }
      }
      root = _gfMultiply(root, 0x02);
    }
    return result;
  }

  static List<int> _rsComputeRemainder(List<int> data, List<int> divisor) {
    final rem = List<int>.filled(divisor.length, 0);
    for (final byte in data) {
      final factor = byte ^ rem[0];
      for (var i = 0; i < rem.length - 1; i++) {
        rem[i] = rem[i + 1];
      }
      rem[rem.length - 1] = 0;
      for (var i = 0; i < divisor.length; i++) {
        rem[i] ^= _gfMultiply(divisor[i], factor);
      }
    }
    return rem;
  }

  static int _gfMultiply(int x, int y) {
    var z = 0;
    for (var i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >> 7) * 0x11D);
      z ^= ((y >> i) & 1) * x;
    }
    return z;
  }

  static QrMatrix _buildMatrix(
    int version,
    QrErrorCorrection ec,
    List<int> codewords,
  ) {
    final size = version * 4 + 17;
    final modules = Uint8List(size * size);
    final isFunction = Uint8List(size * size);

    void setFunction(int row, int col, bool dark) {
      modules[row * size + col] = dark ? 1 : 0;
      isFunction[row * size + col] = 1;
    }

    // Timing patterns
    for (var i = 0; i < size; i++) {
      setFunction(6, i, i.isEven);
      setFunction(i, 6, i.isEven);
    }

    // Three finder patterns + white separators
    void drawFinder(int centerRow, int centerCol) {
      for (var dr = -4; dr <= 4; dr++) {
        for (var dc = -4; dc <= 4; dc++) {
          final r = centerRow + dr;
          final c = centerCol + dc;
          if (r < 0 || r >= size || c < 0 || c >= size) continue;
          final dist = dr.abs() > dc.abs() ? dr.abs() : dc.abs();
          setFunction(r, c, dist != 2 && dist != 4);
        }
      }
    }

    drawFinder(3, 3);
    drawFinder(3, size - 4);
    drawFinder(size - 4, 3);

    // Alignment patterns
    final alignCoords = _alignmentCenters(version);
    for (var i = 0; i < alignCoords.length; i++) {
      for (var j = 0; j < alignCoords.length; j++) {
        final overlapsFinder =
            (i == 0 && j == 0) ||
            (i == 0 && j == alignCoords.length - 1) ||
            (i == alignCoords.length - 1 && j == 0);
        if (overlapsFinder) continue;
        final cr = alignCoords[i];
        final cc = alignCoords[j];
        for (var dr = -2; dr <= 2; dr++) {
          for (var dc = -2; dc <= 2; dc++) {
            final dist = dr.abs() > dc.abs() ? dr.abs() : dc.abs();
            setFunction(cr + dr, cc + dc, dist != 1);
          }
        }
      }
    }

    // Reserve format areas + mandatory dark module
    _writeFormatBits(modules, isFunction, size, ec, 0);

    // Version info for versions >= 7
    if (version >= 7) {
      var rem = version;
      for (var i = 0; i < 12; i++) {
        rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
      }
      final bits = (version << 12) | rem;
      for (var i = 0; i < 18; i++) {
        final dark = ((bits >> i) & 1) != 0;
        final a = size - 11 + (i % 3);
        final b = i ~/ 3;
        setFunction(b, a, dark);
        setFunction(a, b, dark);
      }
    }

    // Place data codewords in standard zigzag order
    var bitIndex = 0;
    final totalBits = codewords.length * 8;
    var upward = true;
    var right = size - 1;
    while (right >= 1) {
      if (right == 6) {
        right = 5;
      }
      for (var step = 0; step < size; step++) {
        final row = upward ? (size - 1 - step) : step;
        for (var colOffset = 0; colOffset < 2; colOffset++) {
          final col = right - colOffset;
          final idx = row * size + col;
          if (isFunction[idx] != 0) continue;
          var dark = false;
          if (bitIndex < totalBits) {
            dark =
                ((codewords[bitIndex >> 3] >> (7 - (bitIndex & 7))) & 1) != 0;
            bitIndex++;
          }
          modules[idx] = dark ? 1 : 0;
        }
      }
      upward = !upward;
      right -= 2;
    }

    // Evaluate all 8 masks and keep lowest penalty
    var bestMask = 0;
    var bestPenalty = 1 << 30;
    Uint8List? bestModules;
    for (var mask = 0; mask < 8; mask++) {
      final candidate = Uint8List.fromList(modules);
      _applyMask(candidate, isFunction, size, mask);
      _writeFormatBits(candidate, isFunction, size, ec, mask);
      final penalty = _penaltyScore(candidate, size);
      if (penalty < bestPenalty) {
        bestPenalty = penalty;
        bestMask = mask;
        bestModules = candidate;
      }
    }
    final _ = bestMask;
    return QrMatrix(version: version, size: size, modules: bestModules!);
  }

  static void _writeFormatBits(
    Uint8List modules,
    Uint8List isFunction,
    int size,
    QrErrorCorrection ec,
    int mask,
  ) {
    final data = (ec.formatBits << 3) | mask;
    var rem = data;
    for (var i = 0; i < 10; i++) {
      rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    final bits = ((data << 10) | rem) ^ 0x5412;

    void put(int row, int col, bool dark) {
      final idx = row * size + col;
      modules[idx] = dark ? 1 : 0;
      isFunction[idx] = 1;
    }

    // Copy 1 around top-left finder
    for (var i = 0; i <= 5; i++) {
      put(i, 8, ((bits >> i) & 1) != 0);
    }
    put(7, 8, ((bits >> 6) & 1) != 0);
    put(8, 8, ((bits >> 7) & 1) != 0);
    put(8, 7, ((bits >> 8) & 1) != 0);
    for (var i = 9; i < 15; i++) {
      put(8, 14 - i, ((bits >> i) & 1) != 0);
    }

    // Copy 2 along top-right and bottom-left + fixed dark module
    for (var i = 0; i < 8; i++) {
      put(8, size - 1 - i, ((bits >> i) & 1) != 0);
    }
    for (var i = 8; i < 15; i++) {
      put(size - 15 + i, 8, ((bits >> i) & 1) != 0);
    }
    put(size - 8, 8, true);
  }

  static void _applyMask(
    Uint8List modules,
    Uint8List isFunction,
    int size,
    int mask,
  ) {
    for (var row = 0; row < size; row++) {
      for (var col = 0; col < size; col++) {
        final idx = row * size + col;
        if (isFunction[idx] != 0) continue;
        final invert = switch (mask) {
          0 => (row + col) % 2 == 0,
          1 => row % 2 == 0,
          2 => col % 3 == 0,
          3 => (row + col) % 3 == 0,
          4 => ((row ~/ 2) + (col ~/ 3)) % 2 == 0,
          5 => (row * col) % 2 + (row * col) % 3 == 0,
          6 => ((row * col) % 2 + (row * col) % 3) % 2 == 0,
          7 => ((row + col) % 2 + (row * col) % 3) % 2 == 0,
          _ => false,
        };
        if (invert) {
          modules[idx] ^= 1;
        }
      }
    }
  }

  static int _penaltyScore(Uint8List modules, int size) {
    var score = 0;

    // N1: adjacent same-colored modules in rows and columns
    for (var row = 0; row < size; row++) {
      var runColor = modules[row * size];
      var runLen = 1;
      for (var col = 1; col < size; col++) {
        final c = modules[row * size + col];
        if (c == runColor) {
          runLen++;
          if (runLen == 5) {
            score += 3;
          } else if (runLen > 5) {
            score += 1;
          }
        } else {
          runColor = c;
          runLen = 1;
        }
      }
    }
    for (var col = 0; col < size; col++) {
      var runColor = modules[col];
      var runLen = 1;
      for (var row = 1; row < size; row++) {
        final c = modules[row * size + col];
        if (c == runColor) {
          runLen++;
          if (runLen == 5) {
            score += 3;
          } else if (runLen > 5) {
            score += 1;
          }
        } else {
          runColor = c;
          runLen = 1;
        }
      }
    }

    // N2: 2x2 blocks of same color
    for (var row = 0; row < size - 1; row++) {
      for (var col = 0; col < size - 1; col++) {
        final c = modules[row * size + col];
        if (c == modules[row * size + col + 1] &&
            c == modules[(row + 1) * size + col] &&
            c == modules[(row + 1) * size + col + 1]) {
          score += 3;
        }
      }
    }

    // N3: finder-like 1:1:3:1:1 patterns with 4-module white margin
    bool matchesPattern(List<int> line, int start) {
      final a =
          line[start] == 1 &&
          line[start + 1] == 0 &&
          line[start + 2] == 1 &&
          line[start + 3] == 1 &&
          line[start + 4] == 1 &&
          line[start + 5] == 0 &&
          line[start + 6] == 1 &&
          line[start + 7] == 0 &&
          line[start + 8] == 0 &&
          line[start + 9] == 0 &&
          line[start + 10] == 0;
      if (a) return true;
      return line[start] == 0 &&
          line[start + 1] == 0 &&
          line[start + 2] == 0 &&
          line[start + 3] == 0 &&
          line[start + 4] == 1 &&
          line[start + 5] == 0 &&
          line[start + 6] == 1 &&
          line[start + 7] == 1 &&
          line[start + 8] == 1 &&
          line[start + 9] == 0 &&
          line[start + 10] == 1;
    }

    final line = List<int>.filled(size, 0);
    for (var row = 0; row < size; row++) {
      for (var col = 0; col < size; col++) {
        line[col] = modules[row * size + col];
      }
      for (var i = 0; i <= size - 11; i++) {
        if (matchesPattern(line, i)) score += 40;
      }
    }
    for (var col = 0; col < size; col++) {
      for (var row = 0; row < size; row++) {
        line[row] = modules[row * size + col];
      }
      for (var i = 0; i <= size - 11; i++) {
        if (matchesPattern(line, i)) score += 40;
      }
    }

    // N4: balance of dark and light modules
    var dark = 0;
    for (final m in modules) {
      dark += m;
    }
    final total = size * size;
    final k = ((dark * 20 - total * 10).abs() + total - 1) ~/ total - 1;
    if (k > 0) {
      score += k * 10;
    }
    return score;
  }

  static List<int> _alignmentCenters(int version) {
    if (version == 1) return const [];
    final numAlign = version ~/ 7 + 2;
    final step =
        version == 32
            ? 26
            : ((version * 4 + numAlign * 2 + 1) ~/ (numAlign * 2 - 2)) * 2;
    final result = <int>[6];
    for (var pos = version * 4 + 10; result.length < numAlign; pos -= step) {
      result.insert(1, pos);
    }
    return result;
  }
}
