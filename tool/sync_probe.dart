import 'dart:typed_data';
// Measures how captions keep step with the sound, on live channels:
//
//   GEMINI_API_KEY=… dart run tool/sync_probe.dart [--seconds 60] id [id ...]
//   HF_TOKEN=… dart run tool/sync_probe.dart --server ADDRESS [--near] id [id ...]
//
// (--server: with our own model; --near: closer to the live broadcast.)
// A real mpv plays the relayed stream (silently) and says where it is; the
// caption session reads the same download. For every turn of speech it
// prints how long BEFORE its first word is heard its finished text was
// there (minus: after), and how many lines were already checked by the
// strong model when they were spoken.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:tv_system/captions/capture/capture_api.dart';
import 'package:tv_system/captions/engines/engine.dart';
import 'package:tv_system/captions/policy.dart';
import 'package:tv_system/captions/session.dart';
import 'package:tv_system/captions/types.dart';
import 'package:tv_system/media/relay.dart';

class Mpv {
  Mpv(this.link);
  final RelayLink link;
  double? pos;
  late Process process;
  Socket? socket;
  bool started = false;

  Future<void> start(String id) async {
    final path = '${Directory.systemTemp.path}/sync-$pid-$id.sock';
    process = await Process.start('mpv', [
      '--no-config', '--no-terminal', '--vid=no', '--ao=null', '--input-ipc-server=$path', '--cache=yes', '--cache-pause-initial=yes',
      '--cache-pause-wait=1', '--demuxer-lavf-o=live_start_index=0,allowed_extensions=ALL', link.url, //
    ]);
    for (var i = 0; i < 100 && socket == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      try {
        socket = await Socket.connect(InternetAddress(path, type: InternetAddressType.unix), 0);
      } catch (_) {}
    }
    socket?.write('{"command":["observe_property",1,"time-pos"]}\n');
    socket?.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      final j = jsonDecode(l) as Map<String, dynamic>;
      if (j['name'] == 'time-pos' && j['data'] is num) pos = (j['data'] as num).toDouble();
    });
  }
}

class Route implements AudioRoute {
  @override
  Future<(Uint8List, String)?> clip(double from, double to) async => null;

  Route(this.link, this.mpv);
  final RelayLink link;
  final Mpv mpv;
  @override
  String get url => link.url;
  @override
  double? get origin => link.origin;
  @override
  double? get heard => mpv.pos == null || mpv.link.origin == null ? null : mpv.link.origin! + mpv.pos!;
  @override
  void close() => link.close();
}

/// Passes everything on and notes when what was said and when it was written.
class Watch implements CaptionEngine {
  Watch(this.real, this.heard, this.say) {
    real.events.listen((e) {
      final h = heard();
      if (h != null && e is FinalText && e.from != null) {
        // The stream time at the end of the block its first word is in.
        final block = _times[(e.from! ~/ kBlockSamples + 1) * kBlockSamples];
        if (block != null) finals.add(block - 0.1 - h);
        words += e.text.split(' ').length;
        say('ready ${finals.isEmpty ? '' : finals.last.toStringAsFixed(1)} s before  ${e.text}');
      }
    });
  }
  final CaptionEngine real;
  final double? Function() heard;
  final void Function(String) say;
  final finals = <double>[];
  int words = 0, blocks = 0, voiced = 0;
  final _times = <int, double>{};
  @override
  String get label => real.label;
  @override
  Duration? get textDelay => real.textDelay;
  @override
  Stream<EngineEvent> get events => real.events;
  @override
  Future<void> start() => real.start();
  @override
  Future<void> stop() => real.stop();
  @override
  void add(AudioBlock b) {
    blocks++;
    if (b.info.isVoiced) voiced++;
    if (b.streamTime != null) _times[b.endSample] = b.streamTime! + 0.1;
    real.add(b);
  }
}

String stats(List<double> l) {
  if (l.isEmpty) return '-';
  final s = [...l]..sort();
  String f(double v) => v.toStringAsFixed(2);
  return 'median ${f(s[s.length ~/ 2])}  least ${f(s.first)}  (${s.length})';
}

