import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/channel.dart';
import '../app/gemini_check.dart';
import '../app/scope.dart';
import '../app/settings.dart';
import '../captions/engines/model_router.dart';
import '../captions/engines/sammaa_server.dart';
import '../captions/engines/second_ear.dart';
import '../captions/hub.dart';
import '../captions/policy.dart';
import 'brand.dart';
import 'listenable.dart';
import 'add_station.dart';
import 'glass.dart';
import 'theme.dart';
import 'widgets.dart';

const appVersion = '1.1';

class _Topic {
  const _Topic(this.title, this.text, this.icon, this.cards);
  final String title;
  final String text;
  final IconData icon;
  final List<Widget> Function(Settings s) cards;
}

final _topics = <_Topic>[
  _Topic('کیلي او ماډلونه', 'د کپشن موډل، او د متن موډل چې املا سموي', Icons.key_rounded, (s) => [_WriterCard(s), _WriterSettings(s)]),
  _Topic('ژوندی متن', 'دقت، د متن اندازه، سندرې', Icons.subtitles_rounded, (s) => [_TextCard(s), _AccuracyCard(s)]),
  _Topic('غږ او ویډیو', 'کیفیت او د انټرنېټ کارول', Icons.high_quality_rounded, (s) => [_VideoCard(s)]),
  _Topic('خبرداري', 'غږ، د ثبت ځای', Icons.notifications_rounded, (s) => [_AlertsCard(s)]),
  _Topic('بڼه او حس', 'رنګ، ښیښه، لړزه', Icons.palette_rounded, (s) => [_LookCard(s)]),
  _Topic('خپل سټېشنونه', 'نوم، FM څپه، پته، رسیور', Icons.add_link_rounded, (_) => const [_CustomChannels()]),
  _Topic('ظرفیت', 'په یو وخت کې څو چینلونه؟', Icons.speed_rounded, (_) => const [_CapacityCard()]),
  _Topic('د اپ په اړه', 'نسخه، لېست، معرفي', Icons.info_rounded, (_) => const [_About()]),
];

/// Settings by subject: a list of subjects, and one open at a time (beside
/// the list on a wide window, as its own page on a phone).
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  int _open = 0;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return LayoutBuilder(builder: (context, box) {
      final two = box.maxWidth >= 820;
      Widget row(int i) {
        final x = _topics[i];
        final on = two && i == _open;
        return Material(
          color: two ? Colors.transparent : Palette.of(context).glass,
          shape: GlassBorder(radius: 26, dark: Palette.of(context).dark, strength: two ? 0 : 1),
          child: ListTile(
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(26))),
            selected: on,
            selectedColor: scheme.primary,
            contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 3, 12, 3),
            leading: Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: pastelFor(x.title, Palette.of(context).dark), borderRadius: BorderRadius.circular(14)),
              child: Icon(x.icon, size: 22, color: pastelInkFor(x.title, Palette.of(context).dark)),
            ),
            title: Text(x.title, style: on ? t.titleSmall?.copyWith(color: scheme.primary, fontWeight: FontWeight.w800) : t.titleSmall),
            subtitle: Text(x.text, style: t.bodySmall),
            trailing: two ? null : const Icon(Icons.chevron_right_rounded),
            onTap: () => two
                ? setState(() => _open = i)
                : Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _TopicPage(x))),
          ),
        );
      }

      final list = ListView(padding: EdgeInsets.fromLTRB(14, 14, 14, 14 + bottom), children: [
        const PageTitle('تنظیمات'),
        const SizedBox(height: 12),
        if (two)
          Panel(
            radius: 34,
            padding: const EdgeInsets.all(8),
            child: DropColumn(selected: _open, children: [
              for (var i = 0; i < _topics.length; i++) SizedBox(height: 72, child: Center(child: row(i))),
            ]),
          )
        else
          for (var i = 0; i < _topics.length; i++) Padding(padding: const EdgeInsets.only(bottom: 8), child: row(i)),
      ]);
      if (!two) return list;
      return Row(children: [
        SizedBox(width: 320, child: list),
        Expanded(
          child: _Cards(key: ValueKey(_open), _topics[_open].cards(s)),
        ),
      ]);
    });
  }
}

class _TopicPage extends StatelessWidget {
  const _TopicPage(this.topic);
  final _Topic topic;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(topic.title)),
        body: SafeArea(top: false, child: _Cards(topic.cards(AppScope.of(context).settings))),
      );
}

class _Cards extends StatelessWidget {
  const _Cards(this.cards, {super.key});
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 24), children: [
        for (final c in cards)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(padding: const EdgeInsets.only(bottom: 12), child: c),
            ),
          ),
      ]);
}

/// A switch bound to a setting.
class _Switch extends StatelessWidget {
  const _Switch(this.value, this.title, this.text);
  final ValueNotifier<bool> value;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: value,
        builder: (context, v, _) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(text),
          value: v,
          onChanged: (x) => value.value = x,
        ),
      );
}

