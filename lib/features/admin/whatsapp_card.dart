import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/app_toast.dart';
import '../../core/widgets/code_dialog.dart';

/// E-bills on WhatsApp and the wallet that pays for them. Shown only to the owner of a restaurant with the plan.
class WhatsAppCard extends StatefulWidget {
  const WhatsAppCard({super.key});

  @override
  State<WhatsAppCard> createState() => _WhatsAppCardState();
}

class _WhatsAppCardState extends State<WhatsAppCard> {
  Map<String, dynamic>? _settings;
  Map<String, dynamic>? _wallet;
  List<Map<String, dynamic>> _moves = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppStateScope.of(context);
    if (!state.enableLiveSync) return;
    try {
      final settings = await state.apiClient.fetchWhatsAppSettings();
      if (settings['plan_active'] == true) {
        _settings = settings;
        final wallet = await state.apiClient.fetchWallet();
        _wallet = wallet.wallet;
        _moves = wallet.moves;
      }
    } on Exception catch (_) {
      // Not the owner, or no plan: the card stays away, as on the website
    }
    if (mounted) setState(() {});
  }

  Future<void> _change(Future<void> Function() work, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    final ok = await savedOrToast(context, work);
    if (!mounted) return;
    if (ok) showAppToast(context, done);
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _test() async {
    final phone = await showCodeDialog(
      context,
      title: 'Send a test message',
      message:
          'Which WhatsApp number? It gets a sample bill. The test uses 1 credit.',
      length: 10,
    );
    if (phone == null || !mounted) return;
    if (phone.length != 10) {
      showAppToast(context, 'Enter the 10 digits of the number', isError: true);
      return;
    }
    final api = AppStateScope.of(context).apiClient;
    await _change(
        () => api.sendWhatsAppTest(phone), 'Test message sent to $phone');
  }

  static String _rupees(Object? v) {
    final n = doubleOrNull(v) ?? 0;
    return '${n < 0 ? '-' : ''}₹${n.abs().toStringAsFixed(2)}';
  }

  void _showMoves() => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Wallet history',
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
          content: SizedBox(
            width: 440,
            child: _moves.isEmpty
                ? const Text('Nothing yet')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (final m in _moves)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text([
                            '${m['type'] ?? ''}'.replaceAll('_', ' '),
                            if ('${m['bill_number'] ?? ''}'.isNotEmpty)
                              'Bill ${m['bill_number']}',
                            if ('${m['customer_phone'] ?? ''}'.isNotEmpty)
                              '${m['customer_phone']}',
                          ].join(' • ')),
                          subtitle: Text([
                            '${m['created_at'] ?? ''}'
                                .replaceFirst('T', ' ')
                                .characters
                                .take(16)
                                .toString(),
                            if ('${m['note'] ?? ''}'.isNotEmpty) '${m['note']}',
                          ].join(' • ')),
                          trailing: Text(
                            '${_rupees(m['amount'])}\n${_rupees(m['balance_after'])}',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = _settings;
    if (s == null) return const SizedBox.shrink();
    final api = AppStateScope.of(context).apiClient;
    final wallet = _wallet;
    final enabled = s['enabled'] == true;
    final reviewReady = s['review_ready'] == true &&
        '${s['google_review_url'] ?? ''}'.isNotEmpty;
    final low = wallet != null &&
        (doubleOrNull(wallet['balance']) ?? 0) <
            (doubleOrNull(wallet['low_balance']) ?? 0);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('💬 WhatsApp E-Bill',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Send bills to customers on WhatsApp'),
              subtitle: Text(s['sender_phone_number'] == null
                  ? 'From the LiveRestro number'
                  : 'From ${s['sender_phone_number']}'),
              value: enabled,
              onChanged: _busy
                  ? null
                  : (v) => _change(() => api.setWhatsAppEnabled(v),
                      v ? 'WhatsApp bills are on' : 'WhatsApp bills are off'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Add a Google review button'),
              subtitle: reviewReady
                  ? null
                  : const Text(
                      'Needs your Google review link and the approval of WhatsApp'),
              value: s['include_review'] == true,
              onChanged: _busy || (!reviewReady && s['include_review'] != true)
                  ? null
                  : (v) => _change(() => api.setWhatsAppReview(v), 'Saved'),
            ),
            if (enabled && s['ebill_ready'] != true)
              Text('${s['not_ready_reason'] ?? ''}',
                  style:
                      const TextStyle(fontSize: 12, color: Color(0xFFB45309))),
            if (wallet != null) ...[
              const SizedBox(height: 6),
              Text(
                'Wallet ${_rupees(wallet['balance'])}'
                '${wallet['messages_left'] == null ? '' : ' • ${wallet['messages_left']} credits left'}'
                ' • 1 e-bill = ${_rupees(wallet['price'])}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (low)
                const Text(
                    'The balance is low. Recharge it on the website, so e-bills keep going out.',
                    style: TextStyle(fontSize: 12, color: Color(0xFFB45309))),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                    onPressed: _busy ? null : _test,
                    child: const Text('Send Test')),
                if (wallet != null)
                  OutlinedButton(
                      onPressed: _showMoves,
                      child: const Text('Wallet History')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
