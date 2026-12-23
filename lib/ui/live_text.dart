import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../captions/presenter.dart';
import '../captions/session.dart';
import '../captions/transcript_md.dart';
import '../captions/types.dart';
import 'listenable.dart';
import 'glass.dart';
import 'theme.dart';
import 'widgets.dart';

/// The running text of one caption session.
///
/// The line being spoken stands at the bottom and lights up word by word
/// with the voice; the words still to come wait dimly behind it. Only this
/// widget rebuilds when words arrive.
class LiveText extends StatelessWidget {
  const LiveText(this.session, {super.key, this.compact = false, this.bottom = 0});

  final CaptionSession session;

  /// Smaller text, when several channels share the screen.
  final bool compact;

  /// Room kept free at the bottom (for a floating bar).
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return RepaintBoundary(
      child: LiveBuilder(
        listenable: Listenable.merge([s.captionSize, s.showAhead, ObservableListenable(session)]),
        builder: (context, _) => _Lines(
          session,
          compact ? s.captionSize.value * 0.82 : s.captionSize.value,
          showAhead: s.showAhead.value,
          bottom: bottom,
        ),
      ),
    );
  }
}

class _Lines extends StatefulWidget {
  const _Lines(this.session, this.fontSize, {required this.showAhead, required this.bottom});

