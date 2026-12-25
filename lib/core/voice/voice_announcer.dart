import 'voice_announcer_stub.dart'
    if (dart.library.io) 'voice_announcer_io.dart'
    if (dart.library.js_interop) 'voice_announcer_web.dart' as impl;

/// Plays and stops spoken voice announcements for Kitchen Display alerts.
class VoiceAnnouncer {
  static Future<void> speak(String message) => impl.speak(message);

  static Future<void> stop() => impl.stop();
}