class _TextCard extends StatelessWidget {
  const _TextCard(this.s);
  final Settings s;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Section(title: 'لیدل', icon: Icons.format_size_rounded, children: [
      ValueListenableBuilder<double>(
        valueListenable: s.captionSize,
        builder: (context, v, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('د متن اندازه', style: t.titleSmall)),
            Tag('${v.round()}', latin: true),
          ]),
          Slider(value: v.clamp(14, 40), min: 14, max: 40, divisions: 13, onChanged: (x) => s.captionSize.value = x),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(color: Palette.of(context).accentSoft, borderRadius: BorderRadius.circular(18)),
            child: Text.rich(
              TextSpan(children: [
                const TextSpan(text: 'د کابل هوا '),
                TextSpan(text: 'نن', style: TextStyle(color: Palette.of(context).dark ? AppColors.saffron : AppColors.saffronInk)),
                TextSpan(
                    text: ' ورېځنه ده',
                    style: TextStyle(color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.32))),
              ]),
              style: TextStyle(fontSize: v, height: 1.6, fontWeight: FontWeight.w700),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 6),
      _Switch(s.autoCaptions, 'د هر چینل سره پخپله پیل شي', 'چینل چې پرانیزئ، متن یې هم ورسره پیلېږي.'),
      _Switch(s.showAhead, 'راتلونکې کلمې په خړ رنګ ښکاره کړه', 'متن له غږ څخه مخکې چمتو وي؛ کلمه چې وویل شي، روښانه کېږي.'),
    ]);
  }
}

class _AlertsCard extends StatefulWidget {
  const _AlertsCard(this.s);
  final Settings s;

  @override
  State<_AlertsCard> createState() => _AlertsCardState();
}

class _AlertsCardState extends State<_AlertsCard> {
  late final _store = AppScope.of(context).alerts;
  late Future<int> _size = _store.files.size();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Section(title: 'خبرداري', icon: Icons.notifications_rounded, children: [
      _Switch(widget.s.alertSound, 'د هر خبرداري سره غږ', 'بېړني خبرداري لړزه هم لري.'),
      const SizedBox(height: 6),
      FutureBuilder<int>(
        future: _size,
        builder: (context, f) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('ثبت شوي فایلونه'),
          subtitle: Text('${_store.all.length} خبرداري · ${((f.data ?? 0) / 1048576).toStringAsFixed(1)} MB'),
          trailing: OutlinedButton(
            onPressed: () {
              _store.clear();
              setState(() => _size = Future.delayed(const Duration(seconds: 9), _store.files.size));
              toast(context, 'پاک شول؛ 📌 ساتل شوي پاتې دي');
            },
            child: const Text('پاک کړئ'),
          ),
        ),
      ),
      if (_store.files.dir case final d?) SelectableText(d, textDirection: TextDirection.ltr, style: t.bodySmall),
    ]);
  }
}

/// How many channels at once, and what sets the limit.
class _CapacityCard extends StatelessWidget {
  const _CapacityCard();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    Widget row(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: t.titleSmall),
                Text(text, style: t.bodySmall?.copyWith(height: 1.7)),
              ]),
            ),
          ]),
        );
    return _Section(title: 'په یو وخت کې څو چینلونه؟', icon: Icons.speed_rounded, children: [
      LiveBuilder(
        listenable: ObservableListenable(app.hub),
        builder: (context, _) {
          final n = app.hub.sessions.length;
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('$n', style: t.headlineMedium?.copyWith(fontFamily: 'Manrope')),
              Text('  له ${CaptionHub.maxSessions} څخه اوس لیکل کېږي', style: t.bodyMedium),
            ]),
            const SizedBox(height: 8),
            LinearProgressIndicator(value: n / CaptionHub.maxSessions, minHeight: 8, borderRadius: BorderRadius.circular(8)),
          ]);
        },
      ),
      const SizedBox(height: 10),
      row(Icons.volume_up_rounded, 'اورېدل: ۱ چینل', 'غږ د یوه چینل اورېدل کېږي، چې خبرې سره ګډې نه شي. نور یې یوازې لیکل کېږي.'),
      row(
          Icons.subtitles_rounded,
          'لیکل: تر ${CaptionHub.maxSessions} چینلونو',
          app.settings.writer.value == CaptionWriter.sammaa
              ? 'د سمّاع سره یې حد ستاسو د سرور چټکتیا ټاکي: که متن وروسته پاتې کېږي، یو چینل بند کړئ.'
              : 'حد یې د Gemini وړیا کیلي ټاکي، نه ستاسو وسیله: په ازموینو کې یوې وړیا کیلي ۸ همغږي ژوندي لیکنې وساتلې، نهمه یې ونه منله.'),
      row(Icons.network_check_rounded, 'انټرنېټ', 'هره راډیو ۰٫۰۵–۰٫۱۳ Mbit/s، هر تلویزیون چې یوازې لیکل کېږي، تر ټولو ټیټ کیفیت راوړي. اته چینلونه: شاوخوا ۱٫۱ Mbit/s.'),
      row(Icons.memory_rounded, 'سپارښتنه', 'کمپیوټر: تر ۸ پورې (شاوخوا ۶۵۰ MB حافظه). نوی موبایل: ۴. زوړ یا سست موبایل: ۱–۲ (د موبایل شمېرې اټکل دي).'),
    ]);
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.icon, this.trailing});

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          if (icon != null) ...[
            Container(
              width: 34,
              height: 34,
              decoration: DropDecoration(scheme.primary, dark: Palette.of(context).dark, radius: 12),
              child: Icon(icon, size: 19, color: scheme.primary),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          ?trailing,
        ]),
        const SizedBox(height: 12),
        ...children,
      ]),
    );
  }
}