  final CaptionSession session;
  final double fontSize;
  final bool showAhead;
  final double bottom;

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
      final away = _scroll.hasClients && _scroll.offset > 80;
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
    final view = session.view;
    final lines = session.captions.lines;
    final over = view.lines.clamp(0, lines.length);
    final hasNow = view.said.isNotEmpty || view.ahead.isNotEmpty;
    if (over == 0 && !hasNow) return _Waiting(session, bottom: widget.bottom);
    final now = DateTime.now();
    return Stack(children: [
      SelectionArea(
        child: ListView.builder(
          controller: _scroll,
          reverse: true, // the newest stays in view at the bottom
          padding: EdgeInsets.fromLTRB(18, 14, 18, 14 + widget.bottom),
          itemCount: over + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return hasNow
                  ? _NowLine(view, widget.fontSize, showAhead: widget.showAhead)
                  : const SizedBox(width: double.infinity);
            }
            final line = lines[over - i];
            // Verses that follow one another are one text: the last of
            // them shows it, the others are empty.
            if (line.recited) {
              if (over - i + 1 < over && _goesOn(line, lines[over - i + 1])) return const SizedBox(width: double.infinity);
              var from = over - i;
              while (from > 0 && _goesOn(lines[from - 1], lines[from])) {
                from--;
              }
              if (from < over - i) {
                final (text, place) = joinRecited(lines.sublist(from, over - i + 1));
                return _Line(line.copyWith(text: text, place: place), widget.fontSize,
                    key: ValueKey(line.id), before: from > 0 ? lines[from - 1] : null);
              }
            }
            return _Line(line, widget.fontSize,
                before: over - i > 0 ? lines[over - i - 1] : null,
                key: ValueKey(line.id), fresh: i <= 2 && now.difference(line.at) < const Duration(seconds: 20));
          },
        ),
      ),
      PositionedDirectional(
        bottom: 12 + widget.bottom,
        start: 0,
        end: 0,
        child: Center(
          child: IgnorePointer(
            ignoring: !_away,
            child: AnimatedScale(
              scale: _away ? 1 : 0,
              duration: Motion.medium,
              curve: Motion.enter,
              child: FilledButton.icon(
                onPressed: () => _scroll.animateTo(0, duration: Motion.slow, curve: Motion.enter),
                icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                label: const Text('اوسنۍ خبرې'),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Two lines of one recitation (a long one is cut now and then, so that
/// no single text grows without end).
bool _goesOn(CaptionLine a, CaptionLine b) => a.recited && b.recited && b.id % 16 != 0;

class _Waiting extends StatelessWidget {
  const _Waiting(this.s, {required this.bottom});
  final CaptionSession s;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final busy = s.state == SessionState.starting || s.state == SessionState.reconnecting;
    final text = switch (s.state) {
      SessionState.error => s.message ?? 'ستونزه',
      SessionState.starting => 'د چینل غږ پرانیستل کېږي…',
      SessionState.reconnecting => s.message ?? 'بیا نښلول کېږي…',
      _ => s.scene == AudioScene.music ? '♪ موسیقي روانه ده؛ خبرې چې پیل شي، لیکل کېږي' : 'اورم… لومړۍ کلمې په لاره دي',
    };
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(28, 16, 28, 16 + bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (busy)
            const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
          else if (s.state != SessionState.error)
            LevelMeter(s, height: 26),
          const SizedBox(height: 12),
          Text(text,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

/// The line being spoken: heard words bright, the last of them in saffron,
/// the coming ones dim.
class _NowLine extends StatelessWidget {
  const _NowLine(this.view, this.fontSize, {required this.showAhead});

  final CaptionView view;
  final double fontSize;
  final bool showAhead;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final cut = view.said.lastIndexOf(' ');
    final last = view.said.substring(cut + 1);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 12, 10),
      decoration: ShapeDecoration(
        color: p.accentSoft,
        shape: GlassBorder(radius: 24, dark: p.dark),
      ),
      child: Text.rich(
        TextSpan(children: [
          if (cut > 0) TextSpan(text: '${view.said.substring(0, cut)} '),
          TextSpan(
            text: last,
            style: TextStyle(color: view.ahead.isEmpty && !view.timed ? null : (p.dark ? AppColors.saffron : AppColors.saffronInk)),
          ),
          if (showAhead && view.ahead.isNotEmpty)
            TextSpan(text: ' ${view.ahead}', style: TextStyle(color: ink.withValues(alpha: 0.32))),
        ]),
        style: TextStyle(fontSize: fontSize * 1.12, height: 1.65, color: ink, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.line, this.fontSize, {super.key, this.fresh = false, this.before});

  /// The line above it: a name or a heading stands only where it changes.
  final CaptionLine? before;

  final CaptionLine line;
  final double fontSize;

  /// Just finished: it fades in.
  final bool fresh;

  static const _voices = [AppColors.lapis, AppColors.turquoise, AppColors.saffronInk, Color(0xFFA62A3C), Color(0xFF5B3FA8), Color(0xFF3F6A24)];
  static const _voicesDark = [AppColors.lapisDark, Color(0xFF4FD6D2), AppColors.saffron, Color(0xFFFF9AAA), Color(0xFFC3A9FF), Color(0xFFA9DB85)];

  /// Who begins to speak, or that a song or a recitation begins.
  Widget? get _heading {
    final b = before?.kind == LineKind.speech ? before : null;
    if (line.manner != Manner.talk) {
      if (b?.manner == line.manner) return null;
      return line.manner == Manner.quran
          ? const _Head(Icons.auto_stories_rounded, 'تلاوت', AppColors.turquoise)
          : const _Head(Icons.music_note_rounded, 'نشید', AppColors.checking);
    }
    final n = line.speaker;
    if (n == null || b != null && b.manner == Manner.talk && b.speaker == n && b.who == line.who) return null;
    return Builder(builder: (context) {
      final all = Palette.of(context).dark ? _voicesDark : _voices;
      return _Head(line.phone ? Icons.phone_in_talk_rounded : Icons.person_rounded,
          MarkdownScript.speakerName(line).replaceFirst(RegExp('^[^ ]+ ', unicode: true), ''), all[(n - 1) % all.length]);
    });
  }

  Widget _body(BuildContext context) {
    final ink = Theme.of(context).colorScheme.onSurface;
    final dark = Palette.of(context).dark;
    if (line.manner == Manner.talk) {
      return Text(line.text, style: TextStyle(fontSize: fontSize, height: 1.62, color: ink.withValues(alpha: 0.86)));
    }
    final quran = line.manner == Manner.quran;
    final color = quran ? AppColors.turquoise : AppColors.checking;
    // Sung and recited words stand apart, with a line of colour beside them.
    return Container(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 4, 2),
      decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: color.withValues(alpha: 0.6), width: 3))),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: line.text),
          if (quran && line.place != null)
            TextSpan(
                text: '  ${line.place}',
                style: TextStyle(fontSize: fontSize * 0.66, color: color, fontWeight: FontWeight.w700)),
        ]),
        style: TextStyle(
          fontSize: quran ? fontSize * 1.08 : fontSize,
          height: quran ? 1.95 : 1.62,
          fontStyle: quran ? null : FontStyle.italic,
          fontWeight: quran ? FontWeight.w600 : FontWeight.w500,
          color: Color.lerp(ink, color, dark ? 0.35 : 0.3),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = Palette.of(context);
    if (line.kind != LineKind.speech) {
      final (icon, color) = switch (line.kind) {
        LineKind.music => (Icons.music_note_rounded, AppColors.checking),
        LineKind.phone => (Icons.phone_in_talk_rounded, AppColors.warn),
        _ => (Icons.info_outline_rounded, theme.colorScheme.onSurfaceVariant),
      };
      final text = line.text.replaceFirst(RegExp('^[♪📞] ?', unicode: true), '');
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(child: Divider(color: p.border)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 5),
              Text(text, style: theme.textTheme.labelMedium?.copyWith(color: color)),
            ]),
          ),
          Expanded(child: Divider(color: p.border)),
        ]),
      );
    }
    final revised = line.state == TextState.verified && line.liveText != null;
    return FadeSlideIn(
      offset: 6,
      enabled: fresh,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ?_heading,
          // A corrected line lights up softly once.
          TweenAnimationBuilder<double>(
            key: ValueKey(line.text),
            tween: Tween(begin: revised && fresh ? 1.0 : 0.0, end: 0.0),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => DecoratedBox(
              decoration: BoxDecoration(
                color: AppColors.ok.withValues(alpha: 0.16 * t),
                borderRadius: BorderRadius.circular(8),
              ),
              child: child,
            ),
            child: _body(context),
          ),
          const SizedBox(height: 1),
          Row(children: [
            Text(hourMinute(line.at), style: TextStyle(fontSize: 11, height: 1.4, color: p.faint, fontFamily: 'Manrope')),
            const SizedBox(width: 6),
            _Mark(line),
            if (line.phone) ...[
              const SizedBox(width: 6),
              const Tooltip(
                message: 'د ټلیفون له لارې',
                child: Icon(Icons.phone_in_talk_rounded, size: 13, color: AppColors.warn),
              ),
            ],
          ]),
        ]),
      ),
    );
  }
}

