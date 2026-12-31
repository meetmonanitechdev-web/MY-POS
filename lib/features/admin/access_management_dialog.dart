import 'package:flutter/material.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// PIN modal shown before entering the separate Admin Management Portal.
Future<bool> showAccessManagementPinDialog(
  BuildContext context,
  AppState state,
) async {
  if (!state.isAdminUser) {
    showAppToast(
      context,
      'Admin dashboard is restricted to Admin accounts',
      isError: true,
    );
    return false;
  }
  final res = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _AccessManagementDialog(state: state),
  );
  return res == true;
}

class _AccessManagementDialog extends StatefulWidget {
  const _AccessManagementDialog({required this.state});
  final AppState state;

  @override
  State<_AccessManagementDialog> createState() =>
      _AccessManagementDialogState();
}

class _AccessManagementDialogState extends State<_AccessManagementDialog> {
  String _pin = '';
  String? _error;

  Future<bool> _verifyPin() async {
    if (_pin.length != 4) {
      setState(() => _error = 'Enter 4-digit PIN');
      return false;
    }
    final bool ok;
    try {
      ok = await widget.state.verifyAdminPinLive(_pin);
    } on Exception catch (e) {
      if (mounted) {
        setState(() {
          _error = AppState.errorText(e);
          _pin = '';
        });
      }
      return false;
    }
    if (!mounted) return ok;
    if (ok) {
      Navigator.of(context).pop(true);
      return true;
    }
    setState(() {
      _error = 'Incorrect PIN';
      _pin = '';
    });
    return false;
  }

  void _addDigit(String d) {
    if (_pin.length >= 4) return;
    setState(() {
      _error = null;
      _pin += d;
    });
  }

  void _backspace() {
    if (_pin.isEmpty) return;
    setState(() {
      _error = null;
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  void _clear() {
    setState(() {
      _error = null;
      _pin = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget keyBtn(
      String label, {
      required VoidCallback onTap,
      double fontSize = 16,
    }) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: onTap,
              child: Container(
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                ),
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: fontSize,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Access Management',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Enter your PIN to access the management panel',
                style: TextStyle(fontSize: 13, color: Color(0xFF4B5563)),
              ),
              const SizedBox(height: 16),
              const Text(
                'Enter Your PIN',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(4, (i) {
                  final filled = i < _pin.length;
                  final active = i == _pin.length;
                  return Container(
                    width: 48,
                    height: 48,
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: active
                            ? AppTheme.brandPlum
                            : (filled
                                ? const Color(0xFF4B5563)
                                : const Color(0xFFD1D5DB)),
                        width: active ? 2 : 1.2,
                      ),
                    ),
                    child: Text(
                      filled ? '•' : '',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  );
                }),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFFB91C1C),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF9FAFB),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        keyBtn('1', onTap: () => _addDigit('1')),
                        keyBtn('2', onTap: () => _addDigit('2')),
                        keyBtn('3', onTap: () => _addDigit('3')),
                      ],
                    ),
                    Row(
                      children: [
                        keyBtn('4', onTap: () => _addDigit('4')),
                        keyBtn('5', onTap: () => _addDigit('5')),
                        keyBtn('6', onTap: () => _addDigit('6')),
                      ],
                    ),
                    Row(
                      children: [
                        keyBtn('7', onTap: () => _addDigit('7')),
                        keyBtn('8', onTap: () => _addDigit('8')),
                        keyBtn('9', onTap: () => _addDigit('9')),
                      ],
                    ),
                    Row(
                      children: [
                        keyBtn('← Back', fontSize: 12.5, onTap: _backspace),
                        keyBtn('0', onTap: () => _addDigit('0')),
                        keyBtn('Clear', fontSize: 12.5, onTap: _clear),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.brandPlum,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: _verifyPin,
                      child: const Text('Verify'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'Tap buttons to enter your 4-digit Admin PIN',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
