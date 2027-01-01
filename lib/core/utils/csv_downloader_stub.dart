import 'package:flutter/services.dart';

Future<String> downloadCsvFile({
  required String filename,
  required String csvContent,
}) async {
  await Clipboard.setData(ClipboardData(text: csvContent));
  return 'Copied $filename CSV to clipboard';
}

Future<String> downloadFile({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) async =>
    'Files cannot be saved on this device';
