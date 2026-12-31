import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';

/// Result returned from [showCustomerDetailsDialog].
class CustomerDetailsResult {
  const CustomerDetailsResult({
    required this.name,
    required this.phone,
    this.channel,
  });

  final String name;
  final String phone;
  /// `'whatsapp'`, `'sms'`, or `null` when used for Pickup / Dine-In lookup.
  final String? channel;
}

/// Reusable Customer Details popup with 3-digit mobile auto-complete.
/// Shared across E-Bill sharing, Pickup Orders, and Dine-In Customer Lookup.
Future<CustomerDetailsResult?> showCustomerDetailsDialog(
  BuildContext context, {
  String title = 'Customer Details',
  String? subtitle,
  String initialName = '',
  String initialPhone = '',
  bool showSendChannels = false,
  String submitLabel = 'Save',
}) {
  return showDialog<CustomerDetailsResult>(
    context: context,
    builder: (_) => _CustomerDetailsDialog(
      title: title,
      subtitle: subtitle,
      initialName: initialName,
      initialPhone: initialPhone,
      showSendChannels: showSendChannels,
      submitLabel: submitLabel,
    ),
  );
}

class _CustomerDetailsDialog extends StatefulWidget {
  const _CustomerDetailsDialog({
    required this.title,
    required this.initialName,
    required this.initialPhone,
    required this.showSendChannels,
    required this.submitLabel,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final String initialName;
  final String initialPhone;
  final bool showSendChannels;
  final String submitLabel;

  @override
  State<_CustomerDetailsDialog> createState() => _CustomerDetailsDialogState();
}

class _CustomerDetailsDialogState extends State<_CustomerDetailsDialog> {
  late final TextEditingController _phoneCtrl;
  late final TextEditingController _nameCtrl;
  final ValueNotifier<List<({String name, String phone, int visits})>>
      _suggestionsVN = ValueNotifier(const []);
  final ValueNotifier<bool> _loadingVN = ValueNotifier(false);
  String? _error;
  String _lastQuery = '';
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _phoneCtrl = TextEditingController(text: widget.initialPhone);
    _nameCtrl = TextEditingController(text: widget.initialName);
    final digits = _digitsOnly(widget.initialPhone);
    if (digits.length >= 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _runSearch(digits));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _suggestionsVN.dispose();
    _loadingVN.dispose();
    _phoneCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  String _digitsOnly(String raw) => raw.replaceAll(RegExp(r'\D'), '');

  void _scheduleSearch(String digits) {
    _debounce?.cancel();
    if (digits.length < 3) {
      _suggestionsVN.value = const [];
      _loadingVN.value = false;
      _lastQuery = '';
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) _runSearch(digits);
    });
  }

  Future<void> _runSearch(String digits) async {
    if (digits == _lastQuery) return;
    _lastQuery = digits;
    _loadingVN.value = true;
    final state =
        context.getInheritedWidgetOfExactType<AppStateScope>()?.notifier;
    if (state == null) {
      _loadingVN.value = false;
      return;
    }
    final matches = await state.searchCustomersByPhone(digits);
    if (!mounted || _lastQuery != digits) return;
    _suggestionsVN.value = matches;
    _loadingVN.value = false;
  }

  void _selectCustomer(({String name, String phone, int visits}) c) {
    _phoneCtrl.text = c.phone;
    _nameCtrl.text = c.name;
    _suggestionsVN.value = const [];
    if (_error != null) setState(() => _error = null);
  }

  void _submit({String? channel}) {
    final phone = _digitsOnly(_phoneCtrl.text);
    final name = _nameCtrl.text.trim();
    if (phone.isEmpty) {
      setState(() => _error = 'Mobile number is required (10 digits).');
      return;
    }
    if (phone.length != 10) {
      setState(() => _error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    if (!RegExp(r'^[6-9]').hasMatch(phone)) {
      setState(
        () => _error = 'Mobile number must start with 6, 7, 8, or 9.',
      );
      return;
    }
    Navigator.of(context).pop(
      CustomerDetailsResult(
        name: name.isNotEmpty ? name : 'Walk-in Guest',
        phone: phone,
        channel: channel,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      titlePadding: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      clipBehavior: Clip.antiAlias,
      title: Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        color: AppTheme.brandPlum,
        child: Row(
          children: [
            Icon(
              widget.showSendChannels
                  ? Icons.receipt_long_outlined
                  : Icons.person_search_outlined,
              color: Colors.white,
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (widget.subtitle != null)
                    Text(
                      widget.subtitle!,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                maxLength: 10,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(10),
                ],
                decoration: InputDecoration(
                  labelText: 'Mobile Number *',
                  hintText: 'Enter first 3 digits to search...',
                  counterText: '',
                  prefixIcon: const Icon(Icons.phone_outlined, size: 19),
                  suffixIcon: ValueListenableBuilder<bool>(
                    valueListenable: _loadingVN,
                    builder: (_, loading, __) => SizedBox(
                      width: 36,
                      height: 36,
                      child: loading
                          ? const Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : null,
                    ),
                  ),
                  isDense: true,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (v) {
                  if (_error != null) {
                    setState(() => _error = null);
                  }
                  _scheduleSearch(_digitsOnly(v));
                },
              ),
              ValueListenableBuilder<
                  List<({String name, String phone, int visits})>>(
                valueListenable: _suggestionsVN,
                builder: (_, suggestions, __) {
                  if (suggestions.isNotEmpty) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 160),
                        child: Material(
                          color: const Color(0xFFF9FAFB),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                            side: const BorderSide(color: Color(0xFFD1D5DB)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var idx = 0;
                                    idx < suggestions.length;
                                    idx++) ...[
                                  if (idx > 0) const Divider(height: 1),
                                  ListTile(
                                    dense: true,
                                    leading: const Icon(
                                      Icons.person_outline,
                                      size: 18,
                                      color: AppTheme.brandPlum,
                                    ),
                                    title: Text(
                                      suggestions[idx].name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    subtitle: Text(
                                      '${suggestions[idx].phone} • ${suggestions[idx].visits} visit(s)',
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    onTap: () =>
                                        _selectCustomer(suggestions[idx]),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }
                  return ValueListenableBuilder<bool>(
                    valueListenable: _loadingVN,
                    builder: (_, loading, __) {
                      final d = _digitsOnly(_phoneCtrl.text);
                      if (d.length >= 3 && !loading) {
                        return const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'No existing customer found — enter new customer name below.',
                            style: TextStyle(
                                fontSize: 11.5, color: Color(0xFF6B7280)),
                          ),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  );
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Customer Name',
                  hintText: 'Enter customer name',
                  prefixIcon: Icon(Icons.person_outline, size: 19),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.showSendChannels) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.star_outline_rounded,
                        size: 17,
                        color: Color(0xFF15803D),
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Includes bill summary + Google Review link asking for feedback.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF166534),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFFDC2626),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      actions: widget.showSendChannels
          ? [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              OutlinedButton.icon(
                onPressed: () => _submit(channel: 'sms'),
                icon: const Icon(Icons.sms_outlined, size: 16),
                label: const Text('SMS'),
              ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF16A34A),
                ),
                onPressed: () => _submit(channel: 'whatsapp'),
                icon: const Icon(Icons.chat_outlined, size: 16),
                label: const Text('WhatsApp'),
              ),
            ]
          : [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.brandPlum,
                ),
                onPressed: () => _submit(),
                child: Text(widget.submitLabel),
              ),
            ],
    );
  }
}
