import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/player.dart';
import '../app/scope.dart';
import '../app/station_search.dart';
import '../media/fm.dart';
import 'glass.dart';
import 'theme.dart';
import 'widgets.dart';

/// Adds a station: by its name or FM wave, by an address, or through a
/// receiver of FM.
Future<void> showAddStation(BuildContext context, {String query = '', FmEntry? entry, Channel? station, bool receiver = false}) {
  Widget body(ScrollController? c) =>
      AddStation(query: query, entry: entry, station: station, receiver: receiver, scroll: c);
  if (MediaQuery.sizeOf(context).width >= 760) {
    return showGlassDialog<void>(
      context: context,
      builder: (d) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: 560, height: MediaQuery.sizeOf(d).height * 0.84, child: body(null)),
      ),
    );
  }
  return showGlassSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: SizedBox(height: MediaQuery.sizeOf(sheet).height * 0.86, child: body(null)),
    ),
  );
}

enum _Way { name, address, receiver }

/// The wave in what was typed («زینت 105.7», «۱۰۵٫۷»), and the rest.
(String, double?) nameAndWave(String typed) {
  final t = foldForSearch(typed).replaceAll('،', ' ');
  for (final m in RegExp(r'\d{2,3}(?:[.,]\d{1,2})?').allMatches(t)) {
    final v = double.parse(m[0]!.replaceAll(',', '.'));
    if (v < 76 || v > 108.5) continue;
    final rest = t.replaceRange(m.start, m.end, ' ').replaceAll(RegExp(r'(^|\s)(fm|mhz)(?=\s|$)'), ' ');
    return (rest.replaceAll(RegExp(r'\s+'), ' ').trim(), v);
  }
  return (typed.trim(), null);
}

class AddStation extends StatefulWidget {
  const AddStation({super.key, this.query = '', this.entry, this.station, this.receiver = false, this.scroll});

  final String query;
  final FmEntry? entry;

  /// One saved by its wave, to find a stream for.
  final Channel? station;
  final bool receiver;
  final ScrollController? scroll;

  @override
  State<AddStation> createState() => _AddStationState();
}

class _AddStationState extends State<AddStation> {
  late final _app = AppScope.of(context);
  final _search = StationSearch();
  late final _text = TextEditingController(text: widget.query);
  final _address = TextEditingController();
  final _name = TextEditingController();
  late final _where = TextEditingController(text: _app.settings.receiver.value);

  late _Way _way = widget.receiver ? _Way.receiver : _Way.name;
  late FmEntry? _entry = widget.entry;
  late List<FmEntry> _known = _hits();
  List<FoundStream>? _found;
  bool _busy = false;
  String? _trouble;
  bool _radio = true;
  final _langs = {'ps'};

  bool? _present;
  StreamSubscription<(double, List<FmFound>)>? _scan;
  double _at = 87.5;
  List<FmFound> _waves = const [];

  @override
  void initState() {
    super.initState();
    if (widget.station case final c?) {
      _text.text = '${c.name} ${c.fm ?? ''}'.trim();
      _known = _hits();
    }
    if (widget.station != null || widget.entry != null) unawaited(_online());
  }

  @override
  void dispose() {
    _scan?.cancel();
    _search.close();
    for (final c in [_text, _address, _name, _where]) {
      c.dispose();
    }
    super.dispose();
  }

  String get _typedName => nameAndWave(_text.text).$1;
  double? get _mhz => _entry?.mhz ?? nameAndWave(_text.text).$2;
  String get _title => _entry?.name ?? _typedName;

  List<FmEntry> _hits() {
    final (name, mhz) = nameAndWave(_text.text);
    final cat = _app.catalog;
    if (mhz == null) return cat.fmNamed(name).take(8).toList();
    final near = [for (final f in cat.fm) if ((f.mhz - mhz).abs() < 0.05) f];
    final named = cat.fmNamed(name).toSet();
    return [...near.where(named.contains), ...near.where((f) => !named.contains(f))].take(10).toList();
  }

  void _typed() => setState(() {
        _entry = null;
        _found = null;
        _trouble = null;
        _known = _hits();
      });