Future<void> main(List<String> a) async {
  final ids = [...a];
  String? option(String name) {
    final i = ids.indexOf(name);
    if (i < 0) return null;
    final value = ids[i + 1];
    ids.removeRange(i, i + 2);
    return value;
  }

  final seconds = int.parse(option('--seconds') ?? '60');
  final server = option('--server');
  final quiet = ids.remove('--quiet');
  final settings = EngineSettings(
    apiKey: Platform.environment['GEMINI_API_KEY'] ?? '',
    writer: server == null ? CaptionWriter.gemini : CaptionWriter.sammaa,
    server: server ?? '',
    serverToken: Platform.environment['HF_TOKEN'] ?? '',
  );
  final behind = (ids.remove('--near') ? null : settings.lead) ?? 14;
  final channels = {
    for (final c in ((jsonDecode(File('assets/catalog.json').readAsStringSync()) as Map<String, dynamic>)['channels'] as List)
        .cast<Map<String, dynamic>>())
      c['id'] as String: c,
  };
  final relay = createRelay();
  final lines = <String, int>{}, checked = <String, int>{};
  // Says when this program itself stood still.
  var beat = DateTime.now();
  Timer.periodic(const Duration(milliseconds: 50), (_) {
    final now = DateTime.now();
    final gap = now.difference(beat).inMilliseconds;
    if (gap > 250) stdout.writeln('  !! stood still for $gap ms');
    beat = now;
  });
  final all = <(String, CaptionSession, Watch, Mpv, Stopwatch)>[];
  for (final id in ids) {
    final c = channels[id]!;
    final url = ((c['sources'] as List).first as Map)['url'] as String;
    try {
      final link = (await relay.open(url, role: RelayRole.player, maxBitrate: 1300000, soundOnly: true, behind: behind))!;
      final mpv = Mpv(link);
      await mpv.start(id);
      Route? route;
      late Watch watch;
      final target = CaptionTarget(id: id, name: id, urls: [url], langs: (c['langs'] as List).cast<String>(), isRadio: c['kind'] == 'radio');
      final s = CaptionSession(
        target: target,
        audible: true,
        lead: const Duration(milliseconds: 1300),
        router: (u, {from}) async {
          final l = await relay.open(u, role: RelayRole.capture, maxBitrate: 1300000, from: from, behind: behind);
          return route = Route(l!, mpv);
        },
        refiner: (r) => buildRefiner(target, settings, r, heard: true),
        engine: () => watch = Watch(buildEngine(target, settings), () => route?.heard, (t) {
          if (!quiet) stdout.writeln('  [$id] $t');
        }),
      );
      final seen = <int>{};
      s.addListener(() {
        final c = s.view.current;
        if (c != null && seen.add(c.id)) {
          lines[id] = (lines[id] ?? 0) + 1;
          if (c.state == TextState.verified) checked[id] = (checked[id] ?? 0) + 1;
          if (!quiet) stdout.writeln('  [$id] ♫ ${c.state.name}${c.model == null ? '' : ' (${c.model})'}  ${c.text}');
        }
      });
      await s.start();
      all.add((id, s, watch, mpv, Stopwatch()..start()));
    } catch (e) {
      stdout.writeln('$id: $e');
    }
  }
  await Future<void>.delayed(Duration(seconds: seconds));
  for (final (id, s, w, mpv, _) in all) {
    final edge = mpv.link.source.edge - (mpv.link.origin ?? 0) - (mpv.pos ?? 0);
    stdout.writeln('■ $id  finished text ready before heard: ${stats(w.finals)}  words ${w.words}'
        '  checked before heard: ${checked[id] ?? 0} of ${lines[id] ?? 0} lines'
        '  text ready ${s.ahead?.inMilliseconds} ms ahead  player ${edge.toStringAsFixed(1)} s behind the newest sound');
    await s.stop();
    mpv.process.kill();
  }
  exit(0);
}