/// A small coloured label over the first line of a person, a song or a
/// recitation.
class _Head extends StatelessWidget {
  const _Head(this.icon, this.text, this.color);
  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 4),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: color.withValues(alpha: Palette.of(context).dark ? 0.2 : 0.12),
            shape: GlassBorder(radius: 99, dark: Palette.of(context).dark),
          ),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 3, 11, 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 14, color: color),
              const SizedBox(width: 5),
              Flexible(
                child: Text(text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, height: 1.4, fontWeight: FontWeight.w800, color: color)),
              ),
            ]),
          ),
        ),
      );
}

/// Being checked (a small ring), or checked by a stronger model (a tick;
/// its tooltip shows the model and the first text when it changed).
class _Mark extends StatelessWidget {
  const _Mark(this.line);

  final CaptionLine line;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Motion.medium,
        child: switch (line.state) {
          TextState.checking => Tooltip(
              key: const ValueKey('c'),
              message: 'د قوي موډل له خوا څېړل کېږي',
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppColors.checking, width: 1.6)),
              ),
            ),
          TextState.verified => Tooltip(
              key: const ValueKey('v'),
              message: [
                'سم شوی${line.model == null ? '' : ' — ${line.model}'}',
                if (line.liveText != null) 'لومړنی متن: ${line.liveText}',
              ].join('\n'),
              child: const Icon(Icons.check_circle_rounded, size: 13, color: AppColors.ok),
            ),
          _ => const SizedBox.shrink(key: ValueKey('n')),
        },
      );
}

/// State, what is heard, how far ahead the text is, and what can be done
/// with it.
class LiveTextHeader extends StatelessWidget {
  const LiveTextHeader(this.session, {super.key, this.leading, this.title, this.actions = const []});

  final CaptionSession session;
  final Widget? leading;
  final String? title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LiveBuilder(
      listenable: ObservableListenable(session),
      builder: (context, _) {
        final ahead = session.view.timed ? session.ahead : null;
        final lat = session.captions.latency;
        return Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 8),
          child: Row(children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (title != null) ...[
                  Text(title!, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 3),
                ],
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (session.state != SessionState.listening) StatePill(session.state, dense: true),
                  LiveBuilder(
                    listenable: ObservableListenable(session.meter),
                    builder: (context, _) => SceneChip(session.scene),
                  ),
                  LevelMeter(session),
                  if (ahead != null && ahead > const Duration(seconds: 1))
                    Tag('${ahead.inSeconds} ث مخکې',
                        icon: Icons.fast_forward_rounded, tooltip: 'متن ${ahead.inSeconds} ثانیې مخکې له دې چې واورېدل شي، چمتو دی')
                  else if (ahead == null && lat != null)
                    Tag(seconds(lat), icon: Icons.timer_outlined, tooltip: 'له خبرو تر متن پورې ځنډ'),
                  // (With a title and buttons beside it, there is no room.)
                  if (session.checked > 0 && (title == null || MediaQuery.sizeOf(context).width >= 760))
                    Tag('${session.checked}',
                        icon: Icons.verified_rounded,
                        color: AppColors.ok,
                        tooltip: 'کرښې چې د قوي موډل له خوا له غږ سره پرتله او سمې شوې'),
                ]),
              ]),
            ),
            ...actions,
            LiveTextMenu(session),
          ]),
        );
      },
    );
  }
}

