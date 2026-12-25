import 'package:web/web.dart' as web;

Future<String?> getStringImpl(String key) async {
  try {
    return web.window.localStorage.getItem('liverestro_$key');
  } catch (_) {
    return null;
  }
}

Future<void> setStringImpl(String key, String value) async {
  try {
    web.window.localStorage.setItem('liverestro_$key', value);
  } catch (_) {
    // Ignore storage quota / private mode failures
  }
}
