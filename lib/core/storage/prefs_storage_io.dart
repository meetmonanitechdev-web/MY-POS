import 'dart:io';
import 'package:flutter/services.dart';

const MethodChannel _prefsChannel = MethodChannel('com.liverestro/prefs');

Future<String?> getStringImpl(String key) async {
  if (!Platform.isAndroid && !Platform.isIOS) return null;
  try {
    return await _prefsChannel.invokeMethod<String>('getString', {'key': key});
  } catch (_) {
    return null;
  }
}

Future<void> setStringImpl(String key, String value) async {
  if (!Platform.isAndroid && !Platform.isIOS) return;
  try {
    await _prefsChannel.invokeMethod<void>('setString', {
      'key': key,
      'value': value,
    });
  } catch (_) {
    // Ignore when native channel isn't bound (e.g. unit tests)
  }
}