class LiveTextMenu extends StatelessWidget {
  const LiveTextMenu(this.session, {super.key});

  final CaptionSession session;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    PopupMenuItem<String> item(String value, IconData icon, String text) => PopupMenuItem(
          value: value,
          child: Row(children: [Icon(icon, size: 20), const SizedBox(width: 12), Text(text)]),
        );
    return PopupMenuButton<String>(
      tooltip: 'د متن اختیارات',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: (v) async {
        switch (v) {
          case 'bigger':
            app.settings.captionSize.value = (app.settings.captionSize.value + 2).clamp(14, 40);
          case 'smaller':
            app.settings.captionSize.value = (app.settings.captionSize.value - 2).clamp(14, 40);
          case 'ahead':
            app.settings.showAhead.value = !app.settings.showAhead.value;
          case 'find':
            await showGlassDialog<void>(context: context, builder: (_) => _FindDialog(session));
          case 'copy':
            final text = session.captions.lines.map((l) => '[${clock(l.at)}] ${l.text}').join('\n');
            await Clipboard.setData(ClipboardData(text: text));
            if (context.mounted) toast(context, 'متن کاپي شو');
          case 'markdown':
            await Clipboard.setData(
                ClipboardData(text: MarkdownScript.document(session.target.name, session.captions.lines)));
            if (context.mounted) toast(context, 'د ویاندونو، نشید او تلاوت په بېلولو کاپي شو (Markdown)');
          case 'file':
            final p = session.transcriptPath;
            toast(context, p == null ? 'تر اوسه فایل نشته' : 'متن دلته ساتل کېږي: $p');
          case 'clear':
            session.captions.clear();
            session.notify();
          case 'log':
            await showGlassDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                title: const Text('د انجن پیغامونه'),
                content: SizedBox(
                  width: 560,
                  child: SingleChildScrollView(
                    child: SelectableText(session.debug.join('\n'),
                        textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: 'Manrope', fontSize: 12)),
                  ),
                ),
              ),
            );
        }
      },
      itemBuilder: (_) => [
        item('bigger', Icons.text_increase_rounded, 'لوی متن'),
        item('smaller', Icons.text_decrease_rounded, 'کوچنی متن'),
        item('ahead', app.settings.showAhead.value ? Icons.visibility_off_rounded : Icons.visibility_rounded,
            app.settings.showAhead.value ? 'راتلونکې کلمې پټې کړئ' : 'راتلونکې کلمې ښکاره کړئ'),
        const PopupMenuDivider(),
        item('find', Icons.search_rounded, 'په متن کې لټون'),
        item('copy', Icons.copy_rounded, 'ساده متن کاپي کړئ'),
        item('markdown', Icons.article_outlined, 'Markdown: ویاندونه، نشید، تلاوت'),
        item('file', Icons.folder_open_rounded, 'د متن فایل چېرې دی؟'),
        item('clear', Icons.clear_all_rounded, 'متن پاک کړئ'),
        const PopupMenuDivider(),
        item('log', Icons.terminal_rounded, 'د انجن پیغامونه'),
      ],
    );
  }
}

/// Looks for words in everything written since the captions started.
class _FindDialog extends StatefulWidget {
  const _FindDialog(this.session);
  final CaptionSession session;

  @override
  State<_FindDialog> createState() => _FindDialogState();
}

class _FindDialogState extends State<_FindDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final hits = _q.trim().isEmpty
        ? const <CaptionLine>[]
        : [for (final l in widget.session.captions.lines.reversed) if (l.text.contains(_q.trim())) l];
    return Dialog(
      child: SizedBox(
        width: 520,
        height: 520,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v),
              decoration: const InputDecoration(hintText: 'کلمه ولیکئ', prefixIcon: Icon(Icons.search_rounded)),
            ),
            const SizedBox(height: 8),
            Text(_q.trim().isEmpty ? '' : '${hits.length} کرښې', style: Theme.of(context).textTheme.labelMedium),
            Expanded(
              child: ListView.builder(
                itemCount: hits.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(clock(hits[i].at), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontFamily: 'Manrope')),
                    MarkedText(hits[i].text, [_q.trim()]),
                  ]),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
