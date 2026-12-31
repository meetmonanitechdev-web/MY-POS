import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// Asks for a PIN or a one-time code that the server wants; null when cancelled. [copyText] is shown to be copied.
Future<String?> showCodeDialog(
  BuildContext context, {
  required String title,
  required String message,
  required int length,
  bool obscure = false,
  String copyText = '',
}) {
  var code = '';
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(message, style: const TextStyle(fontSize: 13)),
            if (copyText.isNotEmpty)
              Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      copyText,
                      style: const TextStyle(
                          fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy',
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () =>
                        Clipboard.setData(ClipboardData(text: copyText)),
                  ),
                ],
              ),
            const SizedBox(height: 14),
            TextField(
              autofocus: true,
              obscureText: obscure,
              keyboardType: TextInputType.number,
              maxLength: length,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: (v) => code = v,
              onSubmitted: (_) => Navigator.pop(ctx, code),
              decoration: InputDecoration(
                hintText: '$length digits',
                counterText: '',
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
          onPressed: () => Navigator.pop(ctx, code),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
}

/// Shows something that has to be passed on; stays until it is closed.
Future<void> showCopyDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String copyText,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      title: Text(
        title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(message, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 12),
          SelectableText(
            copyText,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Clipboard.setData(ClipboardData(text: copyText)),
          child: const Text('Copy'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppTheme.brandPlum),
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

Future<void> showStaffSetupCode(
        BuildContext context, String name, String code) =>
    showCopyDialog(
      context,
      title: 'Setup code for $name',
      message:
          'Give this code to $name. It is needed once, for the first login under "Staff Setup".',
      copyText: code,
    );
