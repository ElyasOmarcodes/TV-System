import 'dart:async';
import 'dart:typed_data';

import '../captions/dsp/flac.dart';
import '../captions/hub.dart';
import '../captions/offload.dart';
import '../captions/session.dart';
import '../captions/types.dart';
import 'alert.dart';
import 'alert_store.dart';
import 'judge.dart';
import 'rule.dart';
import 'words.dart';

/// Reads the captions and the sound of every captioned channel and makes a
/// warning when one of the user's rules fits.
///
/// - words are looked for on the device, at once, in the checked text;
/// - music, phone calls and silence come from the sound analyser;
/// - topics and moods are judged by Gemini, every half minute, all
///   channels in one request.
class RuleWatch {
  RuleWatch({required this.hub, required this.rules, required this.store, required this.judge, this.onAlert, DateTime Function()? clock})
      : _now = clock ?? DateTime.now {
    hub.addListener(_follow);
    _follow();
  }

  final CaptionHub hub;
  final List<Rule> Function() rules;
  final AlertStore store;
  final Judge judge;
  final void Function(Alert)? onAlert;
  final DateTime Function() _now;
  Timer? _timer;

  final _channels = <String, _Channel>{};
  bool _judging = false;
  DateTime? _judgeAgain;
  int _n = 0;

  /// Seconds of talk judged together.
  static const passage = Duration(seconds: 30);

  /// True when topics and moods could not be judged lately (no quota).
  bool judgeResting = false;

