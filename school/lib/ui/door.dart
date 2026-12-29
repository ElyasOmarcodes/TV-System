import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/teacher.dart';
import 'home.dart';
import 'kit.dart';
import 'look.dart';
import 'scope.dart';

/// Inside, or still at the door.
class Door extends StatefulWidget {
  const Door({super.key});

  @override
  State<Door> createState() => _DoorState();
}

class _DoorState extends State<Door> with WidgetsBindingObserver {
  late final Teacher _teacher = Scope.of(context).teacher;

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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _teacher,
        builder: (context, _) => !_teacher.linked
            ? const _Entrance()
            // Before the server has answered: whoever has no code is the owner.
            : (_teacher.me?.isOwner ?? _teacher.keep.code.value.isEmpty)
                ? const OwnerHome()
                : const WorkerHome(),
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

  @override
  Widget build(BuildContext context) {
    final c = Look.of(context);
    final top = MediaQuery.paddingOf(context).top;
    return PopScope(
      canPop: _who == _Who.nobody,
      onPopInvokedWithResult: (popped, _) => popped ? null : _be(_Who.nobody),
      child: Scaffold(
        body: ListView(padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom), children: [
          Blackboard(
            top: top + 10,
            above: Row(children: [
              const Mark(size: 52, onBoard: true),
              const SizedBox(width: 12),
              Expanded(child: Text(programName, style: Look.title(18, color: Look.chalkDim))),
            ]),
            say: 'سمّاع ته زموږ ژبه ور زده کړئ',
            more: 'تاسو غږ راوړئ او متن یې سم کړئ. سمّاع له تاسو زده کوي.',
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: switch (_who) {
                  _Who.nobody => [
                      Text('تاسو څوک یاست؟', style: Look.title(18, color: c.ink)),
                      const SizedBox(height: 12),
                      Entry(Icons.mail_outline_rounded, 'زه بلل شوی یم', 'مدیر راته یوه بلنه رالېږلې ده', key: const Key('i-worker'), onTap: () => _be(_Who.worker)),
                      const SizedBox(height: 10),
                      Entry(Icons.workspace_premium_outlined, 'زه مدیر یم', 'دا ښوونځی زما دی', key: const Key('i-owner'), onTap: () => _be(_Who.owner)),
                    ],
                  _Who.worker => [
                      _back('خپله بلنه دلته ولیکئ', c),
                      Text('د مدیر ټول پیغام هم دلته پېسټ کولای شئ.', style: Look.text(16.5, color: c.dim)),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('invite'),
                        controller: _code,
                        autofocus: true,
                        textDirection: TextDirection.ltr,
                        autocorrect: false,
                        enableSuggestions: false,
                        minLines: 1,
                        maxLines: 3,
                        style: Look.title(17, color: c.ink),
                        decoration: const InputDecoration(hintText: 'name-class.ABCDE-FGHJK', hintTextDirection: TextDirection.ltr),
                      ),
                      const SizedBox(height: 16),
                      KeyButton('ننوځئ', key: const Key('join'), icon: Icons.login_rounded, busy: _busy, onPressed: _go),
                    ],
                  _Who.owner => [
                      _back('ستاسو د Hugging Face کیلي', c),
                      Text('خپل «Read» ټوکن دلته کېږدئ. یوازې په همدې وسیله کې ساتل کېږي.', style: Look.text(16.5, color: c.dim)),
                      const SizedBox(height: 14),
                      TextField(
                        key: const Key('owner-token'),
                        controller: _token,
                        obscureText: true,
                        textDirection: TextDirection.ltr,
                        autocorrect: false,
                        enableSuggestions: false,
                        style: Look.title(17, color: c.ink),
                        decoration: const InputDecoration(hintText: 'hf_…', hintTextDirection: TextDirection.ltr),
                      ),
                      const SizedBox(height: 16),
                      KeyButton('ننوځئ', key: const Key('join'), icon: Icons.login_rounded, busy: _busy, onPressed: _go),
                      const SizedBox(height: 10),
                      KeyButton('ټوکن نه لرم، نوی یې جوړ کړئ',
                          icon: Icons.open_in_new_rounded,
                          kind: KeyKind.plain,
                          onPressed: () =>
                              launchUrl(Uri.parse('https://huggingface.co/settings/tokens/new?tokenType=read'), mode: LaunchMode.externalApplication)),
                    ],
                }
                  ..addAll([
                    if (_said != null) Notice(_said, good: true),
                    if (_trouble != null) Notice(_trouble),
                  ])),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _back(String title, Look c) => Row(children: [
        IconButton(tooltip: 'بېرته', onPressed: _busy ? null : () => _be(_Who.nobody), icon: const Icon(Icons.arrow_back_rounded)),
        Expanded(child: Text(title, style: Look.title(18, color: c.ink))),
      ]);
}