/// Our own model, or Gemini.
class _WriterCard extends StatelessWidget {
  const _WriterCard(this.s);
  final Settings s;

  @override
  Widget build(BuildContext context) => _Section(title: 'د کپشن موډل: غږ څوک لیکي؟', icon: Icons.edit_note_rounded, children: [
        ValueListenableBuilder<CaptionWriter>(
          valueListenable: s.writer,
          builder: (context, w, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GlassSegments<CaptionWriter>(
              segments: const [
                ButtonSegment(value: CaptionWriter.sammaa, label: Text('سمّاع'), icon: Icon(Icons.graphic_eq_rounded)),
                ButtonSegment(value: CaptionWriter.gemini, label: Text('Google Gemini'), icon: Icon(Icons.auto_awesome_rounded)),
              ],
              selected: {w},
              onSelectionChanged: (v) => s.writer.value = v.first,
            ),
            const SizedBox(height: 10),
            Text(
              switch (w) {
                CaptionWriter.sammaa =>
                  'زموږ خپل موډل، چې ستاسو په Hugging Face کې چلېږي. د Google کیلي نه غواړي. لا زده کړه کوي، نو تر Gemini زیاتې تېروتنې کوي.',
                CaptionWriter.gemini => 'د Google موډلونه، د وړیا API کیلي سره.',
              },
              style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
            ),
          ]),
        ),
      ]);
}

/// What the chosen writer needs.
class _WriterSettings extends StatelessWidget {
  const _WriterSettings(this.s);
  final Settings s;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<CaptionWriter>(
        valueListenable: s.writer,
        builder: (context, w, _) => switch (w) {
          CaptionWriter.sammaa => Column(children: [const _ServerCard(), const SizedBox(height: 12), _TextModelCard(s)]),
          CaptionWriter.gemini => const Column(children: [_KeyCard(), SizedBox(height: 12), _ModelsCard()]),
        },
      );
}

/// Who corrects what our own model wrote.
class _TextModelCard extends StatelessWidget {
  const _TextModelCard(this.s);
  final Settings s;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<TextModel>(
        valueListenable: s.textModel,
        builder: (context, m, _) => Column(children: [
          _Section(title: 'د متن موډل: املا څوک سموي؟', icon: Icons.spellcheck_rounded, children: [
            GlassSegments<TextModel>(
              segments: const [
                ButtonSegment(value: TextModel.gemini, label: Text('Google Gemini'), icon: Icon(Icons.auto_awesome_rounded)),
                ButtonSegment(value: TextModel.none, label: Text('هېڅوک'), icon: Icon(Icons.block_rounded)),
              ],
              selected: {m},
              onSelectionChanged: (v) => s.textModel.value = v.first,
            ),
            const SizedBox(height: 10),
            Text(
              switch (m) {
                TextModel.gemini =>
                  'سمّاع غږ اوري او لیکي؛ Gemini یوازې د هغه لیکلی متن لولي او املایي تېروتنې یې سموي. غږ Google ته نه ځي، نو لږ مصرف لري. '
                      'که کیلي نه وي یا حد یې پوره شي، د سمّاع متن پر خپل حال پاتې کېږي.',
                TextModel.none => 'د سمّاع متن لکه څنګه چې لیکل شوی، هماغسې پاتې کېږي.',
              },
              style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
            ),
            Text('بدلون په راتلونکي ځل چې ژوندی متن پیلېږي، کار کوي.', style: Theme.of(context).textTheme.labelSmall),
          ]),
          if (m == TextModel.gemini) ...const [SizedBox(height: 12), _KeyCard(), SizedBox(height: 12), _ModelsCard(textOnly: true)],
        ]),
      );
}

