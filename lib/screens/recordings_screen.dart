import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../platform/files.dart' as files;
import '../theme.dart';
import '../widgets/ui.dart';

String _two(int n) => n.toString().padLeft(2, '0');

String formatWhen(DateTime d) =>
    '${d.year}/${_two(d.month)}/${_two(d.day)}  ${_two(d.hour)}:${_two(d.minute)}';

String formatLength(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60;
  return h > 0 ? '$h:${_two(m)} ساعته' : '${d.inMinutes} دقیقې';
}

class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({
    super.key,
    required this.state,
    required this.onOpenPlayer,
  });

  final AppState state;
  final VoidCallback onOpenPlayer;

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  String? _dir;

  @override
  void initState() {
    super.initState();
    files.recordingsDir().then((d) {
      if (mounted) setState(() => _dir = d);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final state = widget.state;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final p = box.maxWidth < 600 ? 14.0 : 24.0;
          final active = state.recordings
              .where((r) => r.status == RecordingStatus.recording)
              .toList();
          final scheduled = state.recordings
              .where((r) => r.status == RecordingStatus.scheduled)
              .toList()
            ..sort((a, b) => a.start.compareTo(b.start));
          final done = state.recordings
              .where((r) =>
                  r.status == RecordingStatus.done ||
                  r.status == RecordingStatus.failed)
              .toList();
          return ListView(
            padding: EdgeInsets.fromLTRB(p, 20, p, 110),
            children: [
              Text('ثبتونه', style: t.headlineSmall),
              Text(
                'ژوندۍ خپرونې ثبت کړئ، یا یې د وروسته لپاره مهالوېش کړئ',
                style: t.bodySmall,
              ),
              const SizedBox(height: 16),
              if (!state.canRecord)
                Panel(
                  color: AppColors.pastel(1, isDark(context)),
                  child: Text(
                    'ثبت یوازې په Windows او Android اپ کې کار کوي. په براوزر '
                    'کې فایل نه شي ساتل کېدای.',
                    style: t.bodyMedium,
                  ),
                )
              else if (state.recordings.isEmpty)
                const EmptyState(
                  icon: Icons.fiber_manual_record_outlined,
                  title: 'تر اوسه هېڅ ثبت نشته',
                  message: 'یو چینل پرانیزئ او «ثبت» یا «مهالوېش» ووهئ',
                ),
              if (active.isNotEmpty) ...[
                Text('اوس ثبتېږي', style: t.titleLarge),
                const SizedBox(height: 8),
                for (final r in active) _tile(context, r),
                const SizedBox(height: 16),
              ],
              if (scheduled.isNotEmpty) ...[
                Text('مهالوېش شوي', style: t.titleLarge),
                const SizedBox(height: 8),
                for (final r in scheduled) _tile(context, r),
                const SizedBox(height: 16),
              ],
              if (done.isNotEmpty) ...[
                Text('ثبت شوي', style: t.titleLarge),
                const SizedBox(height: 8),
                for (final r in done) _tile(context, r),
              ],
              if (_dir != null) ...[
                const SizedBox(height: 16),
                SelectableText('فولډر: $_dir', style: t.bodySmall),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _tile(BuildContext context, Recording r) {
    final state = widget.state;
    final t = Theme.of(context).textTheme;
    final c = state.byId(r.channelId);
    final (label, color) = switch (r.status) {
      RecordingStatus.recording => ('ثبتېږي', const Color(0xFFD64545)),
      RecordingStatus.scheduled => ('مهالوېش', AppColors.pastelInks[3]),
      RecordingStatus.done => ('بشپړ', AppColors.pastelInks[2]),
      RecordingStatus.failed => ('ناکام', AppColors.muted),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Panel(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            if (c != null)
              ChannelLogo(c, size: 46)
            else
              const Icon(Icons.movie_rounded, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          r.channelName,
                          style: t.titleMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            color: color,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${formatWhen(r.start)} · ${formatLength(r.duration)}',
                    style: t.bodySmall,
                  ),
                ],
              ),
            ),
            if (r.status == RecordingStatus.done)
              IconButton.filled(
                tooltip: 'وګورئ',
                onPressed: () {
                  state.playRecording(r);
                  widget.onOpenPlayer();
                },
                icon: const Icon(Icons.play_arrow_rounded),
              ),
            if (r.status == RecordingStatus.recording)
              IconButton(
                tooltip: 'ودروئ',
                onPressed: () => state.stopRecording(r),
                icon: const Icon(Icons.stop_circle_rounded,
                    color: Color(0xFFD64545)),
              ),
            IconButton(
              tooltip: r.status == RecordingStatus.scheduled ? 'لغوه' : 'ړنګ',
              onPressed: () => _confirmDelete(context, r),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Recording r) async {
    if (r.status == RecordingStatus.scheduled) {
      return widget.state.removeRecording(r);
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('ثبت ړنګ شي؟'),
        content: Text('${r.channelName} — فایل به هم ړنګ شي.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('نه'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('ړنګ یې کړئ'),
          ),
        ],
      ),
    );
    if (ok == true) await widget.state.removeRecording(r);
  }
}
