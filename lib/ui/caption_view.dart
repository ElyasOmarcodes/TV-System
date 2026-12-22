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
/// Only this widget rebuilds when words arrive; the player and the rest
/// of the screen do not, and the level meter has its own notifier.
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
          builder: (context, _) => _Lines(session, compact ? fontSize * 0.84 : fontSize),
        ),
      ),
    );
  }
}

class _Lines extends StatefulWidget {
  const _Lines(this.session, this.fontSize);

  final CaptionSession session;
  final double fontSize;

  @override
  State<_Lines> createState() => _LinesState();
}

class _LinesState extends State<_Lines> {
  final _scroll = ScrollController();
  bool _away = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final away = _scroll.hasClients && _scroll.offset > 60;
      if (away != _away) setState(() => _away = away);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final c = session.captions;
    final scheme = Theme.of(context).colorScheme;
    final lines = c.lines;
    final hasLive = c.open.isNotEmpty || c.interim.isNotEmpty || c.pending > 0;
    if (lines.isEmpty && !hasLive) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (session.state == SessionState.starting || session.state == SessionState.reconnecting)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
              ),
            Text(
              _emptyText(session),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ]),
        ),
      );
    }
    final count = lines.length + (hasLive ? 1 : 0);
    final now = DateTime.now();
    return Stack(children: [
      SelectionArea(
        child: ListView.builder(
          controller: _scroll,
          reverse: true, // newest at the bottom, stays in view
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          itemCount: count,
          itemBuilder: (context, i) {
            if (hasLive && i == 0) return _LiveLine(session, widget.fontSize);
            final line = lines[lines.length - 1 - (i - (hasLive ? 1 : 0))];
            return _Line(line, widget.fontSize,
                key: ValueKey(line.id), fresh: now.difference(line.at) < const Duration(seconds: 20) && i <= 2);
          },
        ),
      ),
      PositionedDirectional(
        bottom: 12,
        end: 12,
        child: AnimatedScale(
          scale: _away ? 1 : 0,
          duration: Motion.medium,
          curve: Motion.enter,
          child: FloatingActionButton.small(
            heroTag: null,
            tooltip: 'وروستۍ کرښه',
            elevation: 1,
            onPressed: () => _scroll.animateTo(0, duration: Motion.slow, curve: Motion.enter),
            child: const Icon(Icons.arrow_downward_rounded),
          ),
        ),
      ),
    ]);
  }

  static String _emptyText(CaptionSession s) => switch (s.state) {
        SessionState.error => s.message ?? 'ستونزه',
        SessionState.starting => 'د چینل غږ پرانیستل کېږي…',
        SessionState.reconnecting => s.message ?? 'بیا نښلول کېږي…',
        _ => s.scene == AudioScene.music ? '♪ موسیقي روانه ده' : 'اورېدل کېږي… متن به دلته راشي',
      };
}

class _Line extends StatelessWidget {
  const _Line(this.line, this.fontSize, {super.key, this.fresh = false});

  final CaptionLine line;
  final double fontSize;

  /// Just arrived: it fades in.
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    Widget body;
    if (line.kind != LineKind.speech) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            decoration: BoxDecoration(color: Palette.of(context).sunken, borderRadius: BorderRadius.circular(99)),
            child: Text(line.text, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
          ),
        ),
      );
    } else {
      final checking = line.state == TextState.checking;
      final revised = line.state == TextState.verified && line.liveText != null;
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: fontSize * 2.9,
            child: Padding(
              padding: EdgeInsets.only(top: fontSize * 0.42),
              child: Row(children: [
                Text(hourMinute(line.at),
                    style: TextStyle(fontSize: fontSize * 0.55, color: Palette.of(context).faint, fontFamily: 'Manrope')),
                const SizedBox(width: 5),
                _Mark(line, size: fontSize * 0.62),
              ]),
            ),
          ),
          Expanded(
            child: AnimatedOpacity(
              opacity: checking ? 0.78 : 1,
              duration: Motion.medium,
              // A corrected line lights up softly once (no overlapping
              // cross-fade of the old and new words).
              child: TweenAnimationBuilder<double>(
                key: ValueKey(line.text),
                tween: Tween(begin: revised ? 1.0 : 0.0, end: 0.0),
                duration: const Duration(milliseconds: 1800),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.ok.withValues(alpha: 0.16 * t),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: child,
                ),
                child: Text.rich(
                  TextSpan(children: [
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
                  style: TextStyle(fontSize: fontSize, height: 1.6, color: theme.colorScheme.onSurface),
                ),
              ),
            ),
          ),
        ]),
      );
    }
    return FadeSlideIn(offset: 8, enabled: fresh, child: body);
  }
}

/// Being checked (a small ring), or checked by a stronger model (a tick;
/// its tooltip shows the model and the first text when it changed).
class _Mark extends StatelessWidget {
  const _Mark(this.line, {required this.size});