/// Opens the national radio with its live text.
void _tryOnRadio(BuildContext context) {
  final app = AppScope.of(context);
  final c = app.catalog.byId('radio-rta') ?? app.catalog.byId('radio-bbc-pashto');
  if (c == null) return;
  if (!app.hub.isOn(c.id)) {
    final err = app.toggleCaptions(c);
    if (err != null) return toast(context, err);
  }
  app.player.play(c);
  Navigator.of(context).popUntil((r) => r.isFirst);
  app.tab.value = Tabs.home;
}

/// How a check ended (nothing while [message] is null).
class _Outcome extends StatelessWidget {
  const _Outcome(this.message, {this.ok = false});
  final String? message;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final color = ok ? AppColors.ok : Theme.of(context).colorScheme.error;
    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.enter,
      alignment: AlignmentDirectional.topStart,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: color.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(14)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(ok ? Icons.check_circle_rounded : Icons.error_rounded, color: color),
                  const SizedBox(width: 10),
                  Expanded(child: SelectableText(message!, style: Theme.of(context).textTheme.bodyMedium)),
                ]),
              ),
            ),
    );
  }
}

/// A field for a key, hidden until it is asked for.
class _SecretField extends StatefulWidget {
  const _SecretField({required this.controller, required this.hint, required this.onChanged});
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  State<_SecretField> createState() => _SecretFieldState();
}

class _SecretFieldState extends State<_SecretField> {
  bool _show = false;

  @override
  Widget build(BuildContext context) => TextField(
        controller: widget.controller,
        obscureText: !_show,
        autocorrect: false,
        enableSuggestions: false,
        textDirection: TextDirection.ltr,
        style: const TextStyle(fontFamily: 'Manrope'),
        onChanged: (v) => widget.onChanged(v.trim()),
        decoration: InputDecoration(
          hintText: widget.hint,
          hintTextDirection: TextDirection.ltr,
          prefixIcon: const Icon(Icons.vpn_key_outlined),
          suffixIcon: IconButton(
            tooltip: _show ? 'پټ' : 'ښکاره',
            icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded),
            onPressed: () => setState(() => _show = !_show),
          ),
        ),
      );
}

const _busyMark = SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2));

/// The server of our own model: its token, and where it is.
class _ServerCard extends StatefulWidget {
  const _ServerCard();

