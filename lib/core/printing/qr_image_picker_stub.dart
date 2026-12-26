import 'package:flutter/services.dart';

const _shareChannel = MethodChannel('com.liverestro/share');

Future<String?> pickQrImageBase64() async {
  try {
    final res = await _shareChannel.invokeMethod<String>('pickImageBase64');
    if (res == null || res.trim().isEmpty) return null;
    return res.trim();
  } catch (_) {
    return null;
  }
}
