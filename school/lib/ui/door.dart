import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/teacher.dart';
import 'kit.dart';
import 'look.dart';
import 'mark.dart';
import 'motion.dart';
import 'scope.dart';
import 'shell.dart';
import 'strength.dart';
import 'words.dart';

/// Inside, or still at the door.
class Door extends StatefulWidget {
  const Door({super.key});

  @override
  State<Door> createState() => _DoorState();
}

class _DoorState extends State<Door> with WidgetsBindingObserver {
  late final Teacher _teacher = Scope.of(context).teacher;
  late final _strength = Strength(_teacher.keep);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Where nothing may move there is nothing to judge.
    if (Look.of(context).motion) _strength.begin(View.of(context));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_teacher.refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_teacher.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _strength.end();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _teacher,
        builder: (context, _) {
          // Before the server has answered: whoever has no code is the owner.
          final leads = _teacher.me?.leads ?? _teacher.keep.code.value.isEmpty;
          return AnimatedSwitcher(
            duration: Duration(milliseconds: Look.of(context).motion ? 520 : 0),
            switchInCurve: Curves.easeOutCubic,
            child: !_teacher.linked ? const _Entrance() : Shell(key: ValueKey(leads), leads: leads),
          );
        },
      );
}

enum _Who { nobody, worker, owner }

