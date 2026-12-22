import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../captions/session.dart';
import '../captions/types.dart';
import 'listenable.dart';
import 'theme.dart';
import 'widgets.dart';

/// The running text of one caption session, newest line at the bottom.
///
/// Only this widget rebuilds when words arrive (a few times a second at
/// most); the player and the rest of the screen do not.
class CaptionView extends StatelessWidget {
  const CaptionView(this.session, {super.key, this.compact = false});

  final CaptionSession session;

  /// Smaller text, for the four-pane monitor.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final size = AppScope.of(context).settings.captionSize;
    return RepaintBoundary(
      child: ValueListenableBuilder<double>(
        valueListenable: size,
        builder: (context, fontSize, _) => ListenableBuilder(
          listenable: ObservableListenable(session),
          builder: (context, _) => _Lines(session, compact ? fontSize * 0.82 : fontSize),
        ),
      ),
    );
  }
}

class _Lines extends StatelessWidget {
  const _Lines(this.session, this.fontSize);

  final CaptionSession session;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final c = session.captions;
    final scheme = Theme.of(context).colorScheme;
    final lines = c.lines;
    final hasLive = c.open.isNotEmpty || c.interim.isNotEmpty || c.pending > 0;
    if (lines.isEmpty && !hasLive) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            _emptyText(session),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    final count = lines.length + (hasLive ? 1 : 0);
    return SelectionArea(
      child: ListView.builder(
        reverse: true, // newest at the bottom, stays in view
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        itemCount: count,
        itemBuilder: (context, i) {
          if (hasLive && i == 0) return _LiveLine(session, fontSize);
          final line = lines[lines.length - 1 - (i - (hasLive ? 1 : 0))];
          return _Line(line, fontSize);
        },
      ),
    );
  }

  static String _emptyText(CaptionSession s) => switch (s.state) {
        SessionState.error => s.message ?? 'ستونزه',
        SessionState.starting => 'د چینل غږ پرانیستل کېږي…',
        SessionState.reconnecting => s.message ?? 'بیا نښلول کېږي…',
        _ => s.scene == AudioScene.music ? '♪ موسیقي روانه ده' : 'اورېدل کېږي… متن به دلته راشي',
      };
}

class _Line extends StatelessWidget {
  const _Line(this.line, this.fontSize);

  final CaptionLine line;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    if (line.kind != LineKind.speech) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(
          line.text,
          textAlign: TextAlign.center,
          style: theme.textTheme.labelMedium?.copyWith(color: muted, fontStyle: FontStyle.italic),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(
            text: '${clock(line.at)}  ',
            style: TextStyle(fontSize: fontSize * 0.55, color: muted, fontFamily: 'Manrope'),
          ),
          if (line.phone)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Icon(Icons.phone_in_talk_rounded, size: fontSize * 0.8, color: AppColors.warn),
              ),
            ),
          TextSpan(text: line.text),
        ]),
        style: TextStyle(fontSize: fontSize, height: 1.55, color: theme.colorScheme.onSurface),
      ),
    );
  }
}

/// The line being spoken now: finished words, then the guess in progress.
class _LiveLine extends StatelessWidget {
  const _LiveLine(this.session, this.fontSize);

  final CaptionSession session;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final c = session.captions;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Text.rich(
        TextSpan(children: [
          if (c.open.isNotEmpty) TextSpan(text: '${c.open} '),
          if (c.interim.isNotEmpty)
            TextSpan(text: c.interimShown, style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.55))),
          if (c.pending > 0 && c.interim.isEmpty)
            TextSpan(text: ' …', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800)),
        ]),
        style: TextStyle(fontSize: fontSize, height: 1.55, color: scheme.onSurface, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Name, state, what is heard, delay, and actions for one session.
class CaptionHeader extends StatelessWidget {
  const CaptionHeader(this.session, {super.key, this.onListen, this.onClose, this.listening = false});

  final CaptionSession session;
  final VoidCallback? onListen;
  final VoidCallback? onClose;

  /// This channel is the one being heard.
  final bool listening;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: ObservableListenable(session),
      builder: (context, _) {
        final lat = session.captions.latency;
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 4, 4),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(session.target.name,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                const SizedBox(height: 2),
                Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  StateChip(session.state),
                  SceneIcon(session.scene),
                  LevelBar(session.level),
                  if (lat != null)
                    Tooltip(
                      message: 'له خبرو تر متن پورې ځنډ',
                      child: Text('ځنډ ${seconds(lat)}', style: theme.textTheme.labelSmall),
                    ),
                  Text(session.engineLabel, style: theme.textTheme.labelSmall),
                ]),
              ]),
            ),
            if (onListen != null)
              IconButton(
                tooltip: listening ? 'همدا اورېدل کېږي' : 'دا واورئ',
                isSelected: listening,
                icon: const Icon(Icons.volume_off_rounded),
                selectedIcon: const Icon(Icons.volume_up_rounded),
                onPressed: onListen,
              ),
            _Menu(session),
            if (onClose != null)
              IconButton(tooltip: 'بند یې کړئ', icon: const Icon(Icons.close_rounded), onPressed: onClose),
          ]),
        );
      },
    );
  }
}

class _Menu extends StatelessWidget {
  const _Menu(this.session);

  final CaptionSession session;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'نور',
      icon: const Icon(Icons.more_vert_rounded),
      onSelected: (v) async {
        switch (v) {
          case 'copy':
            final text = session.captions.lines
                .map((l) => '[${clock(l.at)}] ${l.text}')
                .join('\n');
            await Clipboard.setData(ClipboardData(text: text));
            if (context.mounted) toast(context, 'متن کاپي شو');
          case 'file':
            final p = session.transcriptPath;
            toast(context, p == null ? 'تر اوسه فایل نشته' : 'متن دلته ساتل کېږي: $p');
          case 'clear':
            session.captions.clear();
            session.notify();
          case 'log':
            await showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                title: const Text('د انجن پیغامونه'),
                content: SizedBox(
                  width: 520,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      session.debug.join('\n'),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontFamily: 'Manrope', fontSize: 12),
                    ),
                  ),
                ),
              ),
            );
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'copy', child: Text('ټول متن کاپي کړئ')),
        PopupMenuItem(value: 'file', child: Text('د متن فایل چېرې دی؟')),
        PopupMenuItem(value: 'clear', child: Text('متن پاک کړئ')),
        PopupMenuItem(value: 'log', child: Text('د انجن پیغامونه')),
      ],
    );
  }
}
