import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/class_room.dart';
import '../core/teacher.dart';
import 'bring.dart';
import 'home.dart';
import 'kit.dart';
import 'library.dart';
import 'lines.dart';
import 'look.dart';
import 'mark.dart';
import 'motion.dart';
import 'people.dart';
import 'files.dart';
import 'review.dart';
import 'scope.dart';
import 'settings.dart';
import 'training.dart';
import 'words.dart';

/// Every room of the program.
enum Place {
  home('کور', Icons.home_rounded, Tone.violet),
  review('کتنه', Icons.headphones_rounded, Tone.coral),
  correct('سمول', Icons.edit_note_rounded, Tone.violet),
  teach('زما ښوونه', Icons.mic_rounded, Tone.rose),
  library('کتابتون', Icons.library_music_rounded, Tone.leaf),
  lines('جملې', Icons.menu_book_rounded, Tone.amber),
  people('کسان', Icons.groups_rounded, Tone.sky),
  training('روزنه', Icons.rocket_launch_rounded, Tone.violet),
  trial('ازموینه', Icons.auto_awesome_rounded, Tone.orchid),
  settings('تنظیمات', Icons.settings_rounded, Tone.slate);

  const Place(this.title, this.icon, this.tone);
  final String title;
  final IconData icon;
  final Tone tone;
}

/// The frame around the rooms: a floating bar on a phone, a rail with all of
/// them on a wide screen.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.leads});

  /// The owner, or somebody who runs the school beside them.
  final bool leads;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final Teacher _teacher = Scope.of(context).teacher;
  Place _place = Place.home;

  /// Rooms of the phone's bar; the others are opened over it.
  List<Place> get _tabs => widget.leads ? const [Place.home, Place.review, Place.people, Place.training] : const [Place.home, Place.library, Place.trial, Place.settings];
  List<Place> get _rail => [
        Place.home,
        if (_teacher.may(Right.judge) || widget.leads) Place.review,
        if (widget.leads) Place.teach,
        Place.library,
        if (_teacher.may(Right.lines) || _teacher.me == null) Place.lines,
        if (_teacher.may(Right.people) || widget.leads) Place.people,
        if (_teacher.may(Right.train) || widget.leads) Place.training,
        Place.trial,
        Place.settings,
      ];

  bool get _wide => MediaQuery.sizeOf(context).width >= 900;

  void _go(Place p) {
    if (p == Place.correct) {
      unawaited(openPage<void>(context, const PiecesPage()).then((_) => _teacher.refresh()));
      return;
    }
    if (_wide || _tabs.contains(p)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      setState(() => _place = p);
      unawaited(_teacher.refresh());
      return;
    }
    unawaited(openPage<void>(context, _Room(p, _go)).then((_) => _teacher.refresh()));
  }

  @override
  Widget build(BuildContext context) {
    final wide = _wide;
    // From a wide window back to a small one.
    final place = (wide ? _rail : _tabs).contains(_place) ? _place : Place.home;
    final room = AnimatedSwitcher(
      duration: Duration(milliseconds: Look.of(context).motion ? 180 : 0),
      reverseDuration: Duration.zero, // the old room is gone at once: one page to draw, not two
      switchInCurve: Curves.easeOutCubic,
      child: KeyedSubtree(key: ValueKey(place), child: _body(place, _go)),
    );
    final head = _Head(place, leads: widget.leads, wide: wide, settings: () => _go(Place.settings));
    if (wide) {
      return Scaffold(
        body: Ground(
          tone: place == Place.home ? null : place.tone,
          child: Row(children: [
            _Rail(_rail, place, _go),
            Expanded(child: Under(tone: place == Place.home ? null : place.tone, head: head, body: room)),
          ]),
        ),
      );
    }
    final l = Look.of(context), low = MediaQuery.paddingOf(context).bottom;
    return PopScope(
      canPop: place == Place.home,
      onPopInvokedWithResult: (popped, _) => popped ? null : _go(Place.home),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: Ground(
          tone: place == Place.home ? null : place.tone,
          child: Stack(children: [
            // The lists reach under the bar and end above it.
            Positioned.fill(
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(padding: MediaQuery.paddingOf(context).copyWith(bottom: low + 92)),
                child: Under(tone: place == Place.home ? null : place.tone, head: head, body: room),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: low + 118,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [l.page, l.page.withValues(alpha: 0.86), l.page.withValues(alpha: 0)], stops: const [0, 0.42, 1])),
                ),
              ),
            ),
            Positioned(left: 14, right: 14, bottom: math.max(12, low + 4), child: _Bar(_tabs, place, _go, bring: () => bring(context, _teacher))),
          ]),
        ),
      ),
    );
  }
}

