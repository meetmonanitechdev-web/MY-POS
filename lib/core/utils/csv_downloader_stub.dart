import 'package:flutter/services.dart';

Future<String> downloadCsvFile({
  required String filename,
  required String csvContent,
}) async {
  await Clipboard.setData(ClipboardData(text: csvContent));
  return 'Copied $filename CSV to clipboard';
}
