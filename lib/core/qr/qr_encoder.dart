import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';

/// Pure-Dart ISO/IEC 18004 Byte-mode QR Code encoder (Versions 1-8, EC Level L).
/// Generates real-life scannable QR matrices with Reed-Solomon EC & penalty mask selection.
class QrMatrixEncoder {
  QrMatrixEncoder._();

  // (version, size, totalDataCodewords, ecPerBlock, numBlocks, alignmentCenters)
  static const List<
      ({
        int version,
        int size,
        int dataCap,
        int ecPerBlock,
        int blocks,
        List<int> align,
      })> _specs = [
    (version: 1, size: 21, dataCap: 19, ecPerBlock: 7, blocks: 1, align: []),
    (version: 2, size: 25, dataCap: 34, ecPerBlock: 10, blocks: 1, align: [6, 18]),
    (version: 3, size: 29, dataCap: 55, ecPerBlock: 15, blocks: 1, align: [6, 22]),
    (version: 4, size: 33, dataCap: 80, ecPerBlock: 20, blocks: 1, align: [6, 26]),
    (version: 5, size: 37, dataCap: 108, ecPerBlock: 26, blocks: 1, align: [6, 30]),
    (version: 6, size: 41, dataCap: 136, ecPerBlock: 18, blocks: 2, align: [6, 34]),
    (version: 7, size: 45, dataCap: 156, ecPerBlock: 20, blocks: 2, align: [6, 22, 38]),
    (version: 8, size: 49, dataCap: 194, ecPerBlock: 24, blocks: 2, align: [6, 24, 42]),
  ];

  static final List<int> _gfExp = _buildGfExp();
  static final List<int> _gfLog = _buildGfLog(_gfExp);

  static List<int> _buildGfExp() {
    final exp = List<int>.filled(512, 0);
    var v = 1;
    for (var i = 0; i < 255; i++) {
      exp[i] = v;
      exp[i + 255] = v;
      v <<= 1;
      if ((v & 0x100) != 0) v ^= 0x11D;
    }
    return exp;
  }

  static List<int> _buildGfLog(List<int> exp) {
    final log = List<int>.filled(256, 0);
    for (var i = 0; i < 255; i++) {
      log[exp[i]] = i;
    }
    return log;
  }

  static int _gfMul(int a, int b) {
    if (a == 0 || b == 0) return 0;
    return _gfExp[_gfLog[a] + _gfLog[b]];
  }

  static List<int> _rsCompute(Uint8List data, int ecLen) {
    var gen = <int>[1];
    for (var i = 0; i < ecLen; i++) {
      final factor = [1, _gfExp[i]];
      final next = List<int>.filled(gen.length + 1, 0);
      for (var j = 0; j < gen.length; j++) {
        next[j] ^= _gfMul(gen[j], factor[0]);
        next[j + 1] ^= _gfMul(gen[j], factor[1]);
      }
      gen = next;
    }
    final rem = List<int>.filled(ecLen, 0);
    for (final b in data) {
      final factor = b ^ rem[0];
      for (var i = 0; i < ecLen - 1; i++) {
        rem[i] = rem[i + 1] ^ _gfMul(gen[i + 1], factor);
      }
      rem[ecLen - 1] = _gfMul(gen[ecLen], factor);
    }
    return rem;
  }

