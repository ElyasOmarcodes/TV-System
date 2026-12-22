import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../data/frequencies.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/ui.dart';

/// Tuner: find a station by its broadcast frequency.
///
/// FM: turn the dial or type a frequency ("105.2") and the station on that
/// frequency plays from its internet stream. Satellite: type a transponder
/// ("10762 H") to see and play the channels on it. Both can register new
/// frequencies; the app then finds the stream by itself (catalogue match,
/// then an online search for radio) and plays it.
class TunerScreen extends StatefulWidget {
  const TunerScreen({super.key, required this.state, required this.onOpen});

  final AppState state;
  final ValueChanged<Channel> onOpen;

  @override
  State<TunerScreen> createState() => _TunerScreenState();
}

class _TunerScreenState extends State<TunerScreen> {
  Band _band = Band.fm;
  String? _province = 'kabul';
  String? _satellite;
  final _fmInput = TextEditingController();
  final _satInput = TextEditingController();
  SatQuery? _satQuery;

  AppState get state => widget.state;

  @override
  void dispose() {
    _fmInput.dispose();
    _satInput.dispose();
    super.dispose();
  }

  /// Plays [c]: radio in place (mini player), TV in the player screen.
  void _play(Channel c) {
    if (c.isTv) {
      widget.onOpen(c);
    } else if (!state.isCurrent(c) || !state.isPlaying) {
      state.play(c);
    }
  }

  void _tune(double mhz, {bool autoplay = false}) {
    state.setTuner(mhz);
    if (!autoplay) return;
    for (final f in state.fmAt(mhz, province: _province)) {
      final c = state.channelOf(f);
      if (c != null) {
        _play(c);
        return;
      }
    }
  }