Widget _body(Place p, void Function(Place) go) => Builder(builder: (context) {
      final leads = Scope.of(context).teacher.me?.leads ?? Scope.of(context).teacher.keep.code.value.isEmpty;
      return switch (p) {
        Place.home => leads ? OwnerHome(go: go) : WorkerHome(go: go),
        Place.review => const ReviewBody(),
        Place.correct => const SizedBox(),
        Place.teach => WorkerHome(go: go, own: true),
        Place.library => const LibraryBody(start: Search()),
        Place.lines => const LinesBody(),
        Place.people => const PeopleBody(),
        Place.training => const TrainingBody(),
        Place.trial => const Center(child: SizedBox(width: 720, child: TryBody())),
        Place.settings => const SettingsBody(),
      };
    });

/// A room that was opened over the others, on a phone.
class _Room extends StatelessWidget {
  const _Room(this.p, this.go);
  final Place p;
  final void Function(Place) go;

  @override
  Widget build(BuildContext context) => Stage(p.title, tone: p.tone, icon: p.icon, wide: double.infinity, body: _body(p, (to) => to == p ? null : go(to)));
}

class _Head extends StatelessWidget {
  const _Head(this.place, {required this.leads, required this.wide, required this.settings});
  final Place place;
  final bool leads;
  final bool wide;
  final VoidCallback settings;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), teacher = Scope.of(context).teacher;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 26 : 16),
      child: Row(children: [
        if (!wide && place == Place.home) ...[const Mark(size: 42), const SizedBox(width: 11)],
        Expanded(
          child: Swap(
            Align(
              key: ValueKey(place),
              alignment: AlignmentDirectional.centerStart,
              child: Text(place == Place.home ? programName : place.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: place == Place.home && !wide ? l.title.copyWith(fontSize: 17.5) : l.huge.copyWith(fontSize: 24)),
            ),
            align: AlignmentDirectional.centerStart,
          ),
        ),
        ListenableBuilder(
          listenable: teacher,
          builder: (context, _) => teacher.trouble == null || teacher.me == null
              ? const SizedBox()
              : Tooltip(message: teacher.trouble, child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.cloud_off_rounded, color: l.wait, semanticLabel: teacher.trouble))),
        ),
        ValueListenableBuilder<String>(
          valueListenable: teacher.keep.light,
          builder: (context, _, _) => Dot(l.dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded, tip: l.dark ? 'روښانه' : 'تیاره', onTap: () => teacher.keep.light.value = l.dark ? 'light' : 'dark'),
        ),
        if (leads && !wide) ...[const SizedBox(width: 10), Dot(Icons.settings_rounded, key: const Key('settings'), tip: 'تنظیمات', onTap: settings)],
      ]),
    );
  }
}

/// How many things wait in a room.
int _waits(Place p, Me? me) => switch (p) { Place.review => me?.toJudge ?? 0, Place.teach || Place.correct => me?.open.clips ?? 0, _ => 0 };