  static List<List<bool>> encode(String text) {
    final payload = utf8.encode(text);
    final spec = _specs.firstWhere(
      (s) => s.dataCap >= payload.length + 2,
      orElse: () => _specs.last,
    );
    final bytes = payload.length > spec.dataCap - 2
        ? payload.sublist(0, spec.dataCap - 2)
        : payload;

    // Bit stream: byte mode (0100), 8-bit char count, data, terminator, pad bytes
    final bits = <int>[];
    void pushBits(int val, int len) {
      for (var i = len - 1; i >= 0; i--) {
        bits.add((val >> i) & 1);
      }
    }

    pushBits(0x4, 4);
    pushBits(bytes.length, 8);
    for (final b in bytes) {
      pushBits(b, 8);
    }
    final maxDataBits = spec.dataCap * 8;
    for (var i = 0; i < 4 && bits.length < maxDataBits; i++) {
      bits.add(0);
    }
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    var padToggle = false;
    while (bits.length < maxDataBits) {
      pushBits(padToggle ? 0x11 : 0xEC, 8);
      padToggle = !padToggle;
    }

    final dataBytes = Uint8List(spec.dataCap);
    for (var i = 0; i < spec.dataCap; i++) {
      var val = 0;
      for (var b = 0; b < 8; b++) {
        val = (val << 1) | bits[i * 8 + b];
      }
      dataBytes[i] = val;
    }

    final blockDataLen = spec.dataCap ~/ spec.blocks;
    final dataBlocks = <Uint8List>[];
    final ecBlocks = <List<int>>[];
    for (var b = 0; b < spec.blocks; b++) {
      final slice = dataBytes.sublist(b * blockDataLen, (b + 1) * blockDataLen);
      dataBlocks.add(slice);
      ecBlocks.add(_rsCompute(slice, spec.ecPerBlock));
    }

    final allCodewords = <int>[];
    for (var i = 0; i < blockDataLen; i++) {
      for (final db in dataBlocks) {
        allCodewords.add(db[i]);
      }
    }
    for (var i = 0; i < spec.ecPerBlock; i++) {
      for (final eb in ecBlocks) {
        allCodewords.add(eb[i]);
      }
    }

    final finalBits = <int>[];
    for (final cw in allCodewords) {
      for (var i = 7; i >= 0; i--) {
        finalBits.add((cw >> i) & 1);
      }
    }
    // Remainder bits for V2-6 = 7
    for (var i = 0; i < 7; i++) {
      finalBits.add(0);
    }

    final n = spec.size;
    final isFunc = List.generate(n, (_) => List<bool>.filled(n, false));
    final baseGrid = List.generate(n, (_) => List<bool>.filled(n, false));

    void setFunc(int r, int c, bool dark) {
      if (r < 0 || r >= n || c < 0 || c >= n) return;
      baseGrid[r][c] = dark;
      isFunc[r][c] = true;
    }

    void drawFinder(int top, int left) {
      for (var dr = -1; dr <= 7; dr++) {
        for (var dc = -1; dc <= 7; dc++) {
          final r = top + dr;
          final c = left + dc;
          if (r < 0 || r >= n || c < 0 || c >= n) continue;
          final inSep = dr == -1 || dr == 7 || dc == -1 || dc == 7;
          final dark = !inSep &&
              ((dr == 0 || dr == 6 || dc == 0 || dc == 6) ||
                  (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
          setFunc(r, c, dark);
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(0, n - 7);
    drawFinder(n - 7, 0);

    for (var i = 8; i < n - 8; i++) {
      setFunc(6, i, i.isEven);
      setFunc(i, 6, i.isEven);
    }

    for (final ar in spec.align) {
      for (final ac in spec.align) {
        if ((ar == 6 && ac == 6) ||
            (ar == 6 && ac == n - 7) ||
            (ar == n - 7 && ac == 6)) {
          continue;
        }
        for (var dr = -2; dr <= 2; dr++) {
          for (var dc = -2; dc <= 2; dc++) {
            final dark = dr.abs() == 2 || dc.abs() == 2 || (dr == 0 && dc == 0);
            setFunc(ar + dr, ac + dc, dark);
          }
        }
      }
    }

    // Dark module
    setFunc(4 * spec.version + 9, 8, true);

    // Reserve format areas
    for (var i = 0; i < 9; i++) {
      if (i != 6) {
        isFunc[8][i] = true;
        isFunc[i][8] = true;
      }
    }
    for (var i = n - 8; i < n; i++) {
      isFunc[8][i] = true;
      isFunc[i][8] = true;
    }

    // Version info for >= 7
    if (spec.version >= 7) {
      var vBits = spec.version << 12;
      for (var i = 5; i >= 0; i--) {
        if ((vBits & (1 << (i + 12))) != 0) {
          vBits ^= 0x1F25 << i;
        }
      }
      final verCode = (spec.version << 12) | vBits;
      for (var i = 0; i < 18; i++) {
        final dark = ((verCode >> i) & 1) == 1;
        final a = n - 11 + (i % 3);
        final b = i ~/ 3;
        setFunc(b, a, dark);
        setFunc(a, b, dark);
      }
    }

    // Place data codewords in zig-zag order
    var bitIdx = 0;
    var upward = true;
    for (var right = n - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var step = 0; step < n; step++) {
        final r = upward ? (n - 1 - step) : step;
        for (var dx = 0; dx < 2; dx++) {
          final c = right - dx;
          if (!isFunc[r][c]) {
            baseGrid[r][c] =
                bitIdx < finalBits.length && finalBits[bitIdx] == 1;
            bitIdx++;
          }
        }
      }
      upward = !upward;
    }

    // Evaluate masks 0..7
    var bestMask = 0;
    var bestScore = 1 << 30;
    List<List<bool>>? bestGrid;

    for (var mask = 0; mask < 8; mask++) {
      final candidate = List.generate(
        n,
        (r) => List.generate(n, (c) {
          if (isFunc[r][c]) return baseGrid[r][c];
          final invert = switch (mask) {
            0 => (r + c) % 2 == 0,
            1 => r % 2 == 0,
            2 => c % 3 == 0,
            3 => (r + c) % 3 == 0,
            4 => ((r ~/ 2) + (c ~/ 3)) % 2 == 0,
            5 => ((r * c) % 2) + ((r * c) % 3) == 0,
            6 => (((r * c) % 2) + ((r * c) % 3)) % 2 == 0,
            _ => (((r + c) % 2) + ((r * c) % 3)) % 2 == 0,
          };
          return invert ? !baseGrid[r][c] : baseGrid[r][c];
        }),
      );

      // Write format info (EC-L = 01 -> 5-bit data = (1 << 3) | mask)
      final fData = (1 << 3) | mask;
      var rem = fData << 10;
      for (var i = 4; i >= 0; i--) {
        if ((rem & (1 << (i + 10))) != 0) {
          rem ^= 0x537 << i;
        }
      }
      final format = ((fData << 10) | rem) ^ 0x5412;

      for (var i = 0; i <= 5; i++) {
        candidate[8][i] = ((format >> i) & 1) == 1;
      }
      candidate[8][7] = ((format >> 6) & 1) == 1;
      candidate[8][8] = ((format >> 7) & 1) == 1;
      candidate[7][8] = ((format >> 8) & 1) == 1;
      for (var i = 9; i < 15; i++) {
        candidate[14 - i][8] = ((format >> i) & 1) == 1;
      }
      for (var i = 0; i < 8; i++) {
        candidate[8][n - 1 - i] = ((format >> i) & 1) == 1;
      }
      for (var i = 8; i < 15; i++) {
        candidate[n - 15 + i][8] = ((format >> i) & 1) == 1;
      }

      final score = _penalty(candidate);
      if (score < bestScore) {
        bestScore = score;
        bestMask = mask;
        bestGrid = candidate;
      }
    }

    assert(bestMask >= 0);
    return bestGrid!;
  }

  /// Generates a crisp vector SVG string for printable A4 QR sheets.
  static String toSvg(String data, {int sizePx = 156}) {
    final g = encode(data);
    final n = g.length;
    final rects = StringBuffer();
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (g[r][c]) {
          rects.write('<rect x="$c" y="$r" width="1" height="1"/>');
        }
      }
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" width="$sizePx" height="$sizePx" '
        'viewBox="-2 -2 ${n + 4} ${n + 4}" shape-rendering="crispEdges">'
        '<rect x="-2" y="-2" width="${n + 4}" height="${n + 4}" fill="#fff"/>'
        '<g fill="#000">$rects</g></svg>';
  }

  /// Generates a crisp 24-bit uncompressed BMP data URI for 100% reliable
  /// rendering inside Android WebView PrintManager & HTML receipts.
  static String toBmpDataUri(String data, {int targetPx = 180}) {
    final g = encode(data);
    final n = g.length;
    if (n == 0) return '';
    const pad = 2;
    final total = n + pad * 2;
    final scale = (targetPx ~/ total).clamp(3, 6);
    final dim = total * scale;
    final rowStride = ((dim * 3 + 3) ~/ 4) * 4;
    final pixelDataSize = rowStride * dim;
    const headerSize = 54;
    final fileSize = headerSize + pixelDataSize;
    final bytes = Uint8List(fileSize);
    final bd = ByteData.view(bytes.buffer);
    // BMP File Header (14 bytes)
    bytes[0] = 0x42; // 'B'
    bytes[1] = 0x4D; // 'M'
    bd.setUint32(2, fileSize, Endian.little);
    bd.setUint32(10, headerSize, Endian.little);
    // DIB BITMAPINFOHEADER (40 bytes)
    bd.setUint32(14, 40, Endian.little);
    bd.setInt32(18, dim, Endian.little);
    bd.setInt32(22, -dim, Endian.little); // top-down
    bd.setUint16(26, 1, Endian.little);
    bd.setUint16(28, 24, Endian.little);
    bd.setUint32(34, pixelDataSize, Endian.little);
    bytes.fillRange(headerSize, fileSize, 0xFF); // white background
    for (var y = 0; y < dim; y++) {
      final mr = (y ~/ scale) - pad;
      final rowBase = headerSize + y * rowStride;
      for (var x = 0; x < dim; x++) {
        final mc = (x ~/ scale) - pad;
        if (mr >= 0 && mr < n && mc >= 0 && mc < n && g[mr][mc]) {
          final off = rowBase + x * 3;
          bytes[off] = 0x00;
          bytes[off + 1] = 0x00;
          bytes[off + 2] = 0x00;
        }
      }
    }
    return 'data:image/bmp;base64,${base64Encode(bytes)}';
  }

  /// Generates a standard uncompressed 8-bit grayscale PNG data URI so
  /// Android WebView PrintManager & browsers decode QR images reliably.
  static String toPngDataUri(String data, {int targetPx = 184}) {
    final g = encode(data);
    final n = g.length;
    if (n == 0) return '';
    const pad = 2;
    final total = n + pad * 2;
    final scale = (targetPx ~/ total).clamp(3, 6);
    final dim = total * scale;

    final raw = BytesBuilder(copy: false);
    for (var y = 0; y < dim; y++) {
      raw.addByte(0x00); // filter type 0 (None)
      final mr = (y ~/ scale) - pad;
      for (var x = 0; x < dim; x++) {
        final mc = (x ~/ scale) - pad;
        final dark = mr >= 0 && mr < n && mc >= 0 && mc < n && g[mr][mc];
        raw.addByte(dark ? 0x00 : 0xFF);
      }
    }
    final scanlines = raw.takeBytes();

    final zlib = BytesBuilder(copy: false);
    zlib.addByte(0x78); // CMF: deflate, 32K window
    zlib.addByte(0x01); // FLG: no preset dict, fastest/check bits
    var offset = 0;
    while (offset < scanlines.length) {
      final chunkLen =
          (scanlines.length - offset) > 65535 ? 65535 : (scanlines.length - offset);
      final isLast = offset + chunkLen >= scanlines.length;
      zlib.addByte(isLast ? 0x01 : 0x00);
      zlib.addByte(chunkLen & 0xFF);
      zlib.addByte((chunkLen >> 8) & 0xFF);
      final nlen = (~chunkLen) & 0xFFFF;
      zlib.addByte(nlen & 0xFF);
      zlib.addByte((nlen >> 8) & 0xFF);
      zlib.add(Uint8List.sublistView(scanlines, offset, offset + chunkLen));
      offset += chunkLen;
    }
    var s1 = 1;
    var s2 = 0;
    for (final b in scanlines) {
      s1 = (s1 + b) % 65521;
      s2 = (s2 + s1) % 65521;
    }
    final adler = ((s2 << 16) | s1) & 0xFFFFFFFF;
    zlib.add([
      (adler >> 24) & 0xFF,
      (adler >> 16) & 0xFF,
      (adler >> 8) & 0xFF,
      adler & 0xFF,
    ]);
    final idatPayload = zlib.takeBytes();

    final ihdr = Uint8List(13);
    final ihdrBd = ByteData.view(ihdr.buffer);
    ihdrBd.setUint32(0, dim, Endian.big);
    ihdrBd.setUint32(4, dim, Endian.big);
    ihdr[8] = 8; // bit depth
    ihdr[9] = 0; // grayscale

    final png = BytesBuilder(copy: false);
    png.add(const [137, 80, 78, 71, 13, 10, 26, 10]);
    _writePngChunk(png, 'IHDR', ihdr);
    _writePngChunk(png, 'IDAT', idatPayload);
    _writePngChunk(png, 'IEND', const []);
    return 'data:image/png;base64,${base64Encode(png.takeBytes())}';
  }

  static void _writePngChunk(BytesBuilder out, String type, List<int> data) {
    final len = data.length;
    out.add([
      (len >> 24) & 0xFF,
      (len >> 16) & 0xFF,
      (len >> 8) & 0xFF,
      len & 0xFF,
    ]);
    final typeAndData = Uint8List(4 + len);
    for (var i = 0; i < 4; i++) {
      typeAndData[i] = type.codeUnitAt(i);
    }
    typeAndData.setRange(4, 4 + len, data);
    out.add(typeAndData);
    final crc = _crc32(typeAndData);
    out.add([
      (crc >> 24) & 0xFF,
      (crc >> 16) & 0xFF,
      (crc >> 8) & 0xFF,
      crc & 0xFF,
    ]);
  }

  static int _crc32(Uint8List bytes) {
    var crc = 0xFFFFFFFF;
    for (final b in bytes) {
      crc ^= b;
      for (var i = 0; i < 8; i++) {
        crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xEDB88320 : (crc >>> 1);
      }
    }
    return crc ^ 0xFFFFFFFF;
  }

  static int _penalty(List<List<bool>> g) {
    final n = g.length;
    var score = 0;
    for (var r = 0; r < n; r++) {
      var run = 1;
      for (var c = 1; c < n; c++) {
        if (g[r][c] == g[r][c - 1]) {
          run++;
        } else {
          if (run >= 5) score += 3 + (run - 5);
          run = 1;
        }
      }
      if (run >= 5) score += 3 + (run - 5);
    }
    for (var c = 0; c < n; c++) {
      var run = 1;
      for (var r = 1; r < n; r++) {
        if (g[r][c] == g[r - 1][c]) {
          run++;
        } else {
          if (run >= 5) score += 3 + (run - 5);
          run = 1;
        }
      }
      if (run >= 5) score += 3 + (run - 5);
    }
    for (var r = 0; r < n - 1; r++) {
      for (var c = 0; c < n - 1; c++) {
        final v = g[r][c];
        if (g[r][c + 1] == v && g[r + 1][c] == v && g[r + 1][c + 1] == v) {
          score += 3;
        }
      }
    }
    return score;
  }
}

/// Renders a crisp, scannable ISO QR code widget with standard quiet zone.
class RealQrCodeWidget extends StatelessWidget {
  const RealQrCodeWidget({
    super.key,
    required this.data,
    this.size = 140,
  });

  final String data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final matrix = QrMatrixEncoder.encode(data);
    return Container(
      width: size,
      height: size,
      color: Colors.white,
      padding: const EdgeInsets.all(6),
      child: CustomPaint(
        painter: _QrPainter(matrix),
        size: Size(size - 12, size - 12),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.matrix);
  final List<List<bool>> matrix;

  @override
  void paint(Canvas canvas, Size size) {
    final n = matrix.length;
    if (n == 0) return;
    final moduleW = size.width / n;
    final moduleH = size.height / n;
    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (matrix[r][c]) {
          canvas.drawRect(
            Rect.fromLTWH(
              c * moduleW,
              r * moduleH,
              moduleW + 0.35,
              moduleH + 0.35,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => false;
}