  /// Awake only while there is something to listen to.
  void _follow() {
    if (hub.sessions.isEmpty) {
      _timer?.cancel();
      _timer = null;
      _channels.clear();
    } else {
      _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => tick());
    }
  }

  void dispose() {
    hub.removeListener(_follow);
    _timer?.cancel();
  }

  void tick() {
    final now = _now();
    final sessions = {for (final s in hub.sessions) s.target.id: s};
    _channels.removeWhere((id, c) => sessions[id] != c.session);
    final all = rules();
    for (final s in sessions.values) {
      final c = _channels.putIfAbsent(s.target.id, () => _Channel(s));
      final mine = [for (final r in all) if (r.watches(s.target.id, now)) r];
      _lines(c, mine, now);
      _sounds(c, mine, now);
    }
    _ask(now);
  }

  // ---- words ----

  void _lines(_Channel c, List<Rule> mine, DateTime now) {
    for (final l in c.session.captions.lines) {
      if (l.kind != LineKind.speech || c.isOld(l)) continue;
      // Again when the check found other words, or made two lines of one.
      final again = c.seen.containsKey(l.id) || (l.from ?? c.until) < c.until - kSampleRate;
      if (again && c.seen[l.id] == l.text) continue;
      // The checked text comes a moment after the live text: it decides.
      // (The second ear hears half a minute at a time.)
      final first = c.waiting.putIfAbsent(l.id, () => now);
      final patience = Duration(seconds: c.session.hearsTwice ? 45 : 12);
      if (!again && l.state == TextState.checking && now.difference(first) < patience) return;
      if ((l.to ?? 0) > c.until) c.until = l.to!;
      c.waiting.remove(l.id);
      c.seen[l.id] = l.text;
      while (c.seen.length > 400) {
        c.seen.remove(c.seen.keys.first);
      }
      final line = _Line(l, _heardIn(c.session, l));
      if (l.phone && l.state == TextState.verified) {
        final from = l.from ?? 0;
        if (from - c.calledTo > 60 * kSampleRate) {
          for (final r in mine) {
            if (r.sounds.contains(SoundEvent.phone) && !(r.join == JoinMode.all && (r.judged || r.words.isNotEmpty))) {
              _fire(c, r, now, text: l.text, from: l.from, to: l.to, sound: SoundEvent.phone);
            }
          }
        }
        if ((l.to ?? 0) > c.calledTo) c.calledTo = l.to!;
      }
      final text = c.tail.isEmpty ? l.text : '${c.tail} ${l.text}';
      for (final r in mine) {
        if (r.words.isEmpty || c.hit.any((h) => h.isFor(l, r))) continue;
        final hits = [for (final h in findWords(text, r.words)) if (h.end > text.length - l.text.length) h];
        if (hits.isEmpty) continue;
        line.words.add(r.id);
        if (r.join == JoinMode.all && (r.judged || (r.sounds.isNotEmpty && r.sounds.intersection(line.sounds).isEmpty))) continue;
        if (r.exclude.isNotEmpty && findWords(text, r.exclude).isNotEmpty) continue;
        c.hit.add(_Hit(l, r));
        if (c.hit.length > 60) c.hit.removeAt(0);
        _fire(c, r, now,
            text: l.text, from: l.from, to: l.to, found: {for (final h in hits) text.substring(h.start, h.end)}.toList());
      }
      if (again) continue;
      c.tail = l.text.split(' ').reversed.take(3).toList().reversed.join(' ');
      c.lines.add(line);
      c.oldest ??= now;
    }
  }

  Set<SoundEvent> _heardIn(CaptionSession s, CaptionLine l) {
    final from = l.from, to = l.to;
    return {
      if (l.phone) SoundEvent.phone,
      if (from != null && to != null && s.recent.mostly(AudioScene.bed, from, to)) SoundEvent.bed,
    };
  }

  // ---- sounds ----

  void _sounds(_Channel c, List<Rule> mine, DateTime now) {
    final s = c.session;
    final end = s.recent.end;
    final scene = s.newestScene;
    if (scene != c.scene) {
      c.scene = scene;
      c.since = end;
      c.fired.clear();
    }
    final event = switch (scene) {
      AudioScene.music => SoundEvent.music,
      AudioScene.bed => SoundEvent.bed,
      // (The second ear tells a caller from a dull recording.)
      AudioScene.phone => s.hearsTwice ? null : SoundEvent.phone,
      AudioScene.silence => SoundEvent.silence,
      _ => null,
    };
    if (event == null || s.state != SessionState.listening) return;
    final seconds = (end - c.since) / kSampleRate;
    for (final r in mine) {
      if (!r.sounds.contains(event) || seconds < r.soundSeconds || c.fired.contains(r.id)) continue;
      if (r.join == JoinMode.all && (r.judged || r.words.isNotEmpty)) continue;
      c.fired.add(r.id);
      _fire(c, r, now, text: '', from: c.since, to: end, sound: event);
    }
  }

  // ---- topics and moods ----

  void _ask(DateTime now) {
    final again = _judgeAgain;
    if (_judging || (again != null && now.isBefore(again))) return;
    final all = rules();
    final ready = <_Channel, List<Rule>>{};
    var due = false;
    for (final c in _channels.values) {
      final mine = [for (final r in all) if (r.judged && r.watches(c.session.target.id, now)) r];
      if (mine.isEmpty) {
        c.lines.clear();
        c.oldest = null;
        continue;
      }
      if (c.lines.isEmpty) continue;
      // Rules that also need a word or a sound are asked about only when
      // that was heard.
      final fit = [
        for (final r in mine)
          if (r.join == JoinMode.any ||
              c.lines.any((l) =>
                  (r.words.isEmpty || l.words.contains(r.id)) && (r.sounds.isEmpty || r.sounds.intersection(l.sounds).isNotEmpty)))
            r,
      ];
      final waited = now.difference(c.oldest ?? now);
      if (waited < passage && c.lines.length < 12) continue;
      if (fit.isEmpty) {
        c.lines.clear();
        c.oldest = null;
        continue;
      }
      ready[c] = fit;
      due = true;
    }
    if (!due) return;
    // The others go with it: a request more or less costs the same.
    for (final c in _channels.values) {
      if (ready.containsKey(c) || c.lines.length < 3) continue;
      final mine = [for (final r in all) if (r.judged && r.join == JoinMode.any && r.watches(c.session.target.id, now)) r];
      if (mine.isNotEmpty) ready[c] = mine;
    }
    final sent = <Passage, (_Channel, List<_Line>)>{};
    for (final MapEntry(key: c, value: rs) in ready.entries.take(4)) {
      final lines = [...c.lines];
      c.lines.clear();
      c.oldest = null;
      final from = lines.first.line.from, to = lines.last.line.to;
      final mood = rs.any((r) => r.moods.isNotEmpty);
      Int16List? sound;
      if (mood && from != null && to != null) {
        sound = c.session.recent.slice(from, to);
        if (sound.length > kSampleRate * 60) sound = Int16List.sublistView(sound, sound.length - kSampleRate * 60);
      }
      sent[Passage(
        channelId: c.session.target.id,
        channelName: c.session.target.name,
        lines: [for (final l in lines) l.line.text],
        rules: rs,
        sound: sound,
        phone: [for (var i = 0; i < lines.length; i++) if (lines[i].line.phone) i],
      )] = (c, lines);
    }
    _judging = true;
    unawaited(() async {
      final verdicts = await judge.judge([...sent.keys]);
      _judging = false;
      judgeResting = verdicts == null;
      if (verdicts == null) {
        _judgeAgain = _now().add(const Duration(seconds: 45));
        return;
      }
      for (final v in verdicts) {
        final (c, lines) = sent[v.passage]!;
        final r = v.rule;
        final part = lines.sublist(v.first, v.last + 1);
        if (r.join == JoinMode.all) {
          final near = lines.sublist((v.first - 1).clamp(0, lines.length), (v.last + 2).clamp(0, lines.length));
          if (r.words.isNotEmpty && !near.any((l) => l.words.contains(r.id))) continue;
          if (r.sounds.isNotEmpty && !near.any((l) => r.sounds.intersection(l.sounds).isNotEmpty)) continue;
        }
        final text = part.map((l) => l.line.text).join(' ');
        if (r.exclude.isNotEmpty && findWords(text, r.exclude).isNotEmpty) continue;
        _fire(c, r, _now(),
            text: text,
            from: part.first.line.from,
            to: part.last.line.to,
            why: v.why,
            mood: v.mood,
            found: {for (final h in findWords(text, r.words)) text.substring(h.start, h.end)}.toList());
      }
    }());
  }

  // ---- warnings ----

  void _fire(_Channel c, Rule r, DateTime now,
      {required String text, int? from, int? to, List<String> found = const [], String why = '', Mood? mood, SoundEvent? sound}) {
    final before = c.open[r.id];
    if (before != null && now.difference(before.$2).inSeconds < r.quiet && store.all.contains(before.$1)) {
      // The same matter goes on: one warning, not ten.
      final a = before.$1;
      a.count++;
      for (final w in found) {
        if (!a.found.contains(w)) a.found = [...a.found, w];
      }
      if (text.isNotEmpty && a.text.length < 600 && !a.text.contains(text)) a.text = a.text.isEmpty ? text : '${a.text} $text';
      if (a.why.isEmpty) a.why = why;
      a.mood ??= mood;
      c.open[r.id] = (a, now);
      store.changed();
      return;
    }
    final a = Alert(
      id: '${now.millisecondsSinceEpoch.toRadixString(36)}${(_n++ % 1296).toRadixString(36)}',
      ruleId: r.id,
      ruleName: r.name,
      icon: r.icon,
      severity: r.severity,
      channelId: c.session.target.id,
      channelName: c.session.target.name,
      at: now,
      text: text,
      found: found,
      why: why,
      mood: mood,
      sound: sound,
      saving: r.evidence != Evidence.text && from != null && to != null,
    );
    c.open[r.id] = (a, now);
    store.add(a);
    if (r.notify) onAlert?.call(a);
    if (a.saving) unawaited(_record(c.session, a, r, from!, to!));
  }

  Future<void> _record(CaptionSession s, Alert a, Rule r, int from, int to) async {
    final start = from - r.before * kSampleRate;
    // A recording stays short even when the passage was long.
    final stop = (to - from > 60 * kSampleRate ? from + 60 * kSampleRate : to) + r.after * kSampleRate;
    final limit = _now().add(Duration(seconds: r.after + 30));
    while (s.recent.end < stop && s.state == SessionState.listening && _now().isBefore(limit)) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final pcm = s.recent.slice(start, stop);
    if (pcm.length > kSampleRate) {
      final name = '${a.id}.flac';
      if (await store.saveMedia(name, await _pack(pcm))) {
        a.audio = name;
        a.seconds = pcm.length / kSampleRate;
      }
    }
    if (r.evidence == Evidence.video && !s.target.isRadio) {
      final clip = await s.picture(start, stop);
      if (clip != null) {
        final name = '${a.id}.${clip.$2}';
        if (await store.saveMedia(name, clip.$1)) a.video = name;
      }
    }
    a.saving = false;
    store.changed();
  }

  static Future<Uint8List> _pack(Int16List pcm) => Offload.run(() => flacBytes(pcm));
}

