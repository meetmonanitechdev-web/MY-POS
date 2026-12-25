import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

Future<String> downloadCsvFile({
  required String filename,
  required String csvContent,
}) async {
  final crlf = csvContent.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
  final normalized = crlf.startsWith('\uFEFF') ? crlf : '\uFEFF$crlf';
  await Clipboard.setData(ClipboardData(text: csvContent));
  final b64 = base64Encode(utf8.encode(normalized));
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
  anchor.href = 'data:text/csv;charset=utf-8;base64,$b64';
  anchor.download = filename;
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  return 'Downloaded $filename';
}
