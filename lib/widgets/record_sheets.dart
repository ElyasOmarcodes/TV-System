import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';

const _durations = <(String, Duration)>[
  ('۱۵ دقیقې', Duration(minutes: 15)),
  ('۳۰ دقیقې', Duration(minutes: 30)),
  ('۱ ساعت', Duration(hours: 1)),
  ('۲ ساعته', Duration(hours: 2)),
  ('۳ ساعته', Duration(hours: 3)),
];

void _webNotice(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text(
        'ثبت یوازې په Windows او Android اپ کې کار کوي؛ براوزر فایل نه شي ساتلی.',
      ),
    ),
  );
}

Widget _sheet(BuildContext context, String title, String? subtitle,
    List<Widget> children) {
  final t = Theme.of(context).textTheme;
  return SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.titleLarge),
          if (subtitle != null) Text(subtitle, style: t.bodySmall),
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    ),
  );
}

/// Record the channel from now, for a chosen length.
Future<void> showRecordSheet(
  BuildContext context,
  AppState state,
  Channel c,
) async {
  if (!state.canRecord) return _webNotice(context);
  final d = await showModalBottomSheet<Duration>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => _sheet(
      ctx,
      'اوس ثبت کړئ',
      '${c.name} — په شالید کې ثبتېږي، تاسو بل چینل هم کتلی شئ.',
      [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, dur) in _durations)
              ActionChip(
                avatar: const Icon(Icons.fiber_manual_record_rounded,
                    color: Color(0xFFD64545), size: 16),
                label: Text(label),
                onPressed: () => Navigator.pop(ctx, dur),
              ),
          ],
        ),
      ],
    ),
  );
  if (d == null) return;
  final r = await state.recordNow(c, d);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        r?.status == RecordingStatus.recording
            ? 'ثبت پیل شو: ${c.name}'
            : 'ثبت پیل نه شو',
      ),
    ),
  );
}

/// Schedule a recording (e.g. a news programme) for a later time.
Future<void> showScheduleSheet(
  BuildContext context,
  AppState state,
  Channel c,
) async {
  if (!state.canRecord) return _webNotice(context);
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    initialDate: now,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: now.add(const Duration(days: 30)),
    helpText: 'د ثبت ورځ',
  );
  if (date == null || !context.mounted) return;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(now.add(const Duration(minutes: 5))),
    helpText: 'د پیل وخت',
  );
  if (time == null || !context.mounted) return;
  final start =
      DateTime(date.year, date.month, date.day, time.hour, time.minute);
  if (!start.isAfter(now)) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('راتلونکی وخت وټاکئ')),
    );
    return;
  }
  final d = await showModalBottomSheet<Duration>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => _sheet(
      ctx,
      'څومره وخت؟',
      null,
      [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (label, dur) in _durations)
              ActionChip(
                label: Text(label),
                onPressed: () => Navigator.pop(ctx, dur),
              ),
          ],
        ),
      ],
    ),
  );
  if (d == null || !context.mounted) return;
  state.schedule(c, start, d);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        'مهالوېش جوړ شو. اپ باید په هغه وخت کې خلاص وي.',
      ),
    ),
  );
}

/// Stop playback after a while.
Future<void> showSleepSheet(BuildContext context, AppState state) async {
  final d = await showModalBottomSheet<Duration?>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => _sheet(
      ctx,
      'د خوب وخت',
      'خپرونه به په ټاکلي وخت ودرېږي.',
      [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in [15, 30, 45, 60, 90])
              ActionChip(
                label: Text('$m دقیقې'),
                onPressed: () => Navigator.pop(ctx, Duration(minutes: m)),
              ),
            if (state.sleepAt != null)
              ActionChip(
                avatar: const Icon(Icons.close_rounded, size: 16),
                label: const Text('لغوه'),
                onPressed: () => Navigator.pop(ctx, Duration.zero),
              ),
          ],
        ),
      ],
    ),
  );
  if (d == null) return;
  if (d == Duration.zero) {
    state.cancelSleep();
  } else {
    state.setSleep(d);
  }
}
