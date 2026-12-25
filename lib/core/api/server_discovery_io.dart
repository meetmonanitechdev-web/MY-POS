import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;

bool _isPrivateIpv4(String ip) {
  final parts = ip.split('.');
  if (parts.length != 4) return false;
  final a = int.tryParse(parts[0]) ?? -1;
  final b = int.tryParse(parts[1]) ?? -1;
  if (a == 192 && b == 168) return true;
  if (a == 10) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  return false;
}

bool _isHealthyPayload(dynamic data) {
  if (data is! Map<String, dynamic>) return false;
  final status = (data['status'] ?? '').toString().toLowerCase();
  return data['ok'] == true ||
      data['healthy'] == true ||
      data['success'] == true ||
      status == 'ok' ||
      status == 'healthy' ||
      status == 'up';
}

Future<bool> _verifyHealth(http.Client client, String baseUrl) async {
  for (final path in const ['/health', '/api/health']) {
    try {
      final resp = await client
          .get(Uri.parse('$baseUrl$path'))
          .timeout(const Duration(milliseconds: 900));
      if (resp.statusCode == 200) {
        final data = jsonDecode(resp.body);
        if (_isHealthyPayload(data)) {
          return true;
        }
      }
    } catch (_) {
      // Try next health endpoint
    }
  }
  return false;
}

Future<bool> _canConnectTcp(String ip, int port) async {
  try {
    final sock = await Socket.connect(
      ip,
      port,
      timeout: const Duration(milliseconds: 420),
    );
    sock.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

Future<String?> discoverApiUrlImpl({
  List<String> priorityUrls = const [],
}) async {
  final client = http.Client();
  try {
    final checked = <String>{};
    for (final raw in [
      ...priorityUrls,
      'http://127.0.0.1:8080',
      'http://10.0.2.2:8080',
    ]) {
      final url = raw.trim();
      if (url.isEmpty || !checked.add(url)) continue;
      if (await _verifyHealth(client, url)) {
        return url;
      }
    }

    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );

    final prefixes = <String>{};
    final selfIps = <String>{};
    for (final iface in interfaces) {
      for (final addr in iface.addresses) {
        final ip = addr.address;
        if (_isPrivateIpv4(ip)) {
          selfIps.add(ip);
          final dot = ip.lastIndexOf('.');
          if (dot > 0) {
            prefixes.add(ip.substring(0, dot));
          }
        }
      }
    }

    final candidateIps = <String>[];
    for (final prefix in prefixes) {
      // Check common gateway/host endings first, then remaining 1..254
      final preferred = [1, 2, 10, 12, 50, 100, 101, 150, 200];
      for (final last in preferred) {
        final ip = '$prefix.$last';
        if (!selfIps.contains(ip)) candidateIps.add(ip);
      }
      for (var last = 1; last <= 254; last++) {
        if (preferred.contains(last)) continue;
        final ip = '$prefix.$last';
        if (!selfIps.contains(ip)) candidateIps.add(ip);
      }
    }

    const batchSize = 48;
    for (var i = 0; i < candidateIps.length; i += batchSize) {
      final end =
          (i + batchSize < candidateIps.length) ? i + batchSize : candidateIps.length;
      final batch = candidateIps.sublist(i, end);
      final openIps = <String>[];
      await Future.wait(
        batch.map((ip) async {
          if (await _canConnectTcp(ip, 8080)) {
            openIps.add(ip);
          }
        }),
      );
      for (final ip in openIps) {
        final url = 'http://$ip:8080';
        if (await _verifyHealth(client, url)) {
          return url;
        }
      }
    }
    return null;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}