  @override
  State<_ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends State<_ServerCard> {
  late final Settings _s = AppScope.of(context).settings;
  late final _token = TextEditingController(text: _s.serverToken.value);
  late final _address = TextEditingController(text: _s.server.value);
  bool _busy = false;
  bool _ok = false;
  String? _message;

  @override
  void dispose() {
    _token.dispose();
    _address.dispose();
    super.dispose();
  }

  /// Finds the server and asks it; one that sleeps gets time to wake up.
  Future<void> _connect() async {
    final app = AppScope.of(context);
    void say(String? message, {bool busy = true, bool ok = false}) {
      if (mounted) {
        setState(() {
          _message = message;
          _busy = busy;
          _ok = ok;
        });
      }
    }

    say(null);
    try {
      final address = await SammaaServer.find(_address.text, _token.text);
      if (!mounted) return;
      _address.text = address;
      final server = SammaaServer(address, token: _token.text);
      try {
        for (var tries = 0;; tries++) {
          try {
            final a = await server.about();
            _s.server.value = address;
            say('ونښلول شو. موډل: ${a.model}. په یو وخت تر ${math.min(a.channels, CaptionHub.maxSessions)} چینلونو لیکلی شي.',
                busy: false, ok: true);
            return unawaited(app.rewrite());
          } on SammaaError catch (e) {
            if (e.fatal || tries == 12 || !mounted) rethrow;
            say(e.message);
            await Future<void>.delayed(const Duration(seconds: 5));
          }
        }
      } finally {
        server.close();
      }
    } on SammaaError catch (e) {
      say(e.message, busy: false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Section(title: 'د سمّاع سرور', icon: Icons.graphic_eq_rounded, children: [
      Text(
        'اپ د چینل غږ ستاسو سرور ته لېږي او متن ترې اخلي. د Read ډول ټوکن پکار دی؛ هغه او پته یوازې په همدې وسیله کې ساتل کېږي.',
        style: t.bodySmall?.copyWith(height: 1.7),
      ),
      const SizedBox(height: 12),
      _SecretField(controller: _token, hint: 'hf_…', onChanged: (v) => _s.serverToken.value = v),
      const SizedBox(height: 10),
      TextField(
        controller: _address,
        autocorrect: false,
        enableSuggestions: false,
        keyboardType: TextInputType.url,
        textDirection: TextDirection.ltr,
        style: const TextStyle(fontFamily: 'Manrope'),
        decoration: const InputDecoration(hintText: 'پته: تشه یې پرېږدئ، پخپله یې مومي', prefixIcon: Icon(Icons.dns_outlined)),
      ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.icon(
          onPressed: _busy ? null : _connect,
          icon: _busy ? _busyMark : const Icon(Icons.link_rounded),
          label: const Text('ونښلوئ او وازمویئ'),
        ),
        ValueListenableBuilder<String>(
          valueListenable: _s.server,
          builder: (context, server, _) => OutlinedButton.icon(
            onPressed: server.isEmpty ? null : () => _tryOnRadio(context),
            icon: const Icon(Icons.radio_rounded),
            label: const Text('په ملي راډیو کې یې وګورئ'),
          ),
        ),
        TextButton.icon(
          onPressed: () => launchUrl(Uri.parse('https://huggingface.co/settings/tokens/new?tokenType=read'), mode: LaunchMode.externalApplication),
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('Read ټوکن جوړ کړئ'),
        ),
      ]),
      _Outcome(_message, ok: _ok),
    ]);
  }
}

class _KeyCard extends StatefulWidget {
  const _KeyCard();

  @override
  State<_KeyCard> createState() => _KeyCardState();
}

class _KeyCardState extends State<_KeyCard> {
  late final AppServices _app = AppScope.of(context);
  late final _ctrl = TextEditingController(text: _app.settings.apiKey.value);
  bool _busy = false;
  KeyCheck? _result;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _test() async {
    final k = _ctrl.text.trim();
    _app.settings.apiKey.value = k;
    setState(() {
      _busy = true;
      _result = null;
    });
    final r = await checkGeminiKey(k, const ['gemini-transcribe-live-1']);
    if (r.ok) {
      // Learn which models this key can use, for the cascade below.
      await ModelRouter.forKey(k).discover(force: true);
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _result = r;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = _result;
    return _Section(
      title: 'Gemini API کیلي',
      icon: Icons.key_rounded,
      children: [
        Text(
          'ژوندی متن د Google Gemini په مرسته جوړېږي. کیلي یوازې په همدې وسیله کې ساتل کېږي.',
          style: t.bodySmall,
        ),
        const SizedBox(height: 12),
        _SecretField(controller: _ctrl, hint: 'AIza…', onChanged: (v) => _app.settings.apiKey.value = v),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _busy ? null : _test,
            icon: _busy ? _busyMark : const Icon(Icons.check_circle_outline_rounded),
            label: const Text('کیلي وازمویئ'),
          ),
          OutlinedButton.icon(
            onPressed: _ctrl.text.trim().isEmpty ? null : () => _tryOnRadio(context),
            icon: const Icon(Icons.radio_rounded),
            label: const Text('په ملي راډیو کې یې وګورئ'),
          ),
          TextButton.icon(
            onPressed: () =>
                launchUrl(Uri.parse('https://aistudio.google.com/apikey'), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('وړیا کیلي واخلئ'),
          ),
        ]),
        _Outcome(r == null ? null : (r.ok ? 'کیلي سمه ده. لاندې د ماډلونو لېست وګورئ.' : r.message), ok: r?.ok ?? false),
      ],
    );
  }
}

class _AccuracyCard extends StatelessWidget {
  const _AccuracyCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ValueListenableBuilder<CaptionWriter>(
      valueListenable: s.writer,
      builder: (context, w, _) => _Section(title: 'دقت', icon: Icons.verified_rounded, children: [
        if (w == CaptionWriter.gemini) ..._gemini(t),
        _Switch(s.nearLive, 'ژوندۍ خپرونې ته نږدې', switch (w) {
          CaptionWriter.gemini =>
            'بند (دقیق): غږ شاوخوا ۳۵ ثانیې وروسته اورېدل کېږي، نو سم شوی متن له غږ مخکې چمتو وي. چالان: شاوخوا ۱۴ ثانیې؛ متن لږ وروسته سمېږي.',
          CaptionWriter.sammaa =>
            'بند (دقیق): غږ شاوخوا ۳۰ ثانیې وروسته اورېدل کېږي، نو موډل اوږدې جملې یو ځای اوري او متن له غږ مخکې چمتو وي. چالان: شاوخوا ۱۴ ثانیې؛ تېروتنې لږ زیاتېږي.',
        }),
        _scope(),
        ValueListenableBuilder<bool>(
          valueListenable: s.skipSongs,
          builder: (context, v, _) => SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('سندرې مه لیکئ'),
            subtitle: const Text('یوازې خالصه موسیقي پرېښودل کېږي؛ د موسیقۍ سره خبرې (خبرونه) بیا هم لیکل کېږي.'),
            value: v,
            onChanged: (x) => s.skipSongs.value = x,
          ),
        ),
        Text('بدلون په راتلونکي ځل چې ژوندی متن پیلېږي، کار کوي.', style: t.labelSmall),
      ]),
    );
  }

  /// How Gemini writes.
  List<Widget> _gemini(TextTheme t) => [
        ValueListenableBuilder<EngineMode>(
          valueListenable: s.engineMode,
          builder: (context, mode, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GlassSegments<EngineMode>(
              segments: const [
                ButtonSegment(value: EngineMode.auto, label: Text('دقیق'), icon: Icon(Icons.verified_rounded)),
                ButtonSegment(value: EngineMode.live, label: Text('یوازې ژوندی'), icon: Icon(Icons.bolt_rounded)),
                ButtonSegment(value: EngineMode.clips, label: Text('کلپونه'), icon: Icon(Icons.segment_rounded)),
              ],
              selected: {mode},
              onSelectionChanged: (v) => s.engineMode.value = v.first,
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: Motion.medium,
              child: Text(
                key: ValueKey(mode),
                switch (mode) {
                  EngineMode.auto =>
                    'سپارښتنه: غږ دوه ځله اورېدل کېږي. ژوندی موډل کلمه په کلمه لیکي؛ دویم موډل هره برخه له مخکینیو او '
                        'وروستیو خبرو سره یو ځای اوري او کلمې، ویناوال او ټلیفوني غږونه سم ټاکي. سمې شوې کرښې ✓ نښه لري.',
                  EngineMode.live =>
                    'یوازې ژوندی لیکل (Gemini Live): تر ټولو چټک، خو املا یې نه سمېږي.',
                  EngineMode.clips =>
                    'خبرې په وقفو کې ټوټه کېږي او هره ټوټه قوي موډل ته ځي. ۳–۸ ثانیې ځنډ؛ کلمه په کلمه نه ښکاري.',
                },
                style: t.bodySmall?.copyWith(height: 1.7),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 4),
      ];

  Widget _scope() => ValueListenableBuilder<CheckScope>(
        valueListenable: s.checkScope,
        builder: (context, v, _) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('ټول چینلونه وڅېړل شي'),
          subtitle: const Text('بند وي: یوازې هغه چینل چې اورېدل کېږي، چې د کیلي حد وسپمول شي.'),
          value: v == CheckScope.all,
          onChanged: (x) => s.checkScope.value = x ? CheckScope.all : CheckScope.heard,
        ),
      );
}

/// The ranked model cascade of the key: which model is used now, which
/// rest and until when.
class _ModelsCard extends StatelessWidget {
  const _ModelsCard({this.textOnly = false});

  /// Only those that correct a text: our own model does the hearing.
  final bool textOnly;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<String>(
      valueListenable: app.settings.apiKey,
      builder: (context, key, _) {
        if (key.trim().isEmpty) {
          return const _Section(
            title: 'ماډلونه',
            icon: Icons.layers_rounded,
            children: [Text('کیلي ورکړئ، بیا به دلته د هغې ټول ماډلونه د ځواک په ترتیب ښکاره شي.')],
          );
        }
        final router = ModelRouter.forKey(key.trim());
        return LiveBuilder(
          listenable: ObservableListenable(router),
          builder: (context, _) => _Section(
            title: 'ماډلونه',
            icon: Icons.layers_rounded,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'نوي ماډلونه ولټوئ',
                onPressed: () => router.discover(force: true),
                icon: const Icon(Icons.travel_explore_rounded),
              ),
              IconButton(
                tooltip: 'ټول بیا وازمویئ (دمه پای ته ورسوئ)',
                onPressed: router.wakeAll,
                icon: const Icon(Icons.restart_alt_rounded),
              ),
            ]),
            children: [
              Text(
                'تر ټولو قوي موډل لومړی کارېږي. چې حد یې ختم شي، بل یې ځای نیسي، او چې د هغه حد بېرته خلاص شي، '
                'بېرته هغه ته ورګرځي — تر وروستي موډل پورې.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
              ),
              const SizedBox(height: 12),
              if (textOnly) _ModelGroup('د متن سمون', router.status(ModelUse.clip), asrIdle: true) else ...[
              _ModelGroup('ژوندی لیکل', router.status(ModelUse.live)),
              const SizedBox(height: 10),
              _ModelGroup('دویم اورېدل (کلمې، ویناوال، ټلیفون)', router.status(ModelUse.ear)),
              _DayQuota(router.status(ModelUse.ear).fold(0, (n, m) => n + m.today)),
              const SizedBox(height: 10),
              ValueListenableBuilder<EngineMode>(
                valueListenable: app.settings.engineMode,
                // The check corrects a draft: a speech-to-text-only model
                // cannot, so it serves only the clips mode.
                builder: (context, mode, _) => _ModelGroup(
                  'سمون (له غږ سره پرتله)',
                  router.status(ModelUse.clip),
                  asrIdle: mode != EngineMode.clips,
                ),
              ),
              ],
            ],
          ),
        );
      },
    );
  }
}

