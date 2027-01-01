import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/state/app_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_toast.dart';

/// Full-page LiveRestro-themed form for creating a Banquet / Event booking
/// (replaces the modal dialog), or for changing [booking].
class NewBanquetBookingPage extends StatefulWidget {
  const NewBanquetBookingPage({super.key, this.initialDate, this.booking});

  final DateTime? initialDate;

  /// The booking to change, as the server sends it.
  final Map<String, dynamic>? booking;

  @override
  State<NewBanquetBookingPage> createState() => _NewBanquetBookingPageState();
}

class _NewBanquetBookingPageState extends State<NewBanquetBookingPage> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _hallCtrl = TextEditingController(text: 'Grand Banquet Hall');
  final _guestsCtrl = TextEditingController(text: '100');
  final _pkgCtrl = TextEditingController(text: '45000');
  final _advCtrl = TextEditingController(text: '10000');
  final _titleCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  late DateTime _eventDate;
  var _eventTime = const TimeOfDay(hour: 12, minute: 0);
  bool _saving = false;

  static const _hallPresets = [
    'Grand Banquet Hall',
    'Royal Lawn',
    'Crystal Hall',
    'Rooftop Lounge',
  ];

  @override
  void initState() {
    super.initState();
    final b = widget.booking;
    final d = DateTime.tryParse('${b?['event_date']}'.split(RegExp('[T ]')).first) ??
        widget.initialDate ??
        DateTime.now();
    _eventDate = DateTime(d.year, d.month, d.day);
    if (b != null) {
      final time = '${b['event_time']}'.split(':').map(int.tryParse).toList();
      _eventTime = TimeOfDay(
        hour: time.first ?? 12,
        minute: time.length > 1 ? time[1] ?? 0 : 0,
      );
      _nameCtrl.text = '${b['guest_name'] ?? ''}';
      _phoneCtrl.text = '${b['guest_phone'] ?? ''}';
      _emailCtrl.text = '${b['guest_email'] ?? ''}';
      _titleCtrl.text = '${b['event_title'] ?? ''}';
      _hallCtrl.text = '${b['location_address'] ?? ''}';
      _guestsCtrl.text = '${b['party_size'] ?? 0}';
      _noteCtrl.text = '${b['notes'] ?? ''}';
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _hallCtrl.dispose();
    _guestsCtrl.dispose();
    _pkgCtrl.dispose();
    _advCtrl.dispose();
    _titleCtrl.dispose();
    _emailCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _isoDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _pickTime() async {
    final picked =
        await showTimePicker(context: context, initialTime: _eventTime);
    if (picked != null && mounted) setState(() => _eventTime = picked);
  }

  Future<void> _pickDate() async {
    final first = DateTime.now().subtract(const Duration(days: 30));
    final last = DateTime.now().add(const Duration(days: 730));
    final picked = await showDatePicker(
      context: context,
      initialDate: _eventDate,
      firstDate: _eventDate.isBefore(first) ? _eventDate : first,
      lastDate: _eventDate.isAfter(last) ? _eventDate : last,
    );
    if (picked != null && mounted) {
      setState(() => _eventDate = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final time =
        '${_eventTime.hour.toString().padLeft(2, '0')}:${_eventTime.minute.toString().padLeft(2, '0')}:00';
    final booking = widget.booking;
    if (booking != null) {
      final saved = await savedOrToast(
        context,
        () => AppStateScope.of(context)
            .apiClient
            .updateBanquet('${booking['id']}', {
          'event_date': _isoDate(_eventDate),
          'event_time': time,
          'guest_name': _nameCtrl.text.trim(),
          'guest_phone': _phoneCtrl.text.trim(),
          'guest_email': _emailCtrl.text.trim(),
          'party_size': int.tryParse(_guestsCtrl.text.trim()) ?? 0,
          'event_title': _titleCtrl.text.trim(),
          'location_address': _hallCtrl.text.trim(),
          'notes': _noteCtrl.text.trim(),
        }),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      if (!saved) return;
      showAppToast(context, 'Booking updated');
      Navigator.of(context).pop(true);
      return;
    }
    try {
      final advanceProblem =
          await AppStateScope.of(context).createBanquetAdmin(
        customerName: _nameCtrl.text.trim(),
        phone: _phoneCtrl.text.trim(),
        eventDate: _isoDate(_eventDate),
        eventTime: time,
        eventTitle: _titleCtrl.text.trim(),
        email: _emailCtrl.text.trim(),
        notes: _noteCtrl.text.trim(),
        hallName: _hallCtrl.text.trim().isEmpty
            ? 'Grand Banquet Hall'
            : _hallCtrl.text.trim(),
        guestCount: int.tryParse(_guestsCtrl.text.trim()) ?? 50,
        packageAmount: double.tryParse(_pkgCtrl.text.trim()) ?? 0,
        advancePaid: double.tryParse(_advCtrl.text.trim()) ?? 0,
      );
      if (!mounted) return;
      if (advanceProblem == null) {
        showAppToast(context, 'Banquet booking saved');
      } else {
        showAppToast(
          context,
          'Booking saved, but not its advance: $advanceProblem',
          isError: true,
          duration: const Duration(milliseconds: 4500),
        );
      }
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        showAppToast(
          context,
          'Failed to save booking: ${AppState.errorText(e)}',
          isError: true,
          duration: const Duration(milliseconds: 4500),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pkg = double.tryParse(_pkgCtrl.text.trim()) ?? 0;
    final adv = double.tryParse(_advCtrl.text.trim()) ?? 0;
    final balance = (pkg - adv).clamp(0.0, double.infinity);
    final editing = widget.booking != null;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Text(editing ? 'Edit Banquet Booking' : 'New Banquet Booking'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.person_outline,
                            color: AppTheme.brandPlum, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Host & Event Details',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Host / Customer Name *',
                        prefixIcon: Icon(Icons.badge_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter host or customer name'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      maxLength: 10,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(10),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Mobile Number',
                        counterText: '',
                        prefixIcon: Icon(Icons.phone_outlined),
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v ?? '').trim().length != 10 &&
                              v != widget.booking?['guest_phone']
                          ? 'Enter a 10-digit mobile number'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email (optional)',
                        prefixIcon: Icon(Icons.mail_outline),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _titleCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: editing ? 'Event *' : 'Event (optional)',
                        hintText: 'e.g. Wedding, Birthday',
                        prefixIcon: const Icon(Icons.celebration_outlined),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (v) => editing && (v ?? '').trim().isEmpty
                          ? 'Enter the event'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(8),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Event Date',
                          prefixIcon: Icon(Icons.calendar_today_outlined),
                          suffixIcon: Icon(Icons.edit_calendar_outlined),
                          border: OutlineInputBorder(),
                        ),
                        child: Text(
                          _isoDate(_eventDate),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: _pickTime,
                      borderRadius: BorderRadius.circular(8),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Event Time',
                          prefixIcon: Icon(Icons.schedule_outlined),
                          border: OutlineInputBorder(),
                        ),
                        child: Text(
                          _eventTime.format(context),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _noteCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.villa_outlined,
                            color: AppTheme.primaryOrange, size: 20),
                        SizedBox(width: 8),
                        Text(
                          'Venue & Package',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: _hallPresets
                          .map(
                            (hall) => ChoiceChip(
                              label: Text(hall),
                              selected: _hallCtrl.text.trim() == hall,
                              onSelected: (_) =>
                                  setState(() => _hallCtrl.text = hall),
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _hallCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Hall / Venue Name *',
                        border: OutlineInputBorder(),
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Enter hall name'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _guestsCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Expected Guests',
                              prefixIcon: Icon(Icons.groups_outlined),
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        // The payments of a saved booking were worked out from its amount
                        if (!editing) ...[
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextFormField(
                                controller: _pkgCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                onChanged: (_) => setState(() {}),
                                decoration: const InputDecoration(
                                  labelText: 'Package Amount (₹)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (!editing) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _advCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(
                          labelText: 'Advance Paid (₹)',
                          prefixIcon: Icon(Icons.payments_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppTheme.mintBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                              color: AppTheme.mintAccent.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Estimated Balance Due',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF065F46),
                              ),
                            ),
                            Text(
                              '₹${balance.toStringAsFixed(0)}',
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF047857),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.brandPlum,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_circle_outline),
                    label: Text(_saving
                        ? 'Saving...'
                        : editing
                            ? 'Save Changes'
                            : 'Confirm Booking'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