/// The floating bar: a drop of colour flows to the room that is open, and in
/// the middle is the key for bringing something.
class _Bar extends StatelessWidget {
  const _Bar(this.tabs, this.at, this.go, {required this.bring});
  final List<Place> tabs;
  final Place at;
  final void Function(Place) go;
  final VoidCallback bring;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), me = Scope.of(context).teacher;
    final slots = <Place?>[tabs[0], tabs[1], null, tabs[2], tabs[3]];
    final i = slots.indexOf(at);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.1,
          child: Container(
            height: 72,
            decoration: ShapeDecoration(color: l.card, shape: Look.round(30, side: BorderSide(color: l.line.withValues(alpha: l.dark ? 1 : 0.5))), shadows: l.shade(null, 1.4)),
            child: LayoutBuilder(builder: (context, box) {
              final one = box.maxWidth / 5;
              return Stack(clipBehavior: Clip.none, children: [
                TweenAnimationBuilder<double>(
                  tween: Tween(end: i.toDouble()),
                  duration: Duration(milliseconds: l.motion ? 460 : 0),
                  curve: Curves.easeInOutCubicEmphasized,
                  builder: (context, x, _) {
                    // Between two rooms the drop is drawn long.
                    final off = (x - x.round()).abs() * 2, w = 54 + 26 * off, h = 34 - 9 * off;
                    return PositionedDirectional(
                      start: one * (x + 0.5) - w / 2,
                      top: 10 + (34 - h) / 2,
                      width: w,
                      height: h,
                      child: DecoratedBox(decoration: ShapeDecoration(color: at.tone.veil(l), shape: const StadiumBorder())),
                    );
                  },
                ),
                Row(children: [
                  for (final p in slots)
                    Expanded(
                      child: p == null
                          ? Center(
                              child: Press(
                                key: const Key('bring'),
                                label: 'ښوونه پیل کړئ',
                                onTap: bring,
                                deep: 0.1,
                                child: Silk(colors: l.accent.silk, shape: Look.round(22), child: const SizedBox.square(dimension: 56, child: Icon(Icons.add_rounded, size: 34, color: Colors.white))),
                              ),
                            )
                          : Semantics(
                              button: true,
                              selected: p == at,
                              child: InkResponse(
                                key: Key('tab-${p.name}'),
                                radius: 40,
                                onTap: () => go(p),
                                child: Padding(
                                  padding: const EdgeInsets.only(top: 13),
                                  child: Column(children: [
                                    ListenableBuilder(
                                      listenable: me,
                                      builder: (context, _) => Stack(clipBehavior: Clip.none, children: [
                                        AnimatedScale(
                                          scale: p == at ? 1.08 : 1,
                                          duration: const Duration(milliseconds: 260),
                                          curve: Curves.easeOutBack,
                                          child: Icon(p.icon, size: 27, color: p == at ? p.tone.word(l) : l.dim),
                                        ),
                                        if (_waits(p, me.me) > 0) PositionedDirectional(top: -7, start: 15, child: Badge2(_waits(p, me.me))),
                                      ]),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(p.title, maxLines: 1, overflow: TextOverflow.fade, softWrap: false, style: l.small.copyWith(fontSize: 11.5, height: 1.3, color: p == at ? p.tone.word(l) : l.dim, fontWeight: p == at ? FontWeight.w600 : FontWeight.w400)),
                                  ]),
                                ),
                              ),
                            ),
                    ),
                ]),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

/// All rooms beside the page, on a wide screen.
class _Rail extends StatelessWidget {
  const _Rail(this.rooms, this.at, this.go);
  final List<Place> rooms;
  final Place at;
  final void Function(Place) go;

  static const _tall = 52.0;

  @override
  Widget build(BuildContext context) {
    final l = Look.of(context), teacher = Scope.of(context).teacher;
    return Container(
      width: 258,
      margin: const EdgeInsets.all(16),
      decoration: ShapeDecoration(color: l.card, shape: Look.round(34), shadows: l.shade()),
      child: ListenableBuilder(
        listenable: teacher,
        builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
            child: Row(children: [const Mark(size: 46), const SizedBox(width: 12), Expanded(child: Text(programName, style: l.title.copyWith(height: 1.4)))]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: Cta('ښوونه پیل کړئ', key: const Key('bring'), icon: Icons.add_rounded, tall: 52, onTap: () => bring(context, teacher)),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Stack(children: [
                AnimatedPositionedDirectional(
                  duration: Duration(milliseconds: l.motion ? 420 : 0),
                  curve: Curves.easeInOutCubicEmphasized,
                  top: rooms.indexOf(at) * _tall,
                  start: 0,
                  end: 0,
                  height: _tall - 4,
                  child: DecoratedBox(decoration: ShapeDecoration(color: at.tone.veil(l), shape: Look.round(19))),
                ),
                Column(children: [
                  for (final p in rooms)
                    SizedBox(
                      height: _tall,
                      child: Semantics(
                        button: true,
                        selected: p == at,
                        child: InkWell(
                          key: Key('room-${p.name}'),
                          borderRadius: BorderRadius.circular(19),
                          onTap: () => go(p),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
                            child: Row(children: [
                              Icon(p.icon, size: 24, color: p == at ? p.tone.word(l) : l.dim),
                              const SizedBox(width: 13),
                              Expanded(child: Text(p.title, maxLines: 1, style: l.title.copyWith(fontSize: 15.5, color: p == at ? l.ink : l.dim, fontWeight: p == at ? FontWeight.w600 : FontWeight.w500))),
                              if (_waits(p, teacher.me) > 0) Badge2(_waits(p, teacher.me)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Face(teacher.me?.name ?? '؟', size: 42),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(teacher.me?.name ?? '…', maxLines: 1, overflow: TextOverflow.ellipsis, style: l.label),
                  Text(teacher.me == null ? '…' : roleOf(teacher.me!.isOwner, teacher.me!.rights), style: l.small.copyWith(height: 1.3)),
                ]),
              ),
              IconButton(tooltip: 'وتل', onPressed: () => leaveClass(context, teacher), icon: Icon(Icons.logout_rounded, color: l.dim)),
            ]),
          ),
        ]),
      ),
    );
  }
}