  final CaptionLine line;
  final double size;

  @override
  Widget build(BuildContext context) {
    final child = switch (line.state) {
      TextState.checking => Tooltip(
          key: const ValueKey('c'),
          message: 'د قوي موډل له خوا څېړل کېږي',
          child: Container(
            width: size * 0.72,
            height: size * 0.72,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: AppColors.checking, width: 1.6),
            ),
          ),
        ),
      TextState.verified => Tooltip(
          key: const ValueKey('v'),
          message: [
            'سم شوی${line.model == null ? '' : ' — ${line.model}'}',
            if (line.liveText != null) 'لومړنی متن: ${line.liveText}',
          ].join('\n'),
          child: Icon(Icons.check_circle_rounded, size: size, color: AppColors.ok.withValues(alpha: 0.85)),
        ),
      _ => SizedBox(key: const ValueKey('n'), width: size),
    };
    return AnimatedSwitcher(
      duration: Motion.medium,
      transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
      child: child,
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
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: fontSize * 2.9,
          child: Padding(
            padding: EdgeInsets.only(top: fontSize * 0.5),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(color: AppColors.live, borderRadius: BorderRadius.circular(4)),
                child: Text('ژوندی',
                    style: TextStyle(
                        fontSize: fontSize * 0.45, color: Colors.white, fontWeight: FontWeight.w800, height: 1.3)),
              ),
            ]),
          ),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              if (c.open.isNotEmpty) TextSpan(text: '${c.open} '),
              if (c.interim.isNotEmpty)
                TextSpan(text: c.interimShown, style: TextStyle(color: scheme.onSurface.withValues(alpha: 0.5))),
              if (c.pending > 0 && c.interim.isEmpty)
                TextSpan(text: ' …', style: TextStyle(color: scheme.primary, fontWeight: FontWeight.w800)),
            ]),
            style: TextStyle(fontSize: fontSize, height: 1.6, color: scheme.onSurface, fontWeight: FontWeight.w600),
          ),
        ),
      ]),
    );
  }
}

/// State, what is heard, delay, checked lines and actions for a session.
class CaptionHeader extends StatelessWidget {
  const CaptionHeader(
    this.session, {
    super.key,
    this.onListen,
    this.onClose,
    this.listening = false,
    this.showName = true,
    this.leading,
  });

  final CaptionSession session;
  final VoidCallback? onListen;
  final VoidCallback? onClose;

  /// This channel is the one being heard.
  final bool listening;
  final bool showName;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListenableBuilder(
      listenable: ObservableListenable(session),
      builder: (context, _) {
        final lat = session.captions.latency;
        final checked = session.checked;
        final waiting = session.checking;
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 6, 8),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (showName)
                  Text(session.target.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                if (showName) const SizedBox(height: 3),
                Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  StatePill(session.state, dense: true),
                  ListenableBuilder(
                    listenable: ObservableListenable(session.meter),
                    builder: (context, _) => SceneIcon(session.scene),
                  ),
                  LevelMeter(session),
                  if (lat != null) Tag(seconds(lat), icon: Icons.timer_outlined, tooltip: 'له خبرو تر متن پورې ځنډ'),
                  if (checked > 0 || waiting > 0)
                    Tag(
                      waiting > 0 ? '$checked ✓ · $waiting …' : '$checked ✓',
                      icon: Icons.verified_rounded,
                      color: AppColors.ok,
                      tooltip: 'کرښې چې د قوي موډل له خوا له غږ سره پرتله او سمې شوې',
                    ),
                ]),
              ]),
            ),
            if (onListen != null)
              IconButton(
                tooltip: listening ? 'همدا اورېدل کېږي' : 'دا واورئ',
                isSelected: listening,
                icon: const Icon(Icons.volume_off_rounded),
                selectedIcon: Icon(Icons.volume_up_rounded, color: theme.colorScheme.primary),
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
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: (v) async {
        switch (v) {
          case 'copy':
            final text = session.captions.lines.map((l) => '[${clock(l.at)}] ${l.text}').join('\n');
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
                  width: 560,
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
        PopupMenuItem(value: 'copy', child: ListTile(dense: true, leading: Icon(Icons.copy_rounded), title: Text('ټول متن کاپي کړئ'))),
        PopupMenuItem(value: 'file', child: ListTile(dense: true, leading: Icon(Icons.folder_open_rounded), title: Text('د متن فایل چېرې دی؟'))),
        PopupMenuItem(value: 'clear', child: ListTile(dense: true, leading: Icon(Icons.clear_all_rounded), title: Text('متن پاک کړئ'))),
        PopupMenuItem(value: 'log', child: ListTile(dense: true, leading: Icon(Icons.terminal_rounded), title: Text('د انجن پیغامونه'))),
      ],
    );
  }
}