  void _submitFm(String text) {
    final mhz = parseFm(text);
    if (mhz == null) {
      _snack('دا FM څپه نه ده. له 87.5 تر 108.0 پورې یوه شمېره ولیکئ، لکه 105.2');
      return;
    }
    _fmInput.clear();
    _tune(mhz, autoplay: true);
    if (state.fmAt(mhz, province: _province).isEmpty) {
      _snack(
        '${mhz.toStringAsFixed(1)} FM په دې لېست کې نشته. «نوې څپه ثبت کړه» ووهئ.',
      );
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final p = box.maxWidth < 600 ? 14.0 : 24.0;
          final wide = box.maxWidth >= 1000;
          return ListView(
            padding: EdgeInsets.fromLTRB(p, 20, p, 120),
            children: [
              _header(context),
              const SizedBox(height: 14),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: SegmentedButton<Band>(
                  segments: const [
                    ButtonSegment(
                      value: Band.fm,
                      icon: Icon(Icons.radio_rounded),
                      label: Text('FM راډیو'),
                    ),
                    ButtonSegment(
                      value: Band.satellite,
                      icon: Icon(Icons.satellite_alt_rounded),
                      label: Text('سټلایټ تلویزیون'),
                    ),
                  ],
                  selected: {_band},
                  onSelectionChanged: (s) => setState(() => _band = s.first),
                ),
              ),
              const SizedBox(height: 16),
              if (_band == Band.fm) ..._fm(context, wide) else ..._sat(context),
            ],
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('څپې', style: t.headlineSmall),
              Text(
                'څپه ولیکئ یا یې وګرځوئ: سټېشن پخپله پیدا او پلی کېږي',
                style: t.bodySmall,
              ),
            ],
          ),
        ),
        FilledButton.icon(
          onPressed: () => _band == Band.fm
              ? _registerFm(context)
              : _registerSat(context),
          icon: const Icon(Icons.add_rounded),
          label: const Text('نوې څپه ثبت کړه'),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ FM

  List<Widget> _fm(BuildContext context, bool wide) {
    final mhz = state.tunerMhz;
    final here = state.fmAt(mhz, province: _province);
    final tuner = _tunerPanel(context, mhz, here);
    final onFreq = _onFrequency(context, mhz, here);
    final directory = _directory(context);
    if (wide) {
      return [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 6, child: tuner),
            const SizedBox(width: 16),
            Expanded(flex: 5, child: onFreq),
          ],
        ),
        const SizedBox(height: 16),
        directory,
      ];
    }
    return [
      tuner,
      const SizedBox(height: 14),
      onFreq,
      const SizedBox(height: 14),
      directory,
    ];
  }

  Widget _provincePicker(BuildContext context, {bool onDark = false}) {
    final style = TextStyle(
      color: onDark ? Colors.white : null,
      fontFamily: 'Vazirmatn',
      fontWeight: FontWeight.w600,
    );
    return DropdownButtonHideUnderline(
      child: DropdownButton<String?>(
        value: _province,
        isDense: true,
        dropdownColor: onDark ? AppColors.rail : null,
        iconEnabledColor: onDark ? Colors.white70 : null,
        style: style,
        items: [
          DropdownMenuItem(value: null, child: Text('ټول ولایتونه', style: style)),
          for (final p in provinces)
            DropdownMenuItem(value: p.id, child: Text(p.name, style: style)),
        ],
        onChanged: (v) => setState(() => _province = v),
      ),
    );
  }

  Widget _tunerPanel(BuildContext context, double mhz, List<Frequency> here) {
    final names = here.map((f) => f.name).toSet().join(' · ');
    final marks = {
      for (final f in state.fmFrequencies)
        if (_province == null || f.place == _province) f.mhz,
    };
    return Panel(
      color: AppColors.rail,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.place_rounded, color: Colors.white70, size: 18),
              const SizedBox(width: 6),
              _provincePicker(context, onDark: true),
              const Spacer(),
              Text(
                '${marks.length} څپې',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  mhz.toStringAsFixed(1),
                  style: numeralStyle(size: 68, color: Colors.white)
                      .copyWith(letterSpacing: -1),
                ),
                const SizedBox(width: 8),
                Text(
                  'MHz',
                  style: numeralStyle(
                    size: 18,
                    weight: FontWeight.w600,
                    color: AppColors.pastels[0],
                  ),
                ),
              ],
            ),
          ),
          ),
          SizedBox(
            height: 26,
            child: Center(
              child: Text(
                here.isEmpty ? 'په دې څپه کوم سټېشن نه دی ثبت' : names,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: here.isEmpty ? Colors.white54 : Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          _FmDial(
            mhz: mhz,
            marks: marks,
            onChanged: (v) => state.setTuner(v, save: false),
            onChangeEnd: (v) => _tune(v),
          ),
          const SizedBox(height: 12),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _dialButton(
                  Icons.fast_rewind_rounded,
                  'مخکینی سټېشن',
                  () {
                    final v = state.seekFm(mhz, up: false, province: _province);
                    if (v != null) _tune(v, autoplay: true);
                  },
                ),
                _dialButton(Icons.remove_rounded, '−0.1', () {
                  _tune(((mhz - 0.1).clamp(87.5, 108.0) * 10).round() / 10);
                }),
                const SizedBox(width: 6),
                _playHere(context, here),
                const SizedBox(width: 6),
                _dialButton(Icons.add_rounded, '+0.1', () {
                  _tune(((mhz + 0.1).clamp(87.5, 108.0) * 10).round() / 10);
                }),
                _dialButton(
                  Icons.fast_forward_rounded,
                  'بل سټېشن',
                  () {
                    final v = state.seekFm(mhz, up: true, province: _province);
                    if (v != null) _tune(v, autoplay: true);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _fmInput,
            textDirection: TextDirection.ltr,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: TextInputAction.go,
            style: const TextStyle(color: Colors.white),
            cursorColor: Colors.white,
            decoration: InputDecoration(
              isDense: true,
              hintText: 'څپه ولیکئ، لکه 105.2',
              hintStyle: const TextStyle(color: Colors.white54),
              prefixIcon: const Icon(Icons.dialpad_rounded, color: Colors.white70),
              suffixIcon: IconButton(
                tooltip: 'ولګوه',
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                onPressed: () => _submitFm(_fmInput.text),
              ),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.08),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
            onSubmitted: _submitFm,
          ),
        ],
      ),
    );
  }

  Widget _dialButton(IconData icon, String tip, VoidCallback onTap) {
    return IconButton(
      tooltip: tip,
      onPressed: onTap,
      icon: Icon(icon, color: Colors.white),
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.08),
      ),
    );
  }

  Widget _playHere(BuildContext context, List<Frequency> here) {
    Channel? c;
    for (final f in here) {
      c = state.channelOf(f);
      if (c != null) break;
    }
    final playing = c != null && state.isCurrent(c) && state.isPlaying;
    final loading = c != null &&
        state.isCurrent(c) &&
        state.status == PlaybackStatus.loading;
    return Material(
      color: c == null ? Colors.white24 : AppColors.magenta,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: c == null
            ? null
            : () => playing ? state.togglePlayPause() : _play(c!),
        child: SizedBox(
          width: 60,
          height: 60,
          child: loading
              ? const Padding(
                  padding: EdgeInsets.all(18),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: Colors.white,
                  ),
                )
              : Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 34,
                ),
        ),
      ),
    );
  }

  Widget _onFrequency(BuildContext context, double mhz, List<Frequency> here) {
    final all = _province == null ? here : state.fmAt(mhz);
    final elsewhere = all.where((f) => !here.contains(f)).toList();
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTitle(
            'په ${mhz.toStringAsFixed(1)} FM',
            subtitle: _province == null
                ? 'په ټولو ولایتونو کې'
                : 'په ${_provinceName(_province!)} کې',
          ),
          const SizedBox(height: 8),
          if (here.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  const Icon(Icons.sensors_off_rounded, size: 36),
                  const SizedBox(height: 8),
                  const Text(
                    'په دې څپه تر اوسه سټېشن نشته.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: () => _registerFm(context, mhz: mhz),
                    icon: const Icon(Icons.add_rounded),
                    label: Text('${mhz.toStringAsFixed(1)} FM ثبت کړه'),
                  ),
                ],
              ),
            ),
          for (final f in here) _FrequencyTile(
            state: state,
            frequency: f,
            onPlay: _play,
            onFind: () => _findOnline(context, f),
            onRelink: () => _relink(context, f),
          ),
          if (elsewhere.isNotEmpty) ...[
            const Divider(height: 24),
            Text(
              'همدا څپه په نورو ولایتونو کې',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            for (final f in elsewhere.take(6)) _FrequencyTile(
              state: state,
              frequency: f,
              onPlay: _play,
              onFind: () => _findOnline(context, f),
              onRelink: () => _relink(context, f),
            ),
          ],
        ],
      ),
    );
  }

  String _provinceName(String id) {
    for (final p in provinces) {
      if (p.id == id) return p.name;
    }
    return id;
  }

  Widget _directory(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final list = [
      for (final f in state.fmFrequencies)
        if (_province == null || f.place == _province) f,
    ]..sort((a, b) {
        final p = a.place.compareTo(b.place);
        if (_province == null && a.place != b.place) {
          if (a.place == 'kabul') return -1;
          if (b.place == 'kabul') return 1;
          return p;
        }
        return a.mhz.compareTo(b.mhz);
      });
    final playable = list.where((f) => state.channelOf(f) != null).length;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelTitle(
            'د څپو لېست',
            subtitle:
                '${list.length} څپې · $playable یې انلاین پلی کېږي · سرچینې: worldradiomap، UNAMA، Wikipedia',
            trailing: _provincePicker(context),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in list)
                _FreqChip(
                  frequency: f,
                  playable: state.channelOf(f) != null,
                  selected: (f.mhz - state.tunerMhz).abs() < 0.05,
                  showPlace: _province == null,
                  placeName: _provinceName(f.place),
                  onTap: () {
                    if (_province != null && f.place != _province) {
                      setState(() => _province = f.place);
                    }
                    _tune(f.mhz, autoplay: true);
                  },
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'یادونه: ټیلیفون او کمپیوټر د FM څپې پخپله نه شي اخیستلی. اپ هر سټېشن د هغه له انټرنېټي سټریم سره تړي، نو چې څپه وټاکئ، همغه سټېشن آنلاین پلی کېږي.',
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------- satellite

  List<Widget> _sat(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final q = _satQuery;
    final list = q == null
        ? [
            for (final f in state.satFrequencies)
              if (_satellite == null || f.place == _satellite) f,
          ]
        : state.satMatching(q, satellite: _satellite);
    // Group channels by transponder.
    final groups = <String, List<Frequency>>{};
    for (final f in list) {
      groups.putIfAbsent('${f.place}|${f.mhzText}|${f.pol}', () => []).add(f);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        final fa = groups[a]!.first, fb = groups[b]!.first;
        final s = fa.place.compareTo(fb.place);
        return s != 0 ? s : fa.mhz.compareTo(fb.mhz);
      });
    return [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('ټول سټلایټونه'),
                  selected: _satellite == null,
                  onSelected: (_) => setState(() => _satellite = null),
                ),
                for (final s in satellites)
                  ChoiceChip(
                    label: Text('${s.name} · ${s.position}'),
                    selected: _satellite == s.id,
                    onSelected: (_) => setState(() => _satellite = s.id),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _satInput,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                isDense: true,
                hintText: 'فریکونسي ولیکئ، لکه 10762 H یا 11220 V 27500',
                prefixIcon: const Icon(Icons.satellite_alt_rounded),
                suffixIcon: _satQuery == null
                    ? null
                    : IconButton(
                        tooltip: 'پاک یې کړه',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() {
                          _satInput.clear();
                          _satQuery = null;
                        }),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onChanged: (v) => setState(() => _satQuery = parseSat(v)),
              onSubmitted: (v) {
                final sq = parseSat(v);
                setState(() => _satQuery = sq);
                if (sq == null) {
                  _snack('لکه 10762 H ولیکئ: فریکونسي (MHz) او قطبیت H یا V');
                  return;
                }
                final hits = state.satMatching(sq, satellite: _satellite);
                for (final f in hits) {
                  final c = state.channelOf(f);
                  if (c != null) {
                    _play(c);
                    return;
                  }
                }
                if (hits.isEmpty) {
                  _snack('دا فریکونسي په لېست کې نشته. «نوې څپه ثبت کړه» ووهئ.');
                }
              },
            ),
            const SizedBox(height: 10),
            Text(
              'ډش او رسیور ته اړتیا نشته: هر چینل چې دلته وګورئ، د انټرنېټ له لارې پلی کېږي. دا لېست هغو کسانو ته هم ګټور دی چې ډش لري او غواړي خپل رسیور تنظیم کړي.',
              style: t.bodySmall,
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (keys.isEmpty)
        Panel(
          child: Column(
            children: [
              const Icon(Icons.satellite_alt_outlined, size: 36),
              const SizedBox(height: 8),
              const Text('په دې فریکونسي کوم چینل نه دی ثبت.'),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _registerSat(context),
                icon: const Icon(Icons.add_rounded),
                label: const Text('دا فریکونسي ثبت کړه'),
              ),
            ],
          ),
        ),
      for (final k in keys) ...[
        _transponder(context, groups[k]!),
        const SizedBox(height: 12),
      ],
      Text(
        'سرچینې: KingOfSat (۲۰۲۶ دسمبر)، tolo.tv. سټلایټ فریکونسي ځینې وختونه بدلېږي؛ که کوم چینل مو په رسیور کې ونه موند، یې په همدې ځای کې بیا ثبت کړئ.',
        style: t.bodySmall,
      ),
    ];
  }

  Widget _transponder(BuildContext context, List<Frequency> items) {
    final f = items.first;
    Satellite? sat;
    for (final s in satellites) {
      if (s.id == f.place) sat = s;
    }
    final dark = isDark(context);
    final color = f.pol == 'H' ? 0 : 3;
    return Panel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.pastel(color, dark),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    f.label,
                    style: numeralStyle(
                      size: 17,
                      color: AppColors.pastelInk(color, dark),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  [
                    if (sat != null) '${sat.name} ${sat.position}',
                    ?f.system,
                    f.pol == 'H' ? 'افقي' : 'عمودي',
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (!f.confirmed)
                Tooltip(
                  message: 'زاړه یا متضاد معلومات: سرچینه ${f.source}',
                  child: const Icon(Icons.help_outline_rounded, size: 18),
                ),
            ],
          ),
          const SizedBox(height: 6),
          for (final x in items)
            _FrequencyTile(
              state: state,
              frequency: x,
              onPlay: _play,
              onFind: null,
              onRelink: () => _relink(context, x),
              showLabel: false,
            ),
        ],
      ),
    );
  }

  // --------------------------------------------------- dialogs and sheets

  Future<void> _registerFm(BuildContext context, {double? mhz}) async {
    final result = await showDialog<_FmForm>(
      context: context,
      builder: (_) => _RegisterFmDialog(
        mhz: mhz ?? state.tunerMhz,
        province: _province ?? 'kabul',
      ),
    );
    if (result == null || !context.mounted) return;
    _snack('څپه ثبتېږي او سټریم یې لټول کېږي…');
    final (f, c) = await state.registerFrequency(
      band: Band.fm,
      mhz: result.mhz,
      name: result.name,
      latin: result.latin,
      place: result.province,
      streamUrl: result.url,
    );
    if (!mounted) return;
    setState(() => _province = f.place);
    state.setTuner(f.mhz);
    if (c != null) {
      _snack('${f.label} ثبت شوه: «${c.name}» پلی کېږي.');
      _play(c);
    } else {
      _snack(
        '${f.label} ثبت شوه، خو سټریم یې پیدا نه شو. «آنلاین ولټوه» یا «سټریم بدل کړه» ووهئ.',
      );
    }
  }

  Future<void> _registerSat(BuildContext context) async {
    final result = await showDialog<_SatForm>(
      context: context,
      builder: (_) => _RegisterSatDialog(
        satellite: _satellite ?? satellites.first.id,
        query: _satQuery,
      ),
    );
    if (result == null || !context.mounted) return;
    final (f, c) = await state.registerFrequency(
      band: Band.satellite,
      mhz: result.mhz,
      name: result.name,
      place: result.satellite,
      pol: result.pol,
      symbolRate: result.symbolRate,
      streamUrl: result.url,
    );
    if (!mounted) return;
    setState(() {
      _satellite = f.place;
      _satQuery = SatQuery(f.mhz, f.pol, null);
      _satInput.text = '${f.mhzText} ${f.pol ?? ''}'.trim();
    });
    if (c != null) {
      _snack('${f.label} ثبت شوه: «${c.name}» پلی کېږي.');
      _play(c);
    } else {
      _snack(
        '${f.label} ثبت شوه. د دې چینل سټریم پیدا نه شو؛ «سټریم بدل کړه» ووهئ او یو چینل یا د سټریم لینک وټاکئ.',
      );
    }
  }

  Future<void> _findOnline(BuildContext context, Frequency f) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _OnlineSearchSheet(
        state: state,
        frequency: f,
        onChosen: (c) {
          state.adoptForFrequency(f, c);
          Navigator.of(context).pop();
          _snack('«${c.name}» له ${f.label} سره وتړل شو.');
          _play(c);
        },
      ),
    );
  }

  Future<void> _relink(BuildContext context, Frequency f) async {
    final c = await showModalBottomSheet<Channel>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PickChannelSheet(
        state: state,
        frequency: f,
      ),
    );
    if (c == null || !mounted) return;
    state.adoptForFrequency(f, c);
    _snack('${f.label} اوس «${c.name}» پلی کوي.');
    _play(c);
  }
}

