import 'package:web/web.dart' as web;

Future<void> speak(String message) async {
  if (message.trim().isEmpty) return;
  try {
    web.window.speechSynthesis.cancel();
    final utterance = web.SpeechSynthesisUtterance(message);
    utterance.rate = 1.0;
    web.window.speechSynthesis.speak(utterance);
  } catch (_) {}
}

Future<void> stop() async {
  try {
    web.window.speechSynthesis.cancel();
  } catch (_) {}
}
