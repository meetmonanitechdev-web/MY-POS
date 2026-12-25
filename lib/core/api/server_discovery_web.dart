import 'dart:convert';
import 'package:http/http.dart' as http;

Future<String?> discoverApiUrlImpl({
  List<String> priorityUrls = const [],
}) async {
  final client = http.Client();
  try {
    final host = Uri.base.host;
    final candidates = <String>[
      ...priorityUrls,
      if (host.isNotEmpty) 'http://$host:8080',
      'http://127.0.0.1:8080',
    ];
    for (final url in candidates.toSet()) {
      if (url.isEmpty) continue;
      for (final path in const ['/health', '/api/health']) {
        try {
          final resp = await client
              .get(Uri.parse('$url$path'))
              .timeout(const Duration(milliseconds: 900));
          if (resp.statusCode == 200) {
            final data = jsonDecode(resp.body);
            if (data is Map<String, dynamic>) {
              final status = (data['status'] ?? '').toString().toLowerCase();
              if (data['ok'] == true ||
                  data['healthy'] == true ||
                  data['success'] == true ||
                  status == 'ok' ||
                  status == 'healthy') {
                return url;
              }
            }
          }
        } catch (_) {
          // Try next path/candidate
        }
      }
    }
    return null;
  } finally {
    client.close();
  }
}
