import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'qr_image_picker_stub.dart'
    if (dart.library.js_interop) 'qr_image_picker_web.dart' as impl;

Future<String?> pickQrImageBase64() => impl.pickQrImageBase64();

/// A photo large enough to read its text. Null when nothing was chosen.
Future<String?> pickPhotoBase64() => impl.pickPhotoBase64();

/// Converts a PNG/JPEG base64 image into centered ESC/POS `GS v 0` raster bytes,
/// returning base64-encoded ESC/POS bytes for thermal printing.
Future<String> buildEscPosQrRasterBase64(
  String imageBase64, {
  int maxWidthPx = 224,
}) async {
  if (imageBase64.trim().isEmpty) return '';
  try {
    final raw = base64Decode(imageBase64.trim());
    final codec = await ui.instantiateImageCodec(raw);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final srcW = image.width;
    final srcH = image.height;
    if (srcW <= 0 || srcH <= 0) {
      image.dispose();
      return '';
    }
    final byteData = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (byteData == null) return '';

    final cappedW = srcW > maxWidthPx ? maxWidthPx : srcW;
    final targetW = ((cappedW + 7) ~/ 8) * 8;
    final targetH = (srcH * targetW / srcW).round().clamp(16, 420);
    final xBytes = targetW ~/ 8;

    final out = <int>[
      0x1B, 0x61, 0x01, // ESC a 1 (Center)
      0x1D, 0x76, 0x30, 0x00, // GS v 0 m=0
      xBytes & 0xFF,
      (xBytes >> 8) & 0xFF,
      targetH & 0xFF,
      (targetH >> 8) & 0xFF,
    ];

    final pixels = byteData.buffer.asUint8List();
    for (var y = 0; y < targetH; y++) {
      final sy = (y * srcH ~/ targetH).clamp(0, srcH - 1);
      for (var xb = 0; xb < xBytes; xb++) {
        var byteVal = 0;
        for (var bit = 0; bit < 8; bit++) {
          final x = xb * 8 + bit;
          final sx = (x * srcW ~/ targetW).clamp(0, srcW - 1);
          final idx = (sy * srcW + sx) * 4;
          final r = pixels[idx];
          final g = pixels[idx + 1];
          final b = pixels[idx + 2];
          final a = pixels[idx + 3];
          final lum = (0.299 * r + 0.587 * g + 0.114 * b);
          if (a > 128 && lum < 165) {
            byteVal |= (1 << (7 - bit));
          }
        }
        out.add(byteVal);
      }
    }
    out.addAll([0x0A, 0x1B, 0x61, 0x00]); // LF + ESC a 0 (Left)
    return base64Encode(Uint8List.fromList(out));
  } catch (_) {
    return '';
  }
}
