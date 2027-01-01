import 'dart:typed_data';
import 'csv_downloader_stub.dart'
    if (dart.library.js_interop) 'csv_downloader_web.dart'
    if (dart.library.io) 'csv_downloader_io.dart' as impl;

Future<String> downloadCsvFile({
  required String filename,
  required String csvContent,
}) =>
    impl.downloadCsvFile(filename: filename, csvContent: csvContent);

/// Saves a file of the server (PDF, Excel) in Downloads and tells where.
Future<String> downloadFile({
  required String filename,
  required Uint8List bytes,
  required String mimeType,
}) =>
    impl.downloadFile(filename: filename, bytes: bytes, mimeType: mimeType);
