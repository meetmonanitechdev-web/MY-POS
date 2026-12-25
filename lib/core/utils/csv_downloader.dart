import 'csv_downloader_stub.dart'
    if (dart.library.js_interop) 'csv_downloader_web.dart'
    if (dart.library.io) 'csv_downloader_io.dart' as impl;

Future<String> downloadCsvFile({
  required String filename,
  required String csvContent,
}) =>
    impl.downloadCsvFile(filename: filename, csvContent: csvContent);
