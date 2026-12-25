import 'dart:io';
import 'package:flutter/services.dart';

const MethodChannel _voiceChannel = MethodChannel('com.liverestro/voice');

Future<void> speak(String message) async {
  if (message.trim().isEmpty) return;
  if (Platform.isAndroid) {
    try {
      await _voiceChannel.invokeMethod('speak', {'text': message});
    } catch (_) {
      // Ignore if native TTS channel isn't bound (e.g. unit tests)
    }
  }
}

Future<void> stop() async {
  if (Platform.isAndroid) {
    try {
      await _voiceChannel.invokeMethod('stop');
    } catch (_) {}
  }
}
