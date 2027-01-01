import 'package:flutter/services.dart';

const _shareChannel = MethodChannel('com.liverestro/share');

Future<String?> pickQrImageBase64() => _pick(false);

Future<String?> pickPhotoBase64() => _pick(true);

Future<String?> _pick(bool photo) async {
  try {
    final res = await _shareChannel
        .invokeMethod<String>('pickImageBase64', {'photo': photo});
    if (res == null || res.trim().isEmpty) return null;
    return res.trim();
  } catch (_) {
    return null;
  }
}
