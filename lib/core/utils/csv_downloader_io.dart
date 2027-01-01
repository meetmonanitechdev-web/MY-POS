import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';

const MethodChannel _downloadsChannel = MethodChannel('com.liverestro/downloads');

String _normalizeCsv(String raw) {
  final crlf = raw.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n');
  return crlf.startsWith('\uFEFF') ? crlf : '\uFEFF$crlf';
}

Future<String> downloadCsvFile({
  required String filename,
  required String csvContent,
}) async {
  await Clipboard.setData(ClipboardData(text: csvContent));
  return await _save(filename, utf8.encode(_normalizeCsv(csvContent)), 'text/csv') ??
      'Copied $filename CSV to clipboard';
}

Future<String> downloadFile({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) async =>
    await _save(filename, bytes, mimeType) ?? 'Could not save $filename';

/// Where the file was saved, or null.
Future<String?> _save(String filename, Uint8List bytes, String mimeType) async {
  if (Platform.isAndroid) {
    try {
      final res = await _downloadsChannel.invokeMethod<String>(
        'saveToDownloads',
        {'filename': filename, 'bytes': bytes, 'mimeType': mimeType},
      );
      if (res != null && res.isNotEmpty) {
        return res;
      }
    } catch (_) {
      // Fall through to filesystem fallback
    }
  }
  try {
    final dlDir = Directory('/storage/emulated/0/Download');
    final targetDir = await dlDir.exists() ? dlDir : Directory.systemTemp;
    final file = File('${targetDir.path}/$filename');
    await file.writeAsBytes(bytes);
    return 'Saved ${file.path}';
  } catch (_) {
    return null;
  }
}