// ======================================================================

/// One frequency: name, place, source; play when linked, else search.
class _FrequencyTile extends StatelessWidget {
  const _FrequencyTile({
    required this.state,
    required this.frequency,
    required this.onPlay,
    required this.onFind,
    required this.onRelink,
    this.showLabel = true,
  });

  final AppState state;
  final Frequency frequency;
  final ValueChanged<Channel> onPlay;
  final VoidCallback? onFind;
  final VoidCallback onRelink;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final f = frequency;
    final c = state.channelOf(f);
    final t = Theme.of(context).textTheme;
    String place = f.place;
    for (final p in provinces) {
      if (p.id == f.place) place = p.name;
    }
    final detail = [
      if (showLabel) f.label,
      if (f.isFm) place,
      if (c != null && c.name != f.name) 'چینل: ${c.name}',
      f.source,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          if (c != null)
            ChannelLogo(c, size: 42)
          else
            CircleAvatar(
              radius: 21,
              child: Icon(f.isFm ? Icons.radio_rounded : Icons.tv_rounded),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        f.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleSmall,
                      ),
                    ),
                    if (!f.confirmed) ...[
                      const SizedBox(width: 4),
                      Tooltip(
                        message: 'زاړه یا متضاد معلومات',
                        child: Icon(
                          Icons.help_outline_rounded,
                          size: 15,
                          color: t.bodySmall?.color,
                        ),
                      ),
                    ],
                    if (f.custom) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.person_rounded, size: 15, color: t.bodySmall?.color),
                    ],
                  ],
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'نور',
            padding: EdgeInsets.zero,
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) {
              switch (v) {
                case 'relink':
                  onRelink();
                case 'find':
                  onFind?.call();
                case 'remove':
                  state.removeFrequency(f);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: 'relink',
                child: Text('سټریم بدل کړه (بل چینل وټاکه)'),
              ),
              if (onFind != null)
                const PopupMenuItem(value: 'find', child: Text('آنلاین ولټوه')),
              if (f.custom)
                const PopupMenuItem(value: 'remove', child: Text('دا څپه لرې کړه')),
            ],
          ),
          if (c != null)
            c.isTv
                ? IconButton.filled(
                    tooltip: 'وګوره',
                    onPressed: () => onPlay(c),
                    icon: const Icon(Icons.play_arrow_rounded),
                  )
                : PlayButton(state: state, channel: c, size: 40)
          else if (onFind != null)
            IconButton.filledTonal(
              tooltip: 'آنلاین ولټوه',
              onPressed: onFind,
              icon: const Icon(Icons.travel_explore_rounded),
            )
          else
            OutlinedButton(onPressed: onRelink, child: const Text('وتړه')),
        ],
      ),
    );
  }
}