/// Who are you? Then only the one thing that person needs.
class _Entrance extends StatefulWidget {
  const _Entrance();

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance> {
  late final Teacher _teacher = Scope.of(context).teacher;
  final _code = TextEditingController();
  late final _token = TextEditingController(text: _teacher.keep.token.value);
  _Who _who = _Who.nobody;
  bool _busy = false;
  bool _hidden = true;
  String? _trouble;
  String? _said;

  @override
  void dispose() {
    _code.dispose();
    _token.dispose();
    super.dispose();
  }

  void _be(_Who who) => setState(() {
        _who = who;
        _trouble = null;
      });

  Future<void> _go() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _trouble = _said = null;
    });
    void say(String s) {
      if (mounted) setState(() => _said = s);
    }

    final wrong = _who == _Who.owner ? await _teacher.joinAsOwner(_token.text, say: say) : await _teacher.join(_code.text, say: say);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _said = null;
      _trouble = wrong;
    });
  }

  Widget _hero(BuildContext context, Look l, {required bool wide}) => Silk(
        colors: l.accent.silk,
        shape: wide ? Look.round(44) : const RoundedSuperellipseBorder(borderRadius: BorderRadius.vertical(bottom: Radius.circular(48))),
        child: Padding(
          padding: EdgeInsets.fromLTRB(28, (wide ? 28 : 34) + MediaQuery.paddingOf(context).top, 28, 34),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min, children: [
            Row(children: [
              const Mark(size: 58, white: true),
              const SizedBox(width: 14),
              Expanded(child: Text(programName, style: l.title.copyWith(color: Colors.white, fontSize: 18))),
            ]),
            if (wide) const Spacer() else const SizedBox(height: 46),
            Rise(1, child: Text('سمّاع ته زموږ\nژبه ور زده کړئ', style: l.huge.copyWith(color: Colors.white, fontSize: wide ? 46 : 35, height: 1.45))),
            const SizedBox(height: 10),
            Rise(3, child: Text('تاسو غږ راوړئ او متن یې سم کړئ.\nسمّاع له تاسو زده کوي.', style: l.body.copyWith(color: Colors.white, fontSize: 17))),
            if (wide) const Spacer(),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), wide = MediaQuery.sizeOf(context).width >= 900;
    final ask = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 480),
      child: Grow(
        child: Swap(
          Column(key: ValueKey(_who), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            ..._ask(l),
            if (_said != null) Padding(padding: const EdgeInsets.only(top: 14), child: Notice(_said, tone: Tone.sky)),
            Padding(padding: EdgeInsets.only(top: _trouble == null ? 0 : 14), child: Notice(_trouble)),
          ]),
          align: Alignment.topCenter,
        ),
      ),
    );
    return PopScope(
      canPop: _who == _Who.nobody,
      onPopInvokedWithResult: (popped, _) => popped ? null : _be(_Who.nobody),
      child: Scaffold(
        body: Ground(
          child: wide
              ? Row(children: [
                  Expanded(flex: 6, child: Padding(padding: const EdgeInsets.all(18), child: _hero(context, l, wide: true))),
                  Expanded(flex: 5, child: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(32), child: ask))),
                ])
              : ListView(padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom), children: [
                  _hero(context, l, wide: false),
                  Padding(padding: const EdgeInsets.fromLTRB(18, 26, 18, 0), child: Center(child: ask)),
                ]),
        ),
      ),
    );
  }

  List<Widget> _ask(Look l) {
    Widget who(IconData icon, Tone tone, String title, String text, Key key, _Who w, int i) => Rise(
          i,
          child: Leaf(
            key: key,
            round: 30,
            pad: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            onTap: () => _be(w),
            child: Row(children: [
              Gem(icon, tone, size: 58),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: l.head.copyWith(fontSize: 19)),
                  Text(text, style: l.body.copyWith(color: l.dim)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: l.faint),
            ]),
          ),
        );
    Widget back(String title, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Dot(Icons.arrow_back_rounded, tip: 'بېرته', onTap: _busy ? null : () => _be(_Who.nobody)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: l.head),
                Text(text, style: l.body.copyWith(color: l.dim)),
              ]),
            ),
          ]),
        );
    return switch (_who) {
      _Who.nobody => [
          Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 14), child: Text('تاسو څوک یاست؟', style: l.head)),
          who(Icons.waving_hand_rounded, Tone.coral, 'زه بلل شوی یم', 'مدیر راته بلنه رالېږلې ده', const Key('i-worker'), _Who.worker, 2),
          const SizedBox(height: 14),
          who(Icons.workspace_premium_rounded, Tone.violet, 'زه مدیر یم', 'دا ښوونځی زما دی', const Key('i-owner'), _Who.owner, 4),
        ],
      _Who.worker => [
          back('خپله بلنه دلته ولیکئ', 'د مدیر ټول پیغام هم دلته پېسټ کولای شئ.'),
          TextField(
            key: const Key('invite'),
            controller: _code,
            autofocus: true,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            enableSuggestions: false,
            minLines: 1,
            maxLines: 3,
            style: l.title.copyWith(fontSize: 18),
            decoration: InputDecoration(fillColor: l.card, hintText: 'name-class.ABCDE-FGHJK', hintTextDirection: TextDirection.ltr),
          ),
          const SizedBox(height: 16),
          Cta('ننوځئ', key: const Key('join'), icon: Icons.login_rounded, busy: _busy, onTap: _go),
        ],
      _Who.owner => [
          back('ستاسو د Hugging Face کیلي', 'خپل «Read» ټوکن دلته کېږدئ. یوازې په همدې وسیله کې ساتل کېږي.'),
          TextField(
            key: const Key('owner-token'),
            controller: _token,
            obscureText: _hidden,
            textDirection: TextDirection.ltr,
            autocorrect: false,
            enableSuggestions: false,
            style: l.title.copyWith(fontSize: 18),
            decoration: InputDecoration(
              fillColor: l.card,
              hintText: 'hf_…',
              hintTextDirection: TextDirection.ltr,
              suffixIcon: IconButton(tooltip: _hidden ? 'وښایه' : 'پټ کړه', onPressed: () => setState(() => _hidden = !_hidden), icon: Icon(_hidden ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: l.dim)),
            ),
          ),
          const SizedBox(height: 16),
          Cta('ننوځئ', key: const Key('join'), icon: Icons.login_rounded, busy: _busy, onTap: _go),
          const SizedBox(height: 10),
          Cta('ټوکن نه لرم، نوی یې جوړ کړئ',
              icon: Icons.open_in_new_rounded, kind: Kind.plain, onTap: () => launchUrl(Uri.parse('https://huggingface.co/settings/tokens/new?tokenType=read'), mode: LaunchMode.externalApplication)),
        ],
    };
  }
}
