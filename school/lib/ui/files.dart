import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/batch.dart';
import '../core/class_room.dart';
import '../core/teacher.dart';
import 'kit.dart';
import 'look.dart';
import 'pieces.dart';
import 'scope.dart';
import 'words.dart';

/// Every file with its pieces: any of them can be opened, in any order. With
/// [at] it was opened out of the correcting, and gives back the piece that was
/// chosen there.
class PiecesPage extends StatefulWidget {
  const PiecesPage({super.key, this.at});
  final Piece? at;

  @override
  State<PiecesPage> createState() => _PiecesPageState();
}

class _PiecesPageState extends State<PiecesPage> {
  late final Teacher _teacher = Scope.of(context).teacher;
  List<Batch>? _all;
  String? _trouble;

  /// Files whose pieces are shown; null: nothing was touched yet.
  Set<String>? _wide;
  final _here = GlobalKey();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final open = await _teacher.toCorrect();
      // The last ones that were sent, so that one sees how far a file is.
      final done = await _teacher.room.clips(const ['waiting', 'yes', 'no'], who: _teacher.myself, n: 200);
      if (!mounted) return;
      setState(() {
        _trouble = null;
        _all = batches(open, [for (final p in done.clips) if (p.kind != 'read' && !_teacher.writing.containsKey(p.id)) p]);
        final at = widget.at, all = _all!;
        _wide ??= {
          for (final (i, b) in all.indexed)
            if (at == null ? i == 0 : b.open.any((p) => p.id == at.id)) b.key,
        };
      });
      if (widget.at != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_here.currentContext case final c?) Scrollable.ensureVisible(c, alignment: 0.4);
        });
      }
    } on ClassError catch (e) {
      if (mounted) setState(() => _trouble = e.message);
    }
  }

  Future<void> _go(Piece p) async {
    if (p.state != 'open') {
      if (!await showPiece(context, p)) return;
    } else if (widget.at != null) {
      return Navigator.of(context).pop(p);
    } else {
      await openPage<void>(context, CorrectPage(from: p.id));
    }
    if (!mounted) return;
    unawaited(_teacher.refresh());
    await _load();
  }

  void _turn(Batch b) => setState(() => _wide!.remove(b.key) ? null : _wide!.add(b.key));

  @override
  Widget build(BuildContext context) {
    final all = _all, l = Look.of(context);
    final left = all?.fold(0, (a, b) => a + b.open.length) ?? 0;
    // One flat row of things, so that only what is seen is built.
    final rows = <Widget Function()>[
      if (_trouble != null) () => Notice(_trouble, again: _load),
      if (all == null && _trouble == null) () => const Waiting(),
      if (all != null && all.isEmpty)
        () => const Nothing(Icons.library_music_rounded, Tone.violet, 'لا هېڅ فایل نشته', text: 'فایل راوړئ یا غږ ثبت کړئ. ټوټې یې بیا دلته راځي.'),
      if (left > 0 && widget.at == null)
        () => Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Cta('له لومړۍ پاتې ټوټې پیل کړئ', key: const Key('from-first'), icon: Icons.play_arrow_rounded, tone: Tone.violet, onTap: () => _go(all!.firstWhere((b) => b.open.isNotEmpty).open.first)),
            ),
      for (final b in all ?? const <Batch>[]) ...[
        () => _head(l, b),
        if (_wide!.contains(b.key)) ...[
          for (final p in _inOrder(b)) () => _row(l, b, p),
        ],
        // Room, so that one sees where a file ends.
        () => const SizedBox(height: 22),
      ],
    ];
    return Stage(
      'ټولې ټوټې',
      under: all == null ? null : '${digits(all.length)} فایلونه · ${digits(left)} ټوټې پاتې',
      tone: Tone.violet,
      body: RefreshIndicator(
        onRefresh: _load,
        edgeOffset: topOf(context) + 60,
        child: Builder(
          builder: (context) => ListView.builder(
            padding: EdgeInsets.fromLTRB(16, topOf(context), 16, under(context)),
            // The piece one comes from must be built to be found.
            scrollCacheExtent: widget.at == null ? null : const ScrollCacheExtent.pixels(60000),
            itemCount: rows.length,
            itemBuilder: (context, i) => rows[i](),
          ),
        ),
      ),
    );
  }

  /// By their numbers where the server knows them, else what is left first.
  List<Piece> _inOrder(Batch b) {
    final all = [...b.open, ...b.done];
    if (all.every((p) => p.place > 0)) all.sort((x, y) => x.place.compareTo(y.place));
    return all;
  }

  Widget _head(Look l, Batch b) {
    final wide = _wide!.contains(b.key), all = b.open.length + b.done.length;
    final (icon, tone) = sourceMark(b.kind);
    return Leaf(
      key: ValueKey('head-${b.key}'),
      round: 24,
      pad: const EdgeInsets.fromLTRB(14, 13, 12, 13),
      onTap: () => _turn(b),
      child: Row(children: [
        Gem(icon, tone),
        const SizedBox(width: 13),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(b.title.isEmpty ? 'غږ' : b.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: l.title),
            Text(
              [b.open.isEmpty ? 'ټولې ${digits(all)} ټوټې سمې شوې' : '${digits(all)} ټوټې · ${digits(b.open.length)} پاتې', if (b.made != null) whenWas(b.made)].join(' · '),
              maxLines: 2,
              style: l.small,
            ),
            const SizedBox(height: 7),
            Meter(all == 0 ? 0 : b.done.length / all, tall: 5, tone: Tone.leaf),
          ]),
        ),
        const SizedBox(width: 10),
        Icon(wide ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: l.dim, semanticLabel: wide ? 'وتړئ' : 'خلاص یې کړئ'),
      ]),
    );
  }

  Widget _row(Look l, Batch b, Piece p) {
    final open = p.state == 'open', now = widget.at?.id == p.id, n = b.numberOf(p);
    final (name, icon, tone) = stateMark(p.state);
    final begun = open && _teacher.drafts.containsKey(p.id);
    return Padding(
      key: now ? _here : ValueKey(p.id),
      padding: const EdgeInsetsDirectional.only(top: 6, start: 14),
      child: Material(
        color: now ? l.key.withValues(alpha: 0.14) : l.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: now ? BorderSide(color: l.key, width: 1.5) : BorderSide.none),
        clipBehavior: Clip.none,
        child: InkWell(
          key: Key('piece-${p.id}'),
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          onTap: () => _go(p),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            child: Row(children: [
              Container(
                constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: tone.veil(l), borderRadius: BorderRadius.circular(13)),
                child: n == null ? Icon(icon, size: 20, color: tone.word(l)) : Text(digits(n), style: l.label.copyWith(color: tone.word(l))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(_teacher.drafts[p.id] ?? p.text ?? p.draft, maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: way(p.lang), style: l.body),
                  Text(['${digits(p.seconds.round())} ثانیې', if (begun) 'نیمه پاتې', if (!open) name].join(' · '), style: l.small.copyWith(color: open ? (begun ? l.wait : null) : tone.word(l))),
                ]),
              ),
              if (!open) Icon(icon, size: 20, color: tone.word(l)) else Icon(Icons.chevron_right_rounded, size: 22, color: l.faint),
            ]),
          ),
        ),
      ),
    );
  }
}
