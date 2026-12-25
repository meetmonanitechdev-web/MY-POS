import 'server_discovery_stub.dart'
    if (dart.library.js_interop) 'server_discovery_web.dart'
    if (dart.library.io) 'server_discovery_io.dart' as impl;

/// Auto-discovers the LiveRestro Python API server on the active local network.
class ServerDiscovery {
  const ServerDiscovery._();

  /// Normalizes user-typed host/URL (e.g. `192.168.29.12` -> `http://192.168.29.12:8080`).
  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed != null && !parsed.hasPort && parsed.scheme == 'http') {
      trimmed = '$trimmed:8080';
    }
    return trimmed;
  }

  static Future<String?> discoverApiUrl({
    List<String> priorityUrls = const [],
  }) =>
      impl.discoverApiUrlImpl(priorityUrls: priorityUrls);
}
