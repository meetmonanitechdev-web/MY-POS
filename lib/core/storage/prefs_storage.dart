import 'prefs_storage_stub.dart'
    if (dart.library.js_interop) 'prefs_storage_web.dart'
    if (dart.library.io) 'prefs_storage_io.dart' as impl;

/// Lightweight persistent key-value store backed by Android SharedPreferences or Web localStorage.
class PrefsStorage {
  const PrefsStorage._();

  static Future<String?> getString(String key) => impl.getStringImpl(key);

  static Future<void> setString(String key, String value) =>
      impl.setStringImpl(key, value);
}