/// How much of the second ear's free day is used.
class _DayQuota extends StatelessWidget {
  const _DayQuota(this.used);
  final int used;

  @override
  Widget build(BuildContext context) {
    const all = SecondEar.freeADay;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LinearProgressIndicator(value: (used / all).clamp(0, 1), minHeight: 6, borderRadius: BorderRadius.circular(6)),
        const SizedBox(height: 6),
        Text(
          'نن $used له $all وړیا غوښتنو څخه کارول شوي. دا د یوه اورېدل کېدونکي چینل شاوخوا ۴ ساعته دي؛ '
          'بیا تر سبا پورې کرښې د لاندې ماډلونو په مرسته سمېږي.',
          style: t.labelSmall?.copyWith(height: 1.7),
        ),
      ]),
    );
  }
}

class _ModelGroup extends StatelessWidget {
  const _ModelGroup(this.title, this.models, {this.asrIdle = false});

  final String title;
  final List<ModelStatus> models;

  /// Speech-to-text-only models are not used now (they serve the clips mode).
  final bool asrIdle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final firstReady = models.indexWhere((m) => m.ready && !(asrIdle && m.info.asrOnly));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: t.labelLarge),
      const SizedBox(height: 6),
      Container(
        decoration: ShapeDecoration(color: Palette.of(context).glass, shape: GlassBorder(radius: 18, dark: Palette.of(context).dark)),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (var i = 0; i < models.length; i++)
            _ModelRow(models[i], rank: i + 1, inUse: i == firstReady, idle: asrIdle && models[i].info.asrOnly),
        ]),
      ),
    ]);
  }
}