  /// Looks in the open directory of the world's stations.
  Future<void> _online() async {
    if (_busy || (_title.isEmpty && _mhz == null)) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _found = null;
      _trouble = null;
    });
    try {
      final typed = _typedName;
      final r = await _search.byName(typed.isEmpty ? _title : typed, latin: _entry?.latin ?? '', mhz: _mhz);
      if (mounted) setState(() => _found = r);
    } catch (_) {
      if (mounted) setState(() => _trouble = 'لټون ونه شو. انټرنېټ وګورئ او بیا هڅه وکړئ.');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _page() async {
    if (_busy || _address.text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _busy = true;
      _found = null;
      _trouble = null;
    });
    try {
      final r = await _search.inPage(_address.text);
      if (!mounted) return;
      setState(() => _found = r);
      if (_name.text.isEmpty && r.isNotEmpty) _name.text = r.first.name;
    } on SearchFailed catch (e) {
      if (mounted) {
        setState(() => _trouble = e.status == null ? 'دې پتې ته ونه رسېدو. سمه ولیکل شوه؟' : 'پاڼې ځواب ورنه کړ (${e.status}).');
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  /// Heard at once, before it is saved.
  void _try(FoundStream f) => _app.player.play(Channel(
        id: 'try-${f.url.hashCode}',
        kind: _way == _Way.address && !_radio ? ChannelKind.tv : ChannelKind.radio,
        name: _title.isEmpty ? f.name : _title,
        langs: _langs.toList(),
        sources: [f.url],
      ));

  void _save({required String name, double? mhz, String? url, bool radio = true, FmEntry? entry}) {
    final s = _app.settings;
    final place = entry?.place ?? '';
    final wave = mhz?.toStringAsFixed(1);
    final old = widget.station;
    final id = old?.id ??
        (wave == null ? 'custom-${DateTime.now().millisecondsSinceEpoch}' : 'fm-$wave${place.isEmpty ? '' : '-$place'}');
    // The wave stays as the last way to hear it.
    final sources = [?url, if (wave != null) 'fm://$wave'];
    final c = Channel(
      id: id,
      kind: radio ? ChannelKind.radio : ChannelKind.tv,
      name: name.isEmpty ? '$wave FM' : name,
      latin: old?.latin ?? entry?.latin ?? '',
      langs: _langs.toList(),
      sources: sources,
      fm: wave == null ? null : '$wave FM',
      custom: true,
    );
    s.customChannels.value = [c, for (final x in s.customChannels.value) if (x.id != id) x];
    toast(context, url == null ? '«${c.name}» د خپلې څپې سره وساتل شو' : '«${c.name}» د چینلونو په سر کې زیات شو');
    Navigator.of(context).pop();
  }

  Future<void> _check() async {
    _app.settings.receiver.value = _where.text.trim().isEmpty ? '127.0.0.1:1234' : _where.text.trim();
    _quiet();
    setState(() {
      _busy = true;
      _present = null;
    });
    final ok = await FmReceiver.present(_app.settings.receiver.value);
    if (mounted) {
      setState(() {
        _busy = false;
        _present = ok;
      });
    }
  }

  /// The receiver serves one listener.
  void _quiet() {
    if (_app.player.current.value?.waveOnly ?? false) _app.player.stop();
  }

  void _band() {
    if (_scan != null) {
      _scan!.cancel();
      setState(() => _scan = null);
      return;
    }
    _app.settings.receiver.value = _where.text.trim().isEmpty ? '127.0.0.1:1234' : _where.text.trim();
    _quiet();
    setState(() {
      _waves = const [];
      _at = 87.5;
      _scan = FmReceiver.scan(_app.settings.receiver.value).listen(
        (e) => setState(() {
          _at = e.$1;
          _waves = e.$2;
          _present = true;
        }),
        onError: (_) => setState(() {
          _present = false;
          _scan = null;
        }),
        onDone: () {
          if (mounted) setState(() => _scan = null);
        },
        cancelOnError: true,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 10, 10),
        child: Row(children: [
          Expanded(child: Text('سټېشن زیات کړئ', style: t.titleLarge)),
          IconButton(tooltip: 'بند', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: GlassSegments<_Way>(
          segments: const [
            ButtonSegment(value: _Way.name, icon: Icon(Icons.search_rounded), label: Text('نوم یا څپه')),
            ButtonSegment(value: _Way.address, icon: Icon(Icons.link_rounded), label: Text('پته')),
            ButtonSegment(value: _Way.receiver, icon: Icon(Icons.sensors_rounded), label: Text('رسیور')),
          ],
          selected: {_way},
          onSelectionChanged: (v) => setState(() {
            _way = v.first;
            _found = null;
            _trouble = null;
          }),
        ),
      ),
      Expanded(
        child: ListView(
          controller: widget.scroll,
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
          children: switch (_way) {
            _Way.name => _byName(t),
            _Way.address => _byAddress(t),
            _Way.receiver => _byReceiver(t),
          },
        ),
      ),
    ]);
  }

  List<Widget> _byName(TextTheme t) {
    final scheme = Theme.of(context).colorScheme;
    final mhz = _mhz;
    return [
      TextField(
        key: const Key('station-query'),
        controller: _text,
        autofocus: MediaQuery.sizeOf(context).width >= 760 && widget.entry == null && widget.station == null,
        onChanged: (_) => _typed(),
        onSubmitted: (_) => _online(),
        textInputAction: TextInputAction.search,
        decoration: const InputDecoration(hintText: 'لکه: زینت، یا 105.7، یا دواړه', prefixIcon: Icon(Icons.radio_rounded)),
      ),
      if (_entry == null && _known.isNotEmpty) ...[
        _label('زموږ د FM په لېست کې'),
        for (final f in _known)
          _Row(
            icon: f.channelId == null ? Icons.sensors_rounded : Icons.play_circle_rounded,
            title: f.name,
            text: '${f.label} · ${_app.catalog.provinces[f.place] ?? f.place}',
            onTap: () {
              final c = f.channelId == null ? null : _app.catalog.byId(f.channelId!);
              if (c != null && c.playable) {
                Navigator.of(context).pop();
                _app.open(c);
                return;
              }
              setState(() => _entry = f);
              unawaited(_online());
            },
          ),
      ],
      if (_entry case final e?) ...[
        const SizedBox(height: 12),
        Panel(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 8, 12),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: DropDecoration(scheme.primary, dark: Palette.of(context).dark, radius: 16),
              child: Icon(Icons.sensors_rounded, color: scheme.primary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.name, style: t.titleMedium),
                Text('${e.label} · ${_app.catalog.provinces[e.place] ?? e.place}', style: t.bodySmall),
              ]),
            ),
            IconButton(
                tooltip: 'بل وټاکئ',
                onPressed: () => setState(() {
                      _entry = null;
                      _found = null;
                    }),
                icon: const Icon(Icons.close_rounded)),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _busy || (_title.isEmpty && mhz == null) ? null : _online,
          icon: const Icon(Icons.travel_explore_rounded),
          label: const Text('آنلاین جریان یې ولټوئ'),
        ),
        if (mhz != null && widget.station == null)
          OutlinedButton.icon(
            key: const Key('save-wave'),
            onPressed: () => _save(name: _title, mhz: mhz, entry: _entry),
            icon: const Icon(Icons.bookmark_add_outlined),
            label: Text('یوازې څپه وساتئ (${mhz.toStringAsFixed(1)})'),
          ),
      ]),
      ..._results(t, onAdd: (f) => _save(name: _title.isEmpty ? f.name : _title, mhz: mhz, url: f.url, entry: _entry)),
      if (_found?.isEmpty ?? false) ...[
        const SizedBox(height: 14),
        _Note(
          icon: Icons.cloud_off_rounded,
          title: 'آنلاین جریان یې ونه موندل شو',
          text: 'په دې نوم په نړیوال لېست کې جریان نشته؛ کېدای شي راډیو یوازې په خپله سیمه کې د انتن له لارې خپرېږي. '
              'د FM څپه تر څو لسګونو کیلومترو رسېږي او انټرنېټ ته پخپله نه راځي، نو یوه له دې لارو ته اړتیا ده:',
          points: const [
            'که راډیو وېبپاڼه لري، د «پته» برخې ته یې ورکړئ؛ اپ پکې جریان لټوي.',
            'که تاسو یا بل څوک د راډیو سیمې ته نږدې یاست: یو ارزانه RTL-SDR رسیور څپه اپ ته راوړي («رسیور» برخه).',
            'راډیو ته ووایاست چې وړیا آنلاین جریان جوړ کړي؛ بیا یې پته دلته ورکړئ.',
          ],
        ),
      ],
    ];
  }

  List<Widget> _byAddress(TextTheme t) => [
        TextField(
          controller: _address,
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.url,
          onChanged: (_) => setState(() {
            _found = null;
            _trouble = null;
          }),
          onSubmitted: (_) => _page(),
          decoration: const InputDecoration(hintText: 'https://…', prefixIcon: Icon(Icons.link_rounded)),
        ),
        const SizedBox(height: 6),
        Text('د جریان پته (mp3، aac، m3u8)، یا یوازې د راډیو وېبپاڼه؛ جریان پکې پخپله لټوو.', style: t.bodySmall),
        const SizedBox(height: 10),
        TextField(controller: _name, decoration: const InputDecoration(hintText: 'نوم', prefixIcon: Icon(Icons.badge_outlined))),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: GlassSegments<bool>(
              segments: const [
                ButtonSegment(value: true, label: Text('راډیو')),
                ButtonSegment(value: false, label: Text('تلویزیون')),
              ],
              selected: {_radio},
              onSelectionChanged: (v) => setState(() => _radio = v.first),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final l in const ['ps', 'fa', 'en', 'ar', 'ur'])
            FilterChip(
              label: Text(langName(l)),
              selected: _langs.contains(l),
              onSelected: (v) => setState(() => v ? _langs.add(l) : _langs.remove(l)),
            ),
        ]),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            onPressed: _busy || _address.text.trim().isEmpty ? null : _page,
            icon: const Icon(Icons.travel_explore_rounded),
            label: const Text('جریان یې ومومئ'),
          ),
        ),
        ..._results(t, onAdd: (f) => _save(name: _name.text.trim().isEmpty ? f.name : _name.text.trim(), url: f.url, radio: _radio)),
        if (_found?.isEmpty ?? false) ...[
          const SizedBox(height: 14),
          const _Note(
            icon: Icons.link_off_rounded,
            title: 'په دې پاڼه کې جریان ونه موندل شو',
            text: 'پاڼه پرانیزئ، د «Listen» یا «Live» تڼۍ لینک کاپي کړئ او هغه پته دلته ورکړئ.',
          ),
        ],
      ];

  List<Widget> _byReceiver(TextTheme t) {
    if (kIsWeb) {
      return const [
        _Note(
          icon: Icons.sensors_off_rounded,
          title: 'په براوزر کې نه کېږي',
          text: 'براوزر رسیور ته لاره نه لري. د وینډوز یا انډرایډ اپ وکاروئ.',
        ),
      ];
    }
    final on = _present;
    return [
      _Note(
        icon: Icons.sensors_rounded,
        title: 'د جریان پرته، نېغ له هوا څخه',
        text: 'یو کوچنی USB رسیور (RTL-SDR) د FM څپې اپ ته راوړي؛ بیا 105.7 لیکل بس دي، غږ او ژوندی متن یې کار کوي. '
            'رسیور باید هلته وي چېرې چې راډیو اورېدل کېږي.',
        points: [
          if (defaultTargetPlatform == TargetPlatform.android)
            'رسیور د OTG کېبل سره موبایل ته ونښلوئ، «RTL2832U driver» اپ ولګوئ او پیل یې کړئ.'
          else
            'رسیور ونښلوئ او د RTL-SDR له پروګرامونو rtl_tcp پیل کړئ.',
          'په بل ځای کې؟ هلته په یو کمپیوټر «rtl_tcp -a 0.0.0.0» چلوئ او پته یې دلته ولیکئ (خوندي VPN غوره دی).',
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _where,
        textDirection: TextDirection.ltr,
        onChanged: (_) => setState(() => _present = null),
        decoration: const InputDecoration(hintText: '127.0.0.1:1234', prefixIcon: Icon(Icons.settings_input_antenna_rounded)),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
            onPressed: _busy || _scan != null ? null : _check, icon: const Icon(Icons.power_rounded), label: const Text('وګورئ')),
        FilledButton.icon(
          key: const Key('scan'),
          onPressed: _busy ? null : _band,
          icon: Icon(_scan == null ? Icons.radar_rounded : Icons.stop_rounded),
          label: Text(_scan == null ? 'ټولې څپې ولټوئ' : 'ودروئ'),
        ),
        if (on != null)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(on ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 18, color: on ? AppColors.ok : AppColors.warn),
            const SizedBox(width: 5),
            Text(on ? 'رسیور چمتو دی' : 'رسیور ونه موندل شو', style: t.labelMedium),
          ]),
      ]),
      if (_scan != null) ...[
        const SizedBox(height: 14),
        LinearProgressIndicator(value: (_at - 87.5) / 20.5, minHeight: 6, borderRadius: BorderRadius.circular(6)),
        const SizedBox(height: 4),
        Text('${_at.toStringAsFixed(1)} FM', textDirection: TextDirection.ltr, style: t.labelMedium?.copyWith(fontFamily: 'Manrope')),
      ],
      if (_waves.isNotEmpty) _label('دلته په هوا کې (${_waves.length})'),
      for (final w in _waves)
        _Row(
          icon: Icons.sensors_rounded,
          title: '${w.mhz.toStringAsFixed(1)} FM',
          text: () {
            final names = {for (final f in _app.catalog.fm) if ((f.mhz - w.mhz).abs() < 0.05) f.name}.take(2).join(' / ');
            return '${names.isEmpty ? 'نوم یې نه دی پېژندل شوی' : 'ښايي: $names'} · څرګندتیا ${(w.quality * 100).round()}٪';
          }(),
          trailing: IconButton(
            tooltip: 'زیات کړئ',
            icon: const Icon(Icons.add_circle_rounded),
            color: Theme.of(context).colorScheme.primary,
            onPressed: () {
              setState(() {
                _way = _Way.name;
                _text.text = w.mhz.toStringAsFixed(1);
              });
              _typed();
            },
          ),
        ),
      if (_scan == null && _present == true && _at >= 107.9 && _waves.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Text('دلته هېڅ راډیو په څرګند ډول نه اورېدل کېږي. انتن کړکۍ ته نږدې کړئ.', style: t.bodySmall),
        ),
    ];
  }

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
        child: Text(s, style: Theme.of(context).textTheme.labelMedium),
      );

  List<Widget> _results(TextTheme t, {required ValueChanged<FoundStream> onAdd}) => [
        if (_busy)
          const Padding(
            padding: EdgeInsets.only(top: 18),
            child: Center(child: SizedBox.square(dimension: 26, child: CircularProgressIndicator(strokeWidth: 2.6))),
          ),
        if (_trouble case final m?)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Row(children: [
              const Icon(Icons.error_outline_rounded, color: AppColors.warn, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text(m, style: t.bodyMedium)),
            ]),
          ),
        if (_found case final all? when all.isNotEmpty) ...[
          _label('موندل شوي جریانونه — لومړی یې واورئ، بیا یې زیات کړئ'),
          for (final f in all)
            _Row(
              icon: f.works ? Icons.podcasts_rounded : Icons.portable_wifi_off_rounded,
              title: f.name,
              text: [f.country, f.detail, if (!f.works) 'اوس غلی دی'].where((s) => s.isNotEmpty).join(' · '),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                ListenableBuilder(
                  listenable: Listenable.merge([_app.player.current, _app.player.status]),
                  builder: (context, _) {
                    final mine = _app.player.current.value?.id == 'try-${f.url.hashCode}';
                    final s = _app.player.status.value;
                    final wait = mine && (s == PlayerStatus.loading || s == PlayerStatus.buffering);
                    return IconButton(
                      tooltip: mine ? 'بند' : 'واورئ',
                      onPressed: () => mine ? _app.player.stop() : _try(f),
                      icon: wait
                          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                          : Icon(!mine
                              ? Icons.play_circle_outline_rounded
                              : s == PlayerStatus.error
                                  ? Icons.error_outline_rounded
                                  : Icons.stop_circle_rounded),
                    );
                  },
                ),
                IconButton(
                  tooltip: 'زیات کړئ',
                  color: Theme.of(context).colorScheme.primary,
                  onPressed: () => onAdd(f),
                  icon: const Icon(Icons.add_circle_rounded),
                ),
              ]),
            ),
        ],
      ];
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.title, required this.text, this.onTap, this.trailing});
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: Palette.of(context).glass,
          shape: GlassBorder(radius: 22, dark: Palette.of(context).dark),
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsetsDirectional.fromSTEB(14, 0, 6, 0),
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(22))),
            leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
            title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
            subtitle: text.isEmpty ? null : Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
            onTap: onTap,
          ),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.title, required this.text, this.points = const []});
  final IconData icon;
  final String title;
  final String text;
  final List<String> points;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Panel(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 21, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 9),
          Expanded(child: Text(title, style: t.titleSmall)),
        ]),
        const SizedBox(height: 6),
        Text(text, style: t.bodySmall?.copyWith(height: 1.75)),
        for (final (i, p) in points.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 22,
                child: Text(String.fromCharCode(0x06F1 + i),
                    style: t.titleSmall?.copyWith(color: Theme.of(context).colorScheme.primary, height: 1.5)),
              ),
              Expanded(child: Text(p, style: t.bodySmall?.copyWith(height: 1.75))),
            ]),
          ),
      ]),
    );
  }
}
