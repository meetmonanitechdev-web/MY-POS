import 'dart:async';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// The browser gives the original file.
Future<String?> pickPhotoBase64() => pickQrImageBase64();

Future<String?> pickQrImageBase64() {
  final completer = Completer<String?>();
  final input = web.document.createElement('input') as web.HTMLInputElement;
  input.type = 'file';
  input.accept = 'image/*';
  input.style.display = 'none';
  web.document.body?.append(input);

  void cleanup() {
    input.remove();
  }

  input.onChange.listen((_) {
    final files = input.files;
    if (files == null || files.length == 0) {
      cleanup();
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      cleanup();
      if (!completer.isCompleted) completer.complete(null);
      return;
    }
    final reader = web.FileReader();
    reader.onLoadEnd.listen((_) {
      cleanup();
      final result = (reader.result as JSString?)?.toDart ?? '';
      final commaIdx = result.indexOf(',');
      final base64Str = commaIdx >= 0 ? result.substring(commaIdx + 1) : result;
      if (!completer.isCompleted) {
        completer.complete(base64Str.trim().isEmpty ? null : base64Str.trim());
      }
    });
    reader.readAsDataURL(file);
  });

  input.click();
  return completer.future;
}
