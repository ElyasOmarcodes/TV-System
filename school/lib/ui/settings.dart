import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/class_room.dart';
import '../core/clip_sound.dart';
import '../core/teacher.dart';
import 'help.dart';
import 'kit.dart';
import 'look.dart';
import 'motion.dart';
import 'scope.dart';
import 'training.dart';
import 'words.dart';

Future<void> leaveClass(BuildContext context, Teacher teacher) async {
  final owner = teacher.me?.isOwner ?? false;
  if (await sure(context, 'له ښوونځي ووځئ؟', owner ? 'هېڅ شی نه پاکېږي. بیا په خپل ټوکن راتلای شئ.' : 'هېڅ شی نه پاکېږي. بیا به خپله بلنه ولیکئ.', 'وځم')) {
    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    teacher.leave();
  }
}

/// How it looks and sounds, and what holds for everybody in the class.
class SettingsBody extends StatefulWidget {
  const SettingsBody({super.key});

  @override
  State<SettingsBody> createState() => _SettingsBodyState();
}

class _SettingsBodyState extends State<SettingsBody> {
  late final Teacher _teacher = Scope.of(context).teacher;
  late final _k = _teacher.keep;
  Rules? _rules;

  @override
  void initState() {
    super.initState();
    if (_teacher.can('overview')) unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final o = await _teacher.room.overview();
      if (mounted) setState(() => _rules = o.rules);
    } on ClassError catch (_) {} // the rest of the page works without it
  }

  Future<void> _rule({double? goal, int? daily, String? notice, bool? radio}) async {
    Rules? r;
    if (await attempt(context, () async => r = await _teacher.room.setRules(goal: goal, daily: daily, notice: notice, radio: radio)) && mounted) {
      setState(() => _rules = r);
      unawaited(_teacher.refresh());
    }
  }

  Future<void> _notice() async {
    final v = await write(context, icon: Icons.campaign_rounded, tone: Tone.coral, title: 'ټولو ته پیغام', text: 'دا به د هر کارکوونکي په کور پاڼه کې ښکاري. تش یې پرېږدئ، نو پیغام لرې کېږي.', hint: 'لکه: نن د کندهار په لهجه غږونه راوړئ.',
        start: _rules?.notice ?? '', yes: 'وساتئ', lines: 3);
    if (v != null && mounted) await _rule(notice: v.trim());
  }

  Future<void> _number(String title, String text, int now, List<int> of, String Function(int) say, void Function(int) set) async {
    final got = await choose<int>(
      context,
      title: title,
      text: text,
      of: (context) => [
        Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 10, children: [for (final n in of) Chip2(say(n), on: n == now, onTap: () => Navigator.pop(context, n))]),
        const SizedBox(height: 6),
      ],
    );
    if (got != null) set(got);
  }

  /// What was found out about this device.
  String get _flow => switch (_k.flowBy.value) {
        'memory' || 'light' => 'دا وسیله یې په اسانۍ چلوي، نو پخپله روښانه شول',
        'heavy' => 'پر دې وسیله درنېږي، نو پخپله بند شول',
        'person' => 'تاسو پخپله ټاکلي دي',
        _ => 'پروګرام لا ګوري چې وسیله یې په اسانۍ چلوي که نه',
      };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([_teacher, _k.looks, _k.autoplay, _k.loop, _k.speed, _k.notebook, _k.flowBy]),
        builder: (context, _) {
          final l = Look.of(context), me = _teacher.me, owner = me?.isOwner ?? false, r = _rules;
          Widget turn(IconData icon, Tone tone, String title, String text, ValueNotifier<bool> v, {VoidCallback? by}) {
            void set(bool x) {
              by?.call();
              v.value = x;
            }

            return Row2(icon: icon, tone: tone, title: title, text: text, end: Switch(value: v.value, onChanged: set), onTap: () => set(!v.value));
          }

          return LayoutBuilder(builder: (context, box) {
            final side = box.maxWidth > 792 ? (box.maxWidth - 760) / 2 : 16.0;
            return ListView(padding: EdgeInsets.fromLTRB(side, topOf(context), side, under(context)), children: [
              Leaf(
                child: Row(children: [
                  Face(me?.name ?? '؟', size: 58),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(me?.name ?? '…', style: l.head),
                      Text(owner ? 'مدیر، ټول واک لرئ' : 'د ${me?.owner ?? ''} په ښوونځي کې ${roleOf(false, me?.rights ?? const {})}', style: l.body.copyWith(color: l.dim)),
                    ]),
                  ),
                  if (!owner && (me?.may(Right.trust) ?? false)) Icon(Icons.verified_rounded, color: Tone.sky.word(l), semanticLabel: 'باوري'),
                ]),
              ),
              const Part('بڼه'),
              Leaf(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('رڼا', style: l.label),
                  const SizedBox(height: 9),
                  Pick<String>(
                    value: _k.light.value,
                    of: const {'': ('پخپله', Icons.brightness_auto_rounded), 'light': ('روښانه', Icons.light_mode_rounded), 'dark': ('تیاره', Icons.dark_mode_rounded)},
                    onPick: (v) => _k.light.value = v,
                  ),
                  const SizedBox(height: 20),
                  Text('رنګ', style: l.label),
                  const SizedBox(height: 10),
                  Grid(least: 92, gap: 10, children: [for (final (i, a) in Accent.all.indexed) _AccentCard(a, on: _k.accent.value == i, onTap: () => _k.accent.value = i)]),
                  const SizedBox(height: 20),
                  Text('د لیکو اندازه', style: l.label),
                  Row(children: [
                    Text('الف', textScaler: TextScaler.noScaling, style: l.body.copyWith(fontSize: 14)),
                    Expanded(child: Slider(key: const Key('letters'), value: _k.letters.value, min: 0.85, max: 1.45, divisions: 6, onChanged: (v) => _k.letters.value = v)),
                    Text('الف', textScaler: TextScaler.noScaling, style: l.body.copyWith(fontSize: 23)),
                  ]),
                ]),
              ),
              const SizedBox(height: 14),
              Rows([turn(Icons.animation_rounded, Tone.violet, 'حرکتونه', 'پاڼې او تڼۍ نرمې خوځېږي', _k.motion), turn(Icons.water_rounded, Tone.orchid, 'بهېدونکي رنګونه', _flow, _k.flow, by: () => _k.flowBy.value = 'person')]),
              const Part('غږ'),
              Rows([
                turn(Icons.play_circle_rounded, Tone.sea, 'پخپله غږول', 'هره ټوټه چې راځي، سمدستي اورېدل کېږي', _k.autoplay),
                turn(Icons.repeat_rounded, Tone.sky, 'تکرار', 'هره ټوټه بیا بیا غږېږي', _k.loop),
                Row2(
                  icon: Icons.speed_rounded,
                  tone: Tone.amber,
                  title: 'چټکتیا',
                  text: 'د غږېدلو عادي چټکتیا',
                  end: Tag('${digits(_k.speed.value)}×', tone: Tone.amber),
                  onTap: () => _number('چټکتیا', 'ورو یې کړئ، نو سمول اسانېږي.', (_k.speed.value * 100).round(), [for (final s in ClipSound.speeds) (s * 100).round()], (n) => '${digits(n / 100)}×',
                      (n) => _k.speed.value = n / 100),
                ),
              ]),
              if (owner) ...[
                const Part('د ښوونځي قواعد'),
                if (r != null)
                  Rows([
                    Row2(
                      key: const Key('notice'),
                      icon: Icons.campaign_rounded,
                      tone: Tone.coral,
                      title: 'ټولو ته پیغام',
                      text: r.notice.isEmpty ? 'لا نشته' : r.notice,
                      onTap: _notice,
                    ),
                    Row2(
                      icon: Icons.flag_rounded,
                      tone: Tone.leaf,
                      title: 'د ورځې هدف',
                      text: 'هر کارکوونکی دې ${digits(r.daily)} دقیقې غږ راوړي',
                      onTap: () => _number('د ورځې هدف', 'هر کارکوونکی به یې پر خپله کړۍ ویني.', r.daily, const [5, 10, 15, 20, 30, 45, 60], (n) => '${digits(n)} دقیقې', (n) => _rule(daily: n)),
                    ),
                    Row2(
                      icon: Icons.school_rounded,
                      tone: Tone.violet,
                      title: 'د روزنې هدف',
                      text: 'په ${howMany(r.goal)} ساعتو نوي غږ روزنه پیلېږي',
                      onTap: () => _number('د روزنې هدف', 'چې دومره نوي ساعتونه ومنل شي، روزنه چمتو ده.', r.goal.round(), const [2, 5, 10, 15, 20, 30, 50], (n) => '${digits(n)} ساعته', (n) => _rule(goal: n.toDouble())),
                    ),
                    Row2(
                      icon: Icons.radio_rounded,
                      tone: Tone.sky,
                      title: 'راډیو د ټولو لپاره',
                      text: 'کارکوونکي هم د راډیو ټوټې سمولای شي',
                      end: Switch(value: r.radio, onChanged: (v) => _rule(radio: v)),
                      onTap: () => _rule(radio: !r.radio),
                    ),
                  ])
                else
                  const Notice('د دې قواعدو بدلول نوی سرور غواړي.', tone: Tone.sky),
                const SizedBox(height: 14),
                Rows([
                  Row2(icon: Icons.link_rounded, tone: Tone.sky, title: 'د کېګل نوټبوک', text: _k.notebook.value.isEmpty ? 'لینک یې لا نه دی ساتل شوی' : _k.notebook.value, onTap: () => askNotebook(context, _k)),
                  Row2(
                    icon: Icons.cloud_rounded,
                    tone: Tone.amber,
                    title: 'د Hugging Face سرور',
                    text: 'سرور په براوزر کې پرانیزئ',
                    onTap: () => launchUrl(Uri.parse('https://huggingface.co/spaces'), mode: LaunchMode.externalApplication),
                  ),
                ]),
              ],
              const Part('مرسته'),
              Rows([
                Row2(icon: Icons.help_rounded, tone: Tone.orchid, title: 'لارښود', text: 'هر څه څنګه کار کوي، په لنډه توګه', onTap: () => openPage<void>(context, const HelpPage())),
                Row2(
                  icon: Icons.info_rounded,
                  tone: Tone.slate,
                  title: programName,
                  text: 'نسخه ${digits('2.4')} · جوازونه',
                  onTap: () => showLicensePage(context: context, applicationName: programName, applicationVersion: '2.3.0'),
                ),
              ]),
              const SizedBox(height: 14),
              Rows([Row2(key: const Key('leave'), icon: Icons.logout_rounded, color: l.no, title: 'له ښوونځي وتل', onTap: () => leaveClass(context, _teacher))]),
            ]);
          });
        },
      );
}

class _AccentCard extends StatelessWidget {
  const _AccentCard(this.a, {required this.on, required this.onTap});
  final Accent a;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context);
    return Press(
      onTap: onTap,
      deep: 0.05,
      child: Semantics(
        selected: on,
        child: Column(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            height: 58,
            padding: EdgeInsets.all(on ? 4 : 0),
            decoration: ShapeDecoration(shape: Look.round(22, side: BorderSide(color: on ? a.key : Colors.transparent, width: 2.5))),
            child: DecoratedBox(
              decoration: ShapeDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: a.silk), shape: Look.round(on ? 17 : 22)),
              child: Center(child: on ? const Icon(Icons.check_rounded, color: Colors.white) : null),
            ),
          ),
          const SizedBox(height: 5),
          Text(a.name, maxLines: 1, style: l.small.copyWith(color: on ? l.ink : l.dim, fontWeight: on ? FontWeight.w600 : null)),
        ]),
      ),
    );
  }
}
