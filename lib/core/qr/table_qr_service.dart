import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../api/live_restro_api.dart';
import '../data/mock_data.dart';
import '../state/app_state.dart';
import '../widgets/app_toast.dart';
import 'qr_encoder.dart';

class TableQrCardData {
  const TableQrCardData({
    this.tableId,
    required this.tableNumber,
    required this.zoneName,
    required this.url,
    this.token = '',
    this.pngBase64DataUrl = '',
  });

  final int? tableId;
  final String tableNumber;
  final String zoneName;
  final String url;
  final String token;
  final String pngBase64DataUrl;

  factory TableQrCardData.fromJson(Map<String, dynamic> json) {
    return TableQrCardData(
      tableId: intOrNull(json['table_id']),
      tableNumber: '${json['table_number'] ?? ''}',
      zoneName: '${json['zone_name'] ?? 'Dining Hall'}',
      url: '${json['url'] ?? ''}',
      token: '${json['token'] ?? ''}',
      pngBase64DataUrl: '${json['qr_code'] ?? ''}',
    );
  }
}

class TableQrRestaurantInfo {
  const TableQrRestaurantInfo(this.name, this.phone);
  final String name;
  final String phone;
}

/// Calls LiveRestro `/api/v1/qr-codes/*` endpoints when connected,
/// always using a non-localhost public/LAN `baseUrl`.
class TableQrService {
  TableQrService({
    required this.apiBaseUrl,
    required this.accessToken,
    required this.publicBaseUrl,
    this.outletId,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String apiBaseUrl;
  final String accessToken;
  final String publicBaseUrl;
  final int? outletId;
  final http.Client _client;

  Future<Map<String, dynamic>> _get(
    String path, [
    Map<String, String>? query,
  ]) async {
    final cleanApi = apiBaseUrl.trim().replaceAll(RegExp(r'/$'), '');
    final base = cleanApi.endsWith('/api/v1') ? cleanApi : '$cleanApi/api/v1';
    final uri = Uri.parse('$base$path').replace(queryParameters: query);
    final res = await _client.get(uri, headers: {
      if (accessToken.isNotEmpty) 'Authorization': 'Bearer $accessToken',
    }).timeout(const Duration(seconds: 4));

    if (res.statusCode == 401) {
      throw Exception('Session expired. Please log in again.');
    }
    if (res.statusCode != 200) {
      throw Exception('Request failed (${res.statusCode})');
    }
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return (body['data'] as Map<String, dynamic>?) ?? <String, dynamic>{};
  }

  Future<TableQrRestaurantInfo> fetchRestaurantInfo() async {
    final data = await _get('/qr-codes/restaurant-info', {
      if (outletId != null && outletId! > 0) 'outlet_id': '$outletId',
    });
    return TableQrRestaurantInfo(
      '${data['restaurant_name'] ?? 'LiveRestro POS'}',
      '${data['phone_number'] ?? ''}',
    );
  }

  Future<List<TableQrCardData>> createAllTableQrs() async {
    final data = await _get('/qr-codes/customer-menu/all', {
      'baseUrl': publicBaseUrl,
      if (outletId != null && outletId! > 0) 'outlet_id': '$outletId',
    });
    final zones = (data['zones'] as Map<String, dynamic>?) ?? {};
    return [
      for (final zone in zones.values)
        if (zone is Map<String, dynamic>)
          for (final table in ((zone['tables'] as List?) ?? const []))
            if (table is Map<String, dynamic>) TableQrCardData.fromJson(table),
    ];
  }
}

const MethodChannel _printerChannel = MethodChannel('com.liverestro/printer');

String _escHtml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Builds an A4 3x3 printable HTML document (matching web POS layout) and opens
/// the native Android Print / Save as PDF screen.
Future<void> printTableQrSheet(
  BuildContext context,
  AppState state,
  List<TableOption> selectedTables,
) async {
  var info = TableQrRestaurantInfo(
    state.activeRestaurantName,
    state.restaurantPhone,
  );
  List<TableQrCardData> cards = <TableQrCardData>[];

  // Try remote LiveRestro QR token API first when connected
  if (state.isApiConnected && state.apiBaseUrl.trim().isNotEmpty) {
    try {
      final svc = TableQrService(
        apiBaseUrl: state.apiBaseUrl,
        accessToken: state.authToken,
        publicBaseUrl: state.publicQrBaseUrl,
        outletId: state.selectedOutletId,
      );
      final remoteInfo = await svc.fetchRestaurantInfo();
      final remoteCards = await svc.createAllTableQrs();
      final tokMap = <int, String>{
        for (final c in remoteCards)
          if (c.tableId != null && c.token.isNotEmpty) c.tableId!: c.token,
      };
      if (tokMap.isNotEmpty) {
        state.cacheTableQrTokens(tokMap);
      }
      if (remoteInfo.name.trim().isNotEmpty) {
        info = remoteInfo;
      }
      if (selectedTables.length < state.tables.length) {
        final wanted = selectedTables
            .map((t) => (t.shortName.isEmpty ? t.name : t.shortName).toLowerCase())
            .toSet();
        cards = remoteCards
            .where((c) => wanted.contains(c.tableNumber.toLowerCase()))
            .toList();
      } else {
        cards = remoteCards;
      }
    } catch (_) {
      // Fallback gracefully to local generated QR cards below
    }
  }

  if (cards.isEmpty) {
    cards = selectedTables
        .map(
          (t) => TableQrCardData(
            tableNumber: t.shortName.isEmpty ? t.name : t.shortName,
            zoneName: t.zone.isEmpty ? 'Main Hall' : t.zone,
            url: state.tableQrUrl(t),
          ),
        )
        .toList();
  }

  if (cards.isEmpty) {
    if (context.mounted) {
      showAppToast(context, 'No tables available to print QR', isError: true);
    }
    return;
  }

  const perPage = 9;
  final pageCount = (cards.length / perPage).ceil();
  final pagesHtml = StringBuffer();

  for (var p = 0; p < pageCount; p++) {
    final slice = cards.skip(p * perPage).take(perPage).toList();
    pagesHtml.write('<div class="sheet">');
    pagesHtml.write('<div class="grid">');
    for (final c in slice) {
      final hasPng = c.pngBase64DataUrl.startsWith('data:image/') &&
          c.pngBase64DataUrl.contains(',');
      final qrMarkup = hasPng
          ? '<img src="${c.pngBase64DataUrl}" width="168" height="168" alt="QR"/>'
          : QrMatrixEncoder.toSvg(c.url, sizePx: 168);
      pagesHtml.write('''
        <div class="card">
          <div class="top">
            <div class="rname">${_escHtml(info.name)}</div>
            <div class="rphone">${_escHtml(info.phone)}</div>
          </div>
          <div class="badges">
            <span class="badge zone">${_escHtml(c.zoneName)}</span>
            <span class="badge tbl">${_escHtml(c.tableNumber)}</span>
          </div>
          <div class="qr">$qrMarkup</div>
          <div class="scan">Scan to Order</div>
        </div>
      ''');
    }
    pagesHtml.write('</div>');
    pagesHtml.write(
        '<div class="footer">Page ${p + 1} of $pageCount | Generated by LiveRestro POS</div>');
    pagesHtml.write('</div>');
  }

  final docHtml = '''<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8"/>
<title>LiveRestro Table QR Codes</title>
<style>
  @page { size: A4; margin: 8mm; }
  * { box-sizing: border-box; }
  body { margin: 0; font-family: Arial, Helvetica, sans-serif; color: #111827; }
  .sheet { page-break-after: always; padding: 2mm; }
  .sheet:last-child { page-break-after: auto; }
  .grid { display: grid; grid-template-columns: repeat(3, 1fr); gap: 4mm; }
  .card { border: 1px solid #d1d5db; border-radius: 8px; padding: 4mm; text-align: center; break-inside: avoid; background: #fff; }
  .rname { font-size: 12px; font-weight: 800; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
  .rphone { font-size: 9px; color: #6b7280; margin-top: 2px; }
  .badges { margin: 6px 0; display: flex; justify-content: center; gap: 6px; flex-wrap: wrap; }
  .badge { color: #fff; font-size: 10px; font-weight: 700; padding: 3px 7px; border-radius: 4px; }
  .zone { background: #C41E3A; }
  .tbl { background: #0066CC; }
  .qr { display: flex; justify-content: center; margin: 6px 0; }
  .scan { font-size: 11px; font-weight: 800; margin-top: 4px; }
  .footer { text-align: center; font-size: 9px; color: #6b7280; margin-top: 6mm; }
</style>
</head>
<body>$pagesHtml</body>
</html>''';

  if (context.mounted) {
    showAppToast(context, 'Preparing A4 QR sheet (${cards.length} tables)...');
  }
  try {
    await _printerChannel.invokeMethod<bool>('printHtml', {
      'html': docHtml,
      'jobName': 'LiveRestro Table QR Codes',
      'paperSize': 'A4',
    });
  } catch (e) {
    if (context.mounted) {
      showAppToast(context, 'Could not open print dialog: $e', isError: true);
    }
  }
}