class _ModelRow extends StatelessWidget {
  const _ModelRow(this.m, {required this.rank, required this.inUse, this.idle = false});

  final ModelStatus m;
  final int rank;
  final bool inUse;

  /// Not used in this mode (a speech-to-text-only model while lines are checked).
  final bool idle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final until = m.restingUntil;
    final (color, text) = idle
        ? (scheme.onSurfaceVariant, 'یوازې د کلپونو لپاره')
        : m.ready
        ? (inUse ? AppColors.ok : scheme.onSurfaceVariant, inUse ? 'اوس کارېږي' : 'چمتو')
        : (
            AppColors.warn,
            switch (m.reason) {
              RestReason.perMinute => 'د دقیقې حد · ${hourMinute(until!.toLocal())}',
              RestReason.perDay => 'د نن حد ختم · ${hourMinute(until!.toLocal())}',
              RestReason.notInPlan => 'په پلان کې نشته',
              RestReason.overloaded => 'بوخت · ${hourMinute(until!.toLocal())}',
              RestReason.removed => 'لرې شوی',
              RestReason.failing || null => 'ستونزه · ${hourMinute(until!.toLocal())}',
            }
          );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: Row(children: [
        SizedBox(
          width: 22,
          child: Text('$rank', style: t.labelSmall?.copyWith(fontFamily: 'Manrope', color: Palette.of(context).faint)),
        ),
        Expanded(
          child: Text(
            m.info.name,
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.bodySmall?.copyWith(
              fontFamily: 'Manrope',
              fontWeight: inUse ? FontWeight.w800 : FontWeight.w500,
              color: m.ready ? scheme.onSurface : scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 10),
        if (m.today > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: Tooltip(
              message: 'نن: ${m.today} غوښتنې، ${m.ok} بریالۍ'
                  '${m.lastLatency == null ? '' : ' · وروستی ځواب ${seconds(m.lastLatency!)}'}',
              child: Text('${m.ok}/${m.today}', style: t.labelSmall?.copyWith(fontFamily: 'Manrope')),
            ),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(99)),
          child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color, height: 1.4)),
        ),
      ]),
    );
  }
}

