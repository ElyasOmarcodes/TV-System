import 'dart:async';

import 'package:flutter/widgets.dart';

import '../captions/observable.dart';

/// Lets Flutter widgets listen to the plain-Dart caption objects.
class ObservableListenable implements Listenable {
  const ObservableListenable(this.source);

  final Observable source;

  @override
  void addListener(VoidCallback listener) => source.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => source.removeListener(listener);
}

/// A [ListenableBuilder] for things that change many times a second.
///
/// Every one of them on the screen is drawn on one common beat, at most
/// eleven times a second: eight channels cost as many frames as one. On a
/// page that is not shown it does not build at all, and catches up when
/// the page comes back.
class LiveBuilder extends StatefulWidget {
  const LiveBuilder({super.key, required this.listenable, required this.builder, this.child});

  final Listenable listenable;
  final TransitionBuilder builder;
  final Widget? child;

  @override
  State<LiveBuilder> createState() => _LiveBuilderState();
}

class _LiveBuilderState extends State<LiveBuilder> {
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // (Coming back rebuilds this widget, so nothing is missed.)
    _shown = TickerMode.valuesOf(context).enabled;
  }

  @override
  void didUpdateWidget(LiveBuilder old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    _Beat.waiting.remove(this);
    super.dispose();
  }

  void _changed() {
    if (_shown) _Beat.ask(this);
  }

  void _draw() => setState(() {});

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.child);
}

/// The common beat. The first change after a quiet moment is drawn at
/// once; those that follow wait for each other.
abstract final class _Beat {
  static const _gap = Duration(milliseconds: 90);
  static final waiting = <_LiveBuilderState>{};
  static Timer? _rest;

  static void ask(_LiveBuilderState s) {
    waiting.add(s);
    if (_rest == null) {
      _rest = Timer(_gap, _again);
      scheduleMicrotask(_flush);
    }
  }

  static void _again() {
    _rest = null;
    if (waiting.isNotEmpty) {
      _rest = Timer(_gap, _again);
      _flush();
    }
  }

  static void _flush() {
    final all = [...waiting];
    waiting.clear();
    for (final s in all) {
      if (s.mounted) s._draw();
    }
  }
}
