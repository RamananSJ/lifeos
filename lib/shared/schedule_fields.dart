import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/models.dart';
import '../core/recurrence.dart';
import '../core/reminders.dart';
import 'widgets.dart';

class RemindersField extends StatelessWidget {
  const RemindersField({super.key, required this.specs, required this.onChanged, required this.hasDate, required this.hasTime});
  final List<Json> specs;
  final ValueChanged<List<Json>> onChanged;
  final bool hasDate, hasTime;

  Future<void> _add(BuildContext context) async {
    final options = <Object, String>{
      if (hasTime) ...{ReminderSpec.mins(0): 'At the time', ReminderSpec.mins(15): '15 minutes before', ReminderSpec.mins(60): '1 hour before'},
      if (hasDate) ...{
        ReminderSpec.days(0): 'On the day, 9:00 AM', ReminderSpec.days(1): '1 day before, 9:00 AM',
        ReminderSpec.days(3): '3 days before, 9:00 AM', ReminderSpec.days(7): '1 week before, 9:00 AM',
        'days': 'Another number of days before',
      },
      'exact': 'At an exact date and time',
    };
    final pick = await choose<Object>(context, 'Remind me', options);
    if (pick == null || !context.mounted) return;
    if (pick is Json) return onChanged([...specs, pick]);
    if (pick == 'exact') {
      final day = await pickDay(context, null);
      if (day == null || !context.mounted) return;
      final m = await pickMinute(context, null);
      if (m == null) return;
      final at = DateTime(day.year, day.month, day.day, 0, m);
      if (!at.isAfter(DateTime.now())) return toast('Choose a time in the future.');
      return onChanged([...specs, ReminderSpec.exact(at)]);
    }
    final n = int.tryParse(await askText(context, 'Days before', label: 'Number of days') ?? '');
    if (n == null || n < 0 || n > 365 || !context.mounted) return;
    final m = await pickMinute(context, 540);
    if (m != null) onChanged([...specs, ReminderSpec.days(n, m)]);
  }

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
    for (final (i, s) in specs.indexed)
      InputChip(
        avatar: const Icon(Icons.notifications_outlined, size: 18), label: Text(ReminderSpec.label(s)),
        onDeleted: () => onChanged([...specs]..removeAt(i)),
      ),
    ActionChip(avatar: const Icon(Icons.add_alert_outlined, size: 18), label: const Text('Reminder'), onPressed: () => _add(context)),
  ]);
}

/// Shows the repeat rule and opens an editor for it.
class RepeatField extends StatelessWidget {
  const RepeatField({super.key, required this.rule, required this.start, required this.onChanged, this.allowAfter = false});
  final Rule? rule;
  final DateTime start;
  final ValueChanged<Rule?> onChanged;

  /// Tasks can repeat a set time after they are done; payments cannot.
  final bool allowAfter;

  @override
  Widget build(BuildContext context) => FieldTile(
    icon: Icons.repeat, label: rule == null ? 'Does not repeat' : 'Repeats', value: rule?.label,
    onClear: () => onChanged(null),
    onTap: () async {
      final r = await showDialog<Rule>(context: context, builder: (_) => _RuleDialog(rule, start, allowAfter));
      if (r != null) onChanged(r);
    },
  );
}

class _RuleDialog extends StatefulWidget {
  const _RuleDialog(this.rule, this.start, this.allowAfter);
  final Rule? rule;
  final DateTime start;
  final bool allowAfter;
  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late Freq _freq = widget.rule?.freq ?? Freq.monthly;
  late final _interval = TextEditingController(text: '${widget.rule?.interval ?? 1}');
  late final _count = TextEditingController(text: '${widget.rule?.count ?? 12}');
  late Set<int> _days = {...?widget.rule?.weekdays};
  late bool _byWeekday = widget.rule?.byWeekday ?? false;
  late bool _after = widget.rule?.afterCompletion ?? false;
  late DateTime? _until = widget.rule?.until;
  late String _end = widget.rule?.until != null ? 'until' : widget.rule?.count != null ? 'count' : 'never';

  Rule? get _rule {
    final n = int.tryParse(_interval.text), count = int.tryParse(_count.text);
    if (n == null || n < 1 || n > 365) return null;
    if (!_after && _end == 'count' && (count == null || count < 1)) return null;
    if (_end == 'until' && _until == null) return null;
    return Rule(
      freq: _freq, start: widget.rule?.start ?? widget.start, interval: n,
      weekdays: _freq == Freq.weekly && !_after ? (_days.toList()..sort()) : const [],
      byWeekday: _freq == Freq.monthly && !_after && _byWeekday, afterCompletion: _after,
      until: _end == 'until' ? _until : null, count: !_after && _end == 'count' ? count : null,
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Repeat'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(
              width: 88,
              child: TextField(
                controller: _interval, keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Every'), onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<Freq>(
                initialValue: _freq,
                items: const [
                  DropdownMenuItem(value: Freq.daily, child: Text('day(s)')),
                  DropdownMenuItem(value: Freq.weekly, child: Text('week(s)')),
                  DropdownMenuItem(value: Freq.monthly, child: Text('month(s)')),
                  DropdownMenuItem(value: Freq.yearly, child: Text('year(s)')),
                ],
                onChanged: (v) => setState(() => _freq = v!),
              ),
            ),
          ]),
          if (widget.allowAfter)
            SwitchListTile(
              contentPadding: EdgeInsets.zero, value: _after, onChanged: (v) => setState(() => _after = v),
              title: const Text('Count from when I finish it'),
            ),
          if (_freq == Freq.weekly && !_after)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final (i, d) in const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].indexed)
                  FilterChip(
                    label: Text(d), selected: _days.contains(i + 1),
                    onSelected: (on) => setState(() => _days = on ? {..._days, i + 1} : ({..._days}..remove(i + 1))),
                  ),
              ]),
            ),
          if (_freq == Freq.monthly && !_after)
            SwitchListTile(
              contentPadding: EdgeInsets.zero, value: _byWeekday, onChanged: (v) => setState(() => _byWeekday = v),
              title: const Text('Same weekday each month'), subtitle: const Text('Such as the first Monday'),
            ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _after && _end == 'count' ? 'never' : _end,
            decoration: const InputDecoration(labelText: 'Ends'),
            items: [
              const DropdownMenuItem(value: 'never', child: Text('Never')),
              const DropdownMenuItem(value: 'until', child: Text('On a date')),
              if (!_after) const DropdownMenuItem(value: 'count', child: Text('After a number of times')),
            ],
            onChanged: (v) => setState(() => _end = v!),
          ),
          const SizedBox(height: 12),
          if (_end == 'until')
            FieldTile(
              icon: Icons.event_outlined, label: 'End date', value: _until == null ? null : dayLabel(_until!, DateTime.now()),
              onTap: () async {
                final d = await pickDay(context, _until);
                if (d != null) setState(() => _until = d);
              },
            ),
          if (_end == 'count' && !_after)
            TextField(
              controller: _count, keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Times'), onChanged: (_) => setState(() {}),
            ),
          Padding(padding: const EdgeInsets.only(top: 12), child: Text(_rule?.label ?? 'Fill in the fields above.')),
        ]),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      FilledButton(onPressed: _rule == null ? null : () => Navigator.pop(context, _rule), child: const Text('Set repeat')),
    ],
  );
}