class _VideoCard extends StatelessWidget {
  const _VideoCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return _Section(
      title: 'د ویډیو کیفیت',
      icon: Icons.network_check_rounded,
      children: [
        ValueListenableBuilder<StreamQuality>(
          valueListenable: s.quality,
          builder: (context, q, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GlassSegments<StreamQuality>(
              segments: const [
                ButtonSegment(value: StreamQuality.auto, label: Text('اتومات')),
                ButtonSegment(value: StreamQuality.low, label: Text('ټیټ')),
                ButtonSegment(value: StreamQuality.high, label: Text('لوړ')),
                ButtonSegment(value: StreamQuality.audio, label: Text('یوازې غږ')),
              ],
              selected: {q},
              onSelectionChanged: (v) {
                s.quality.value = v.first;
                app.player.applyQuality();
              },
            ),
            const SizedBox(height: 10),
            AnimatedSwitcher(
              duration: Motion.medium,
              child: Text(
                key: ValueKey(q),
                switch (q) {
                  StreamQuality.auto =>
                    'منځنی کیفیت (شاوخوا 480p) پیلېږي؛ که انټرنېټ دوه ځله ودرېږي، پخپله ټیټ کیفیت ته ځي.',
                  StreamQuality.low => 'تر ټولو لږ ډېټا — سست یا ګران انټرنېټ ته.',
                  StreamQuality.high => 'تر ټولو ښه انځور؛ چټک انټرنېټ غواړي.',
                  StreamQuality.audio => 'ویډیو نه راځي، یوازې غږ — لکه راډیو؛ تر ټولو کمه ډېټا.',
                },
                style: Theme.of(context).textTheme.bodySmall?.copyWith(height: 1.7),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}

class _LookCard extends StatelessWidget {
  const _LookCard(this.s);

  final Settings s;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'بڼه او حس',
      icon: Icons.palette_outlined,
      children: [
        ValueListenableBuilder<ThemeMode>(
          valueListenable: s.themeMode,
          builder: (context, m, _) => GlassSegments<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('سیستم'), icon: Icon(Icons.brightness_auto_rounded)),
              ButtonSegment(value: ThemeMode.light, label: Text('روښانه'), icon: Icon(Icons.light_mode_rounded)),
              ButtonSegment(value: ThemeMode.dark, label: Text('تیاره'), icon: Icon(Icons.dark_mode_rounded)),
            ],
            selected: {m},
            onSelectionChanged: (v) => s.themeMode.value = v.first,
          ),
        ),
        const SizedBox(height: 8),
        _Switch(s.effects, 'ښیښه‌يي بڼه', 'د بار تر شا تت انځور. که موبایل مو زوړ یا سست وي، بند یې کړئ.'),
        _Switch(s.haptics, 'د ګوتې لاندې لړزه', 'د تڼیو سره سپکه لړزه (موبایل).'),
      ],
    );
  }
}

/// What the user added, by stream or by wave.
class _CustomChannels extends StatelessWidget {
  const _CustomChannels();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return _Section(
      title: 'خپل سټېشنونه',
      icon: Icons.add_link_rounded,
      children: [
        Text('یو راډیو یا تلویزیون د نوم، د FM څپې (لکه 105.7)، د جریان د پتې یا د خپلې وېبپاڼې له لارې زیات کړئ.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
                onPressed: () => showAddStation(context), icon: const Icon(Icons.add_rounded), label: const Text('سټېشن زیات کړئ')),
            OutlinedButton.icon(
                onPressed: () => showAddStation(context, receiver: true),
                icon: const Icon(Icons.sensors_rounded),
                label: const Text('د FM رسیور')),
          ]),
        ),
        ValueListenableBuilder<List<Channel>>(
          valueListenable: s.customChannels,
          builder: (context, list, _) => Column(children: [
            for (final c in list)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ChannelAvatar(c, size: 36),
                title: Text(c.name),
                subtitle: Text(c.waveOnly ? '${c.fm} — یوازې د څپې له لارې' : c.sources.first,
                    maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: c.waveOnly ? null : TextDirection.ltr),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  if (c.waveOnly)
                    IconButton(
                      tooltip: 'جریان یې ولټوئ',
                      icon: const Icon(Icons.travel_explore_rounded),
                      onPressed: () => showAddStation(context, station: c),
                    ),
                  IconButton(
                    tooltip: 'لرې کړئ',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () => s.customChannels.value = [...list]..remove(c),
                  ),
                ]),
              ),
          ]),
        ),
      ],
    );
  }
}

class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    return _Section(
      title: 'د اپ په اړه',
      icon: Icons.info_outline_rounded,
      children: [
        Text('$appName $appVersion — افغان تلویزیونونه او راډیوګانې، د ژوندي او سم شوي متن سره.', style: t.bodyMedium),
        const SizedBox(height: 4),
        ListenableBuilder(
          listenable: app.catalog,
          builder: (context, _) => Text(
            'د چینلونو لېست: ${app.catalog.updated} · ${app.catalog.channels.length} چینلونه',
            style: t.bodySmall,
          ),
        ),
        const SizedBox(height: 4),
        Text('د قرآن کریم متن: Tanzil Project — tanzil.net (CC BY 3.0) · د سټېشنونو لټون: radio-browser.info', style: t.bodySmall),
        if (app.transcriptDir != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: SelectableText('ژوندی متن دلته ساتل کېږي: ${app.transcriptDir}', style: t.bodySmall),
          ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: () async {
              final ok = await app.catalog.refresh(app.settings.prefs);
              if (context.mounted) toast(context, ok ? 'لېست نوی شو' : 'لېست همدا وروستی دی');
            },
            icon: const Icon(Icons.sync_rounded),
            label: const Text('د چینلونو لېست نوی کړئ'),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () {
              Navigator.of(context).popUntil((r) => r.isFirst);
              app.settings.introSeen.value = false;
            },
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: const Text('د اپ معرفي بیا وګورئ'),
          ),
        ),
      ],
    );
  }
}
