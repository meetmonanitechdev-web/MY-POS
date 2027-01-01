import 'package:flutter/material.dart';
import '../../core/data/mock_data.dart';
import '../../core/state/app_state.dart';
import '../../core/widgets/app_toast.dart';

/// When the server makes backups by itself. True when it was changed.
Future<bool> showBackupSchedule(
  BuildContext context,
  Map<String, dynamic> schedule,
) async {
  bool on(String key) => schedule[key] == true || intOrNull(schedule[key]) == 1;
  // The server writes 02:00:00 and true or 1
  final s = <String, dynamic>{
    for (final k in const ['daily', 'weekly', 'monthly']) ...{
      '${k}_enabled': on('${k}_enabled'),
      '${k}_time': '${schedule['${k}_time'] ?? '02:00:00'}',
    },
    // 7 is another word for Sunday
    'weekly_day': (intOrNull(schedule['weekly_day']) ?? 1) % 7,
    'monthly_day': (intOrNull(schedule['monthly_day']) ?? 1).clamp(1, 28),
    'max_backups_to_keep': intOrNull(schedule['max_backups_to_keep']) ?? 30,
    'auto_cleanup_enabled': on('auto_cleanup_enabled'),
  };
  const days = [
    'Sunday', 'Monday', 'Tuesday', 'Wednesday', //
    'Thursday', 'Friday', 'Saturday',
  ];
  final keep = TextEditingController(text: '${s['max_backups_to_keep']}');
  var busy = false;

  final changed = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setD) {
      Widget part(String key, String title, {Widget? day}) {
        final time = '${s['${key}_time']}'.split(':');
        return Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(title,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              value: s['${key}_enabled'] as bool,
              onChanged: (v) => setD(() => s['${key}_enabled'] = v),
            ),
            if (s['${key}_enabled'] == true)
              Row(
                children: [
                  if (day != null) ...[
                    Expanded(child: day),
                    const SizedBox(width: 8),
                  ],
                  OutlinedButton.icon(
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay(
                          hour: int.tryParse(time.first) ?? 2,
                          minute:
                              time.length > 1 ? int.tryParse(time[1]) ?? 0 : 0,
                        ),
                      );
                      if (t == null) return;
                      setD(() => s['${key}_time'] =
                          '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}:00');
                    },
                    icon: const Icon(Icons.schedule, size: 16),
                    label: Text(time.take(2).join(':')),
                  ),
                ],
              ),
          ],
        );
      }

      Widget pick(String key, Map<int, String> choices) =>
          DropdownButtonFormField<int>(
            initialValue: s[key] as int,
            isExpanded: true,
            decoration: const InputDecoration(
                border: OutlineInputBorder(), isDense: true),
            items: [
              for (final c in choices.entries)
                DropdownMenuItem(value: c.key, child: Text(c.value)),
            ],
            onChanged: (v) => s[key] = v,
          );

      return AlertDialog(
        title: const Text('Backup Schedule',
            style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                part('daily', 'Every day'),
                part('weekly', 'Every week',
                    day: pick('weekly_day', days.asMap())),
                part('monthly', 'Every month',
                    day: pick('monthly_day',
                        {for (var d = 1; d <= 28; d++) d: 'Day $d'})),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Delete old backups by itself'),
                  value: s['auto_cleanup_enabled'] as bool,
                  onChanged: (v) =>
                      setD(() => s['auto_cleanup_enabled'] = v),
                ),
                TextField(
                  controller: keep,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Backups to keep',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    final n = int.tryParse(keep.text.trim()) ?? 0;
                    if (n < 1) {
                      showAppToast(ctx, 'Keep at least 1 backup',
                          isError: true);
                      return;
                    }
                    s['max_backups_to_keep'] = n;
                    setD(() => busy = true);
                    final ok = await savedOrToast(
                        ctx,
                        () => AppStateScope.of(context)
                            .apiClient
                            .saveBackupSchedule(s));
                    if (!ctx.mounted) return;
                    if (ok) return Navigator.pop(ctx, true);
                    setD(() => busy = false);
                  },
            child: const Text('Save'),
          ),
        ],
      );
    }),
  );
  return changed ?? false;
}
