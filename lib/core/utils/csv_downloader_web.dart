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
  return downloadFile(
    filename: filename,
    bytes: utf8.encode(normalized),
    mimeType: 'text/csv;charset=utf-8',
  );
}

Future<String> downloadFile({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) async {
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement;
  anchor.href = 'data:$mimeType;base64,${base64Encode(bytes)}';
  anchor.download = filename;
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  return 'Downloaded $filename';
}