class _FreqChip extends StatelessWidget {
  const _FreqChip({
    required this.frequency,
    required this.playable,
    required this.selected,
    required this.showPlace,
    required this.placeName,
    required this.onTap,
  });

  final Frequency frequency;
  final bool playable;
  final bool selected;
  final bool showPlace;
  final String placeName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = isDark(context);
    final bg = selected
        ? scheme.primary
        : playable
            ? AppColors.pastel(1, dark)
            : scheme.surface;
    final fg = selected
        ? Colors.white
        : playable
            ? AppColors.pastelInk(1, dark)
            : scheme.onSurface;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: playable || selected
            ? BorderSide.none
            : BorderSide(color: scheme.outline),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                frequency.mhzText,
                style: numeralStyle(size: 14, color: fg),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Text(
                  showPlace
                      ? '${frequency.name} · $placeName'
                      : frequency.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontSize: 13),
                ),
              ),
              if (playable) ...[
                const SizedBox(width: 4),
                Icon(Icons.play_circle_fill_rounded, size: 16, color: fg),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Horizontal FM scale 87.5–108 MHz with a needle; drag or tap to tune.
/// Dots above the scale mark frequencies that have a station.
class _FmDial extends StatelessWidget {
  const _FmDial({
    required this.mhz,
    required this.marks,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double mhz;
  final Set<double> marks;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  static const lo = 87.5;
  static const hi = 108.0;

  double _at(double dx, double width) {
    final v = lo + (dx / width).clamp(0.0, 1.0) * (hi - lo);
    return (v * 10).round() / 10;
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'FM ډایل',
      value: '${mhz.toStringAsFixed(1)} MHz',
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (d) => onChangeEnd(_at(d.localPosition.dx, w)),
              onHorizontalDragUpdate: (d) =>
                  onChanged(_at(d.localPosition.dx, w)),
              onHorizontalDragEnd: (_) => onChangeEnd(mhz),
              child: CustomPaint(
                size: Size(w, 64),
                painter: _DialPainter(
                  mhz: mhz,
                  marks: marks,
                  accent: AppColors.pastels[0],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.mhz, required this.marks, required this.accent});

  final double mhz;
  final Set<double> marks;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    const lo = _FmDial.lo, hi = _FmDial.hi;
    double x(double v) => (v - lo) / (hi - lo) * size.width;
    final base = size.height - 18;
    final tick = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1;
    final major = Paint()
      ..color = Colors.white70
      ..strokeWidth = 1.6;
    for (var i = 875; i <= 1080; i++) {
      final v = i / 10;
      final px = x(v);
      if (i % 10 == 0) {
        canvas.drawLine(Offset(px, base - 18), Offset(px, base), major);
        if (i % 20 == 0 || i == 1080) {
          final tp = TextPainter(
            text: TextSpan(
              text: '${i ~/ 10}',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontFamily: 'Manrope',
                fontWeight: FontWeight.w700,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          tp.paint(canvas, Offset(px - tp.width / 2, base + 4));
        }
      } else if (i % 5 == 0) {
        canvas.drawLine(Offset(px, base - 11), Offset(px, base), tick);
      } else if (i % 2 == 0) {
        canvas.drawLine(Offset(px, base - 6), Offset(px, base), tick);
      }
    }
    final dot = Paint()..color = accent;
    for (final m in marks) {
      canvas.drawCircle(Offset(x(m), base - 26), 2.6, dot);
    }
    final nx = x(mhz);
    final needle = Paint()
      ..color = const Color(0xFFFF4D6D)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(nx, 2), Offset(nx, base + 2), needle);
    canvas.drawCircle(Offset(nx, 4), 5, Paint()..color = const Color(0xFFFF4D6D));
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.mhz != mhz || old.marks.length != marks.length;
}

// ---------------------------------------------------------- register FM

class _FmForm {
  const _FmForm(this.mhz, this.province, this.name, this.latin, this.url);

  final double mhz;
  final String province;
  final String name;
  final String latin;
  final String url;
}

class _RegisterFmDialog extends StatefulWidget {
  const _RegisterFmDialog({required this.mhz, required this.province});

  final double mhz;
  final String province;

  @override
  State<_RegisterFmDialog> createState() => _RegisterFmDialogState();
}

class _RegisterFmDialogState extends State<_RegisterFmDialog> {
  late final _freq = TextEditingController(text: widget.mhz.toStringAsFixed(1));
  final _name = TextEditingController();
  final _latin = TextEditingController();
  final _url = TextEditingController();
  late String _province = widget.province;
  String? _error;

  @override
  void dispose() {
    for (final c in [_freq, _name, _latin, _url]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final mhz = parseFm(_freq.text);
    if (mhz == null) {
      setState(() => _error = 'له 87.5 تر 108.0 پورې یوه څپه ولیکئ');
      return;
    }
    Navigator.of(context).pop(
      _FmForm(mhz, _province, _name.text, _latin.text, _url.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('نوې FM څپه ثبت کړه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _freq,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'څپه (MHz)',
                  hintText: '105.2',
                  suffixText: 'FM',
                  errorText: _error,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _province,
                decoration: const InputDecoration(labelText: 'ولایت'),
                items: [
                  for (final p in provinces)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (v) => setState(() => _province = v ?? _province),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'د سټېشن نوم (اختیاري)',
                  hintText: 'لکه: د لوګر ملي راډیو',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _latin,
                decoration: const InputDecoration(
                  labelText: 'نوم په انګلیسي (اختیاري، د لټون لپاره)',
                  hintText: 'Radio Logar',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'د سټریم لینک (اختیاري)',
                  hintText: 'https://…',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'که لینک نه وي، اپ پخپله سټریم لټوي: لومړی په خپل لېست کې د نوم له مخې، بیا په همدې څپه، بیا په radio-browser.info کې.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('لغوه'),
        ),
        FilledButton(onPressed: _submit, child: const Text('ثبت او پلی کړه')),
      ],
    );
  }
}

// --------------------------------------------------- register satellite

class _SatForm {
  const _SatForm(
    this.satellite,
    this.mhz,
    this.pol,
    this.symbolRate,
    this.name,
    this.url,
  );

  final String satellite;
  final double mhz;
  final String pol;
  final int? symbolRate;
  final String name;
  final String url;
}

class _RegisterSatDialog extends StatefulWidget {
  const _RegisterSatDialog({required this.satellite, this.query});

  final String satellite;
  final SatQuery? query;

  @override
  State<_RegisterSatDialog> createState() => _RegisterSatDialogState();
}

class _RegisterSatDialogState extends State<_RegisterSatDialog> {
  late final _freq = TextEditingController(
    text: widget.query == null ? '' : widget.query!.mhz.toStringAsFixed(0),
  );
  late final _sr = TextEditingController(
    text: widget.query?.symbolRate?.toString() ?? '27500',
  );
  final _name = TextEditingController();
  final _url = TextEditingController();
  late String _satellite = widget.satellite;
  late String _pol = widget.query?.pol == 'V' ? 'V' : 'H';
  String? _error;

  @override
  void dispose() {
    for (final c in [_freq, _sr, _name, _url]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final q = parseSat('${_freq.text} $_pol');
    if (q == null) {
      setState(() => _error = 'فریکونسي په MHz ولیکئ، لکه 10762');
      return;
    }
    if (_name.text.trim().isEmpty && _url.text.trim().isEmpty) {
      setState(() => _error = 'د چینل نوم یا د سټریم لینک ولیکئ');
      return;
    }
    Navigator.of(context).pop(
      _SatForm(
        _satellite,
        q.mhz,
        _pol,
        int.tryParse(westernDigits(_sr.text.trim())),
        _name.text,
        _url.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('د سټلایټ چینل ثبت کړه'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _satellite,
                decoration: const InputDecoration(labelText: 'سټلایټ'),
                items: [
                  for (final s in satellites)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text('${s.name} ${s.position}'),
                    ),
                ],
                onChanged: (v) => setState(() => _satellite = v ?? _satellite),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _freq,
                      autofocus: true,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'فریکونسي (MHz)',
                        hintText: '10762',
                        errorText: _error,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'H', label: Text('H')),
                      ButtonSegment(value: 'V', label: Text('V')),
                    ],
                    selected: {_pol},
                    onSelectionChanged: (s) => setState(() => _pol = s.first),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _sr,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'سمبول ریټ (Symbol rate)',
                  hintText: '27500',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'د چینل نوم',
                  hintText: 'لکه: Tolo News',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'د سټریم لینک (اختیاري)',
                  hintText: 'https://….m3u8',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'اپ د نوم له مخې همدا چینل په خپل لېست کې پیدا کوي او پلی کوي. که نه وي، یو لینک ورکړئ یا وروسته «سټریم بدل کړه» ووهئ.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('لغوه'),
        ),
        FilledButton(onPressed: _submit, child: const Text('ثبت او پلی کړه')),
      ],
    );
  }
}

// ------------------------------------------------------------- sheets

/// Online search (radio-browser.info) for the stream of a frequency.
class _OnlineSearchSheet extends StatefulWidget {
  const _OnlineSearchSheet({
    required this.state,
    required this.frequency,
    required this.onChosen,
  });

  final AppState state;
  final Frequency frequency;
  final ValueChanged<Channel> onChosen;

  @override
  State<_OnlineSearchSheet> createState() => _OnlineSearchSheetState();
}

class _OnlineSearchSheetState extends State<_OnlineSearchSheet> {
  late final _query = TextEditingController(
    text: widget.frequency.latin.isNotEmpty
        ? widget.frequency.latin
        : widget.frequency.name,
  );
  List<Channel>? _results;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() => _busy = true);
    final r = await widget.state.searchOnline(
      _query.text,
      frequency: widget.frequency.label,
    );
    if (!mounted) return;
    setState(() {
      _results = r;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final results = _results;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        18 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.frequency.label} — سټریم آنلاین ولټوه',
              style: t.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'په radio-browser.info کې د نوم له مخې لټون. هر یو وازمویئ (▶)، بیا «همدا» ووهئ چې له دې څپې سره وتړل شي.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _query,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  onPressed: _search,
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (_busy) const LinearProgressIndicator(),
            Expanded(
              child: results == null
                  ? const SizedBox.shrink()
                  : results.isEmpty
                      ? const EmptyState(
                          icon: Icons.travel_explore_rounded,
                          title: 'څه پیدا نه شول',
                          message:
                              'نوم په بل ډول ولیکئ (لکه په انګلیسي)، یا که د سټریم لینک لرئ، څپه له لینک سره ثبت کړئ.',
                        )
                      : ListenableBuilder(
                          listenable: widget.state,
                          builder: (context, _) => ListView(
                            children: [
                              for (final c in results)
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: PlayButton(
                                    state: widget.state,
                                    channel: c,
                                    size: 38,
                                  ),
                                  title: Text(c.name),
                                  subtitle: Text(
                                    [
                                      if (c.region == Region.inside) 'افغانستان',
                                      if (!c.verified) 'شاید کار ونه کړي',
                                      Uri.tryParse(c.streamUrl ?? '')?.host ?? '',
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  trailing: FilledButton.tonal(
                                    onPressed: () => widget.onChosen(c),
                                    child: const Text('همدا'),
                                  ),
                                ),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Choose which catalogue channel a frequency plays.
class _PickChannelSheet extends StatefulWidget {
  const _PickChannelSheet({required this.state, required this.frequency});

  final AppState state;
  final Frequency frequency;

  @override
  State<_PickChannelSheet> createState() => _PickChannelSheetState();
}

class _PickChannelSheetState extends State<_PickChannelSheet> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final f = widget.frequency;
    final pool = f.isFm ? widget.state.radio : widget.state.all;
    final list = pool.where((c) => c.matches(_q)).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        18 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${f.label} — ${f.name}',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'هغه چینل وټاکئ چې دا څپه یې خپروي.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            TextField(
              autofocus: false,
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'لټون…',
                prefixIcon: const Icon(Icons.search_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final c in list)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: ChannelLogo(c, size: 40),
                      title: Text(c.name),
                      subtitle: Text(c.latinName),
                      trailing: f.channelId == c.id
                          ? const Icon(Icons.check_circle_rounded)
                          : null,
                      onTap: () => Navigator.of(context).pop(c),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
