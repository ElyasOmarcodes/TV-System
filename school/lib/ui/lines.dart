import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'kit.dart';
import 'look.dart';
import 'pieces.dart';
import 'scope.dart';
import 'words.dart';

/// The sentences everybody can read aloud: the owner brings them in.
class LinesBody extends StatefulWidget {
  const LinesBody({super.key});

  @override
  State<LinesBody> createState() => _LinesBodyState();
}

class _LinesBodyState extends State<LinesBody> with Asks<LinesBody, List<Line>> {
  late final Teacher _teacher = Scope.of(context).teacher;
  String _find = '';
  String _lang = '';
  int _shown = 60;
  final _chosen = <String>{};

  @override
  Future<List<Line>> fetch() async => _teacher.can('lines') ? await _teacher.room.allLines() : const [];

  Future<void> _add([String start = '']) async {
    final got = await openPage<(String, String)>(context, _AddLines(start));
    if (got == null || !mounted) return;
    ({int added, int had, int bad})? r;
    if (!await attempt(context, () async => r = await _teacher.room.addLines(got.$1, got.$2)) || !mounted) return;
    toast(context, '${digits(r!.added)} نوې جملې زیاتې شوې${r!.had > 0 ? '، ${digits(r!.had)} له مخکې وې' : ''}.', icon: Icons.done_all_rounded);
    await load();
  }

  Future<void> _drop() async {
    final n = digits(_chosen.length);
    if (!await sure(context, '$n جملې پاکې کړئ؟', 'لوستل شوي غږونه یې پاتې کېږي.', 'پاکې یې کړئ') || !mounted) return;
    if (await attempt(context, () => _teacher.room.dropLines(_chosen.toList()))) {
      _chosen.clear();
      await load();
    }
  }

  @override
  Widget build(BuildContext context) => !_teacher.can('lines')
      ? const Alone(Unknown())
      : Loaded<List<Line>>(
          value: value,
          trouble: trouble,
          load: load,
          builder: (context, all) {
            final l = Look.of(context);
            final list = [for (final x in all) if ((_lang.isEmpty || x.lang == _lang) && (_find.isEmpty || x.text.contains(_find))) x];
            final read = all.where((x) => x.read > 0).length;
            return [
              Row(children: [
                Expanded(child: Cta('جملې زیاتې کړئ', key: const Key('add-lines'), icon: Icons.add_rounded, tone: Tone.amber, onTap: _add)),
                if (_chosen.isNotEmpty) ...[
                  const SizedBox(width: 10),
                  Expanded(child: Cta('${digits(_chosen.length)} پاکې کړئ', icon: Icons.delete_outline_rounded, kind: Kind.no, onTap: _drop)),
                ],
              ]),
              const SizedBox(height: 14),
              if (all.isEmpty)
                const Nothing(Icons.menu_book_rounded, Tone.amber, 'لا هېڅ جمله نشته',
                    text: 'دلته هغه جملې راوړئ چې کارکوونکي یې په لوړ غږ ولولي. متن یې له مخکې سم وي، نو دا د زده کړې تر ټولو چټکه لار ده.')
              else ...[
                Leaf(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${digits(read)} له ${digits(all.length)} جملو ولوستل شوې', style: l.title),
                    const SizedBox(height: 10),
                    Meter(read / all.length, tone: Tone.amber),
                  ]),
                ),
                const SizedBox(height: 14),
                TextField(
                  decoration: InputDecoration(hintText: 'جمله وپلټئ', fillColor: l.card, prefixIcon: Icon(Icons.search_rounded, color: l.dim)),
                  onChanged: (v) => setState(() {
                    _find = v.trim();
                    _shown = 60;
                  }),
                ),
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  Chip2('ټولې', on: _lang.isEmpty, tone: Tone.amber, onTap: () => setState(() => _lang = '')),
                  for (final e in languages.entries)
                    if (all.any((x) => x.lang == e.key)) Chip2(e.value, on: _lang == e.key, tone: Tone.amber, onTap: () => setState(() => _lang = e.key)),
                ]),
                const SizedBox(height: 14),
                if (list.isNotEmpty)
                  Rows([
                    for (final x in list.take(_shown))
                      InkWell(
                        onTap: () => setState(() => _chosen.contains(x.id) ? _chosen.remove(x.id) : _chosen.add(x.id)),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(8, 6, 16, 6),
                          child: Row(children: [
                            Checkbox(value: _chosen.contains(x.id), onChanged: (_) => setState(() => _chosen.contains(x.id) ? _chosen.remove(x.id) : _chosen.add(x.id))),
                            Expanded(child: Text(x.text, textDirection: way(x.lang), style: l.body)),
                            const SizedBox(width: 10),
                            if (x.read > 0) Tag('${digits(x.read)}×', tone: Tone.leaf) else Tag('نوې', color: l.faint),
                          ]),
                        ),
                      ),
                  ]),
                if (list.length > _shown) TextButton(onPressed: () => setState(() => _shown += 200), child: Text('نورې ${digits(list.length - _shown)} هم وښایئ')),
              ],
            ];
          },
        );
}

class _AddLines extends StatefulWidget {
  const _AddLines(this.start);
  final String start;

  @override
  State<_AddLines> createState() => _AddLinesState();
}

class _AddLinesState extends State<_AddLines> {
  late final _text = TextEditingController(text: widget.start);
  String _lang = 'ps';

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), some = sentences(_text.text);
    return Stage(
      'جملې زیاتې کړئ',
      tone: Tone.amber,
      wide: 680,
      foot: Cta(some.isEmpty ? 'متن ولیکئ یا پېسټ کړئ' : '${digits(some.length)} جملې زیاتې کړئ',
          key: const Key('lines-ok'), icon: Icons.add_rounded, tone: Tone.amber, onTap: some.isEmpty ? null : () => Navigator.pop(context, (_text.text, _lang))),
      body: Pages([
        Leaf(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Pick<String>(value: _lang, of: tongues(), tone: Tone.amber, onPick: (v) => setState(() => _lang = v)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('lines-text'),
              controller: _text,
              minLines: 7,
              maxLines: 16,
              textDirection: way(_lang),
              onChanged: (_) => setState(() {}),
              style: l.body.copyWith(fontSize: 17, height: 1.9),
              decoration: const InputDecoration(hintText: 'یو اوږد متن هم پېسټ کولای شئ: کیسه، خبر، شعر. زه یې پخپله په لنډو جملو وېشم.'),
            ),
          ]),
        ),
        if (some.isNotEmpty) ...[
          const Part('داسې به وي'),
          Rows([
            for (final s in some.take(12)) Padding(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10), child: SizedBox(width: double.infinity, child: Text(s, textDirection: way(_lang), style: l.body))),
            if (some.length > 12) Padding(padding: const EdgeInsets.all(12), child: Text('… او نورې ${digits(some.length - 12)}', style: l.small)),
          ]),
        ],
      ]),
    );
  }
}