/// A rule's word was found here already.
class _Hit {
  _Hit(CaptionLine l, Rule r)
      : line = l.id,
        rule = r.id,
        from = l.from,
        to = l.to;

  final int line;
  final String rule;
  final int? from, to;

  /// The same line, or the same sound written anew.
  bool isFor(CaptionLine l, Rule r) {
    if (rule != r.id) return false;
    if (line == l.id) return true;
    final a = from, b = to, x = l.from, y = l.to;
    return a != null && b != null && x != null && y != null && x < b - kSampleRate ~/ 2 && y > a + kSampleRate ~/ 2;
  }
}

class _Line {
  _Line(this.line, this.sounds);
  final CaptionLine line;
  final Set<SoundEvent> sounds;

  /// Rules whose words were said in it.
  final words = <String>{};
}

class _Channel {
  _Channel(this.session)
      : _last = session.captions.lines.lastOrNull?.id ?? -1,
        _begun = session.captions.lines.lastOrNull?.to ?? -1;

  final CaptionSession session;

  /// The last line when the watch began.
  final int _last;
  final int _begun;

  /// Said before anybody watched. (By its place: the second ear's lines
  /// take over the numbers of the ones they replace.)
  bool isOld(CaptionLine l) => l.to == null || _begun < 0 ? l.id <= _last : l.to! <= _begun;

  final waiting = <int, DateTime>{};

  /// How far the lines were looked at, and where the last caller ended.
  int until = 0;
  int calledTo = -1 << 40;

  /// The last words of the line before, for phrases cut in two.
  String tail = '';

  /// The text each line had when it was looked at, and what it set off.
  final seen = <int, String>{};
  final hit = <_Hit>[];

  /// Lines not yet judged.
  final lines = <_Line>[];
  DateTime? oldest;

  AudioScene scene = AudioScene.unknown;
  int since = 0;
  final fired = <String>{};

  /// The newest warning of each rule and when it matched last.
  final open = <String, (Alert, DateTime)>{};
}
