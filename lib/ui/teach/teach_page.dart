import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/scope.dart';
import '../../teach/teacher.dart';
import '../glass.dart';
import '../theme.dart';
import '../widgets.dart';
import 'owner_views.dart';
import 'parts.dart';
import 'work_view.dart';

/// Teaching our own model. Who was invited works here; the owner also
/// judges, invites, and orders the training.
class TeachPage extends StatefulWidget {
  const TeachPage({super.key});

  @override
  State<TeachPage> createState() => _TeachPageState();
}

enum _Place { review, people, training, work }

class _TeachPageState extends State<TeachPage> {
  late final AppServices _app = AppScope.of(context);
  late final Teacher _teacher = _app.teacher;
  _Place _place = _Place.review;

  @override
  void initState() {
    super.initState();
    _app.tab.addListener(_shown);
    if (_teacher.me == null) unawaited(_teacher.refresh());
  }

  @override
  void dispose() {
    _app.tab.removeListener(_shown);
    super.dispose();
  }

  void _shown() {
    if (_app.tab.value == Tabs.teach) unawaited(_teacher.refresh());
  }

  Future<void> _leave() async {
    final owner = _teacher.me?.isOwner ?? false;
    if (await sure(context, 'له ښوونځي ووځئ؟', owner ? 'هېڅ شی نه پاکېږي. بیا د خپل ټوکن په مرسته راتلای شئ.' : 'هېڅ شی نه پاکېږي. بیا به خپله بلنه ولیکئ.', 'وځم')) {
      _teacher.leave();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _teacher,
        builder: (context, _) {
          if (!_teacher.linked) return const _Join();
          final me = _teacher.me;
          final owner = me?.isOwner ?? _app.settings.teachCode.value.isEmpty;
          final toJudge = me?.toJudge ?? 0;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 8, 10),
                  child: PageTitle(
                    'ښوونه',
                    subtitle: me == null ? 'سمّاع ته زموږ ژبه ور زده کړئ' : (owner ? '${me.name} · مدیر' : 'سلام، ${me.name}!'),
                    trailing: IconButton(tooltip: 'وتل', onPressed: _leave, icon: const Icon(Icons.logout_rounded)),
                  ),
                ),
                if (owner)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: SizedBox(
                      width: double.infinity,
                      child: GlassSegments<_Place>(
                        segments: [
                          ButtonSegment(value: _Place.review, label: Text(toJudge > 0 ? 'کتنه ($toJudge)' : 'کتنه')),
                          const ButtonSegment(value: _Place.people, label: Text('کسان')),
                          const ButtonSegment(value: _Place.training, label: Text('روزنه')),
                          const ButtonSegment(value: _Place.work, label: Text('زما کار')),
                        ],
                        selected: {_place},
                        onSelectionChanged: (v) => setState(() => _place = v.first),
                      ),
                    ),
                  ),
                Expanded(
                  child: !owner
                      ? const WorkView()
                      : switch (_place) {
                          _Place.review => ReviewView(toPeople: () => setState(() => _place = _Place.people)),
                          _Place.people => const PeopleView(),
                          _Place.training => const TrainingView(),
                          _Place.work => const WorkView(),
                        },
                ),
              ]),
            ),
          );
        },
      );
}

/// Before anything else: an invitation, or being the owner.
class _Join extends StatefulWidget {
  const _Join();

  @override
  State<_Join> createState() => _JoinState();
}

class _JoinState extends State<_Join> {
  late final Teacher _teacher = AppScope.of(context).teacher;
  final _code = TextEditingController();
  late final _token = TextEditingController(text: _teacher.settings.serverToken.value);
  bool _owner = false;
  bool _busy = false;
  String? _trouble;
  String? _said;

  @override
  void dispose() {
    _code.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _go(Future<String?> Function(void Function(String) say) join) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _trouble = null;
      _said = null;
    });
    final wrong = await join((s) {
      if (mounted) setState(() => _said = s);
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = null;
      _trouble = wrong;
    });
  }

  Widget _button(String text, VoidCallback go) => FilledButton(
        key: const Key('join'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
        onPressed: _busy ? null : go,
        child: _busy ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.6)) : Text(text),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final has = _teacher.settings.serverToken.value.trim().startsWith('hf_');
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(padding: EdgeInsets.fromLTRB(16, 20, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
          Center(
            child: Container(
              width: 84,
              height: 84,
              decoration: DropDecoration(scheme.primary, dark: Palette.of(context).dark, radius: 30),
              child: Icon(Icons.school_rounded, size: 42, color: scheme.primary),
            ),
          ),
          const SizedBox(height: 14),
          Text('سمّاع ته زموږ ژبه ور زده کړئ', textAlign: TextAlign.center, style: t.headlineSmall),
          const SizedBox(height: 4),
          Text('غږ راوړئ، متن یې سم کړئ. سمّاع له تاسو زده کوي.', textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(height: 1.7)),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: GlassSegments<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('بلنه لرم'), icon: Icon(Icons.mail_outline_rounded)),
                ButtonSegment(value: true, label: Text('زه مدیر یم'), icon: Icon(Icons.verified_user_outlined)),
              ],
              selected: {_owner},
              onSelectionChanged: (v) => setState(() {
                _owner = v.first;
                _trouble = null;
              }),
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!_owner) ...[
                Text('هغه بلنه دلته ولیکئ چې مدیر درلېږلې ده. ټول پیغام هم پېسټ کولای شئ.', style: t.bodyMedium?.copyWith(height: 1.7)),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('invite'),
                  controller: _code,
                  textDirection: TextDirection.ltr,
                  autocorrect: false,
                  enableSuggestions: false,
                  minLines: 1,
                  maxLines: 3,
                  style: const TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(hintText: 'name-class.ABCDE-FGHJK'),
                ),
                const SizedBox(height: 12),
                _button('ننوځئ', () => _go((say) => _teacher.join(_code.text, say: say))),
              ] else ...[
                Text(
                  has
                      ? 'ستاسو د Hugging Face ټوکن لا دمخه په دې اپ کې شته. یوازې تڼۍ ټک کړئ.'
                      : 'د خپل Hugging Face «Read» ټوکن دلته کېږدئ. یوازې په همدې وسیله کې ساتل کېږي.',
                  style: t.bodyMedium?.copyWith(height: 1.7),
                ),
                const SizedBox(height: 12),
                if (!has) ...[
                  TextField(
                    key: const Key('owner-token'),
                    controller: _token,
                    obscureText: true,
                    textDirection: TextDirection.ltr,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: const TextStyle(fontFamily: 'Manrope'),
                    decoration: const InputDecoration(hintText: 'hf_…', prefixIcon: Icon(Icons.key_rounded)),
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: () =>
                          launchUrl(Uri.parse('https://huggingface.co/settings/tokens/new?tokenType=read'), mode: LaunchMode.externalApplication),
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: const Text('Read ټوکن جوړ کړئ'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                _button('د مدیر په توګه ننوځئ', () => _go((say) => _teacher.joinAsOwner(_token.text, say: say))),
              ],
              if (_said != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_said!, textAlign: TextAlign.center, style: t.bodySmall)),
              Trouble(_trouble),
            ]),
          ),
        ]),
      ),
    );
  }
}
