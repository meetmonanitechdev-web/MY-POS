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
  final normalized = _normalizeCsv(csvContent);
  await Clipboard.setData(ClipboardData(text: csvContent));
  if (Platform.isAndroid) {
    try {
      final res = await _downloadsChannel.invokeMethod<String>(
        'saveCsvToDownloads',
        {'filename': filename, 'content': normalized},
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
    await file.writeAsString(normalized);
    return 'Saved ${file.path}';
  } catch (_) {
    return 'Copied $filename CSV to clipboard';
  }
}
