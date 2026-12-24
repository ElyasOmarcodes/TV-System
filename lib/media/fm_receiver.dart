import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'fm_dsp.dart';

/// No receiver answers where one should be.
class NoFmReceiver implements Exception {
  const NoFmReceiver(this.where);
  final String where;
  @override
  String toString() => 'no FM receiver at $where';
}

/// A wave found by [FmReceiver.scan].
class FmFound {
  const FmFound(this.mhz, this.quality);
  final double mhz;

  /// 0–1.
  final double quality;
}

/// Hears FM through an RTL-SDR stick, by way of `rtl_tcp` (it comes with
/// the stick's software; on Android it is the app «RTL2832U driver»). The
/// stick can be in this device or in a computer elsewhere: only near the
/// station's mast can its wave be received at all.
///
/// The protocol: the server first sends 12 bytes («RTL0», tuner, gains),
/// then I/Q bytes without end; commands are 1 byte and a 32-bit number.
class FmReceiver {
  FmReceiver._(this._isolate, this._from, this.pcm, this.quality);

  final Isolate _isolate;
  final ReceivePort _from;

  /// 48 kHz mono.
  final Stream<Uint8List> pcm;

  /// About once a second, 0–1.
  final Stream<double> quality;

  static (String, int) address(String where) {
    final i = where.lastIndexOf(':');
    final host = i < 0 ? where.trim() : where.substring(0, i).trim();
    return (host.isEmpty ? '127.0.0.1' : host, (i < 0 ? null : int.tryParse(where.substring(i + 1).trim())) ?? 1234);
  }

  /// Is there a receiver at [where] («127.0.0.1:1234»)?
  static Future<bool> present(String where) async {
    Socket? s;
    StreamSubscription<Uint8List>? sub;
    try {
      final (host, port) = address(where);
      s = await Socket.connect(host, port, timeout: const Duration(seconds: 3));
      final head = BytesBuilder();
      final done = Completer<bool>();
      sub = s.listen((d) {
        head.add(d);
        if (head.length >= 4 && !done.isCompleted) done.complete(_isHead(head.toBytes()));
      }, onError: (_) => done.isCompleted ? null : done.complete(false), onDone: () => done.isCompleted ? null : done.complete(false));
      return await done.future.timeout(const Duration(seconds: 3), onTimeout: () => false);
    } catch (_) {
      return false;
    } finally {
      unawaited(sub?.cancel());
      s?.destroy();
    }
  }

  static bool _isHead(Uint8List b) => b.length >= 4 && b[0] == 0x52 && b[1] == 0x54 && b[2] == 0x4C && b[3] == 0x30;

  static bool _near(String host) => host == 'localhost' || host.startsWith('127.') || host == '::1';

  /// Tunes to [mhz] and begins to give sound.
  static Future<FmReceiver> open(double mhz, String where) async {
    final (host, port) = address(where);
    final from = ReceivePort();
    final pcm = StreamController<Uint8List>();
    final quality = StreamController<double>.broadcast();
    final ready = Completer<void>();
    from.listen((m) {
      switch (m) {
        case final TransferableTypedData d:
          if (!pcm.isClosed) pcm.add(d.materialize().asUint8List());
        case final double q:
          quality.add(q);
        case true:
          if (!ready.isCompleted) ready.complete();
        case final String _:
        case null:
          if (!ready.isCompleted) ready.completeError(NoFmReceiver('$host:$port'));
          pcm.close();
          quality.close();
          from.close();
      }
    });
    final iso = await Isolate.spawn(_run, (from.sendPort, host, port, (mhz * 1e6).round(), _near(host)),
        onError: from.sendPort, onExit: from.sendPort, debugName: 'fm');
    await ready.future;
    return FmReceiver._(iso, from, pcm.stream, quality.stream);
  }

  void close() {
    _isolate.kill(priority: Isolate.immediate);
    _from.close();
  }

  static Uint8List _command(int c, int v) => Uint8List(5)
    ..[0] = c
    ..buffer.asByteData().setUint32(1, v);

  static Future<void> _run((SendPort, String, int, int, bool) a) async {
    final (to, host, port, hz, wide) = a;
    final Socket s;
    try {
      s = await Socket.connect(host, port, timeout: const Duration(seconds: 5));
    } catch (e) {
      to.send('$e');
      return;
    }
    s.setOption(SocketOption.tcpNoDelay, true);
    final fm = FmDemodulator(wide: wide);
    s
      ..add(_command(0x02, fm.sampleRate))
      ..add(_command(0x03, 0)) // the tuner sets its gain itself
      ..add(_command(0x08, 1))
      ..add(_command(0x01, fm.centre(hz)));
    var head = 12;
    final first = BytesBuilder();
    var settled = 0;
    final out = BytesBuilder(copy: false);
    var said = 0;
    try {
      await for (var d in s.timeout(const Duration(seconds: 8))) {
        if (head > 0) {
          first.add(d);
          if (first.length < 12) continue;
          final b = first.takeBytes();
          if (!_isHead(b)) {
            to.send('not a receiver');
            break;
          }
          head = 0;
          to.send(true);
          d = Uint8List.sublistView(b, 12);
          if (d.isEmpty) continue;
        }
        // A tenth of a second to tune.
        settled += d.length;
        final sound = fm.process(d);
        if (settled < fm.sampleRate ~/ 5) continue;
        out.add(sound.buffer.asUint8List(sound.offsetInBytes, sound.lengthInBytes));
        said += sound.length;
        if (out.length >= 9600) to.send(TransferableTypedData.fromList([out.takeBytes()]));
        if (said >= FmDemodulator.audioRate) {
          said = 0;
          to.send(fm.takeQuality());
        }
      }
    } catch (_) {
      // The stick was pulled out, or the line broke.
    }
    s.destroy();
  }

  /// Goes through the whole FM band and tells which waves are really in
  /// the air here.
  static Stream<(double, List<FmFound>)> scan(String where, {double from = 87.5, double to = 108}) async* {
    final (host, port) = address(where);
    final Socket s;
    try {
      s = await Socket.connect(host, port, timeout: const Duration(seconds: 4));
    } catch (_) {
      throw NoFmReceiver('$host:$port');
    }
    final fm = FmDemodulator(wide: false);
    s
      ..add(_command(0x02, fm.sampleRate))
      ..add(_command(0x03, 0))
      ..add(_command(0x08, 1));
    // First the whole band quickly; then every station found again, with
    // its two neighbours and more patience: bytes of the wave before can
    // still be on their way when the line is slow.
    final all = <FmFound>[];
    final first = (from * 10).round(), last = (to * 10).round();
    var plan = [for (var n = first; n <= last; n++) n];
    var sure = false;
    var i = 0, head = 12, seen = 0;
    final again = <int, double>{};
    final part = fm.sampleRate * 2 * 6 ~/ 100; // 60 ms
    final since = Stopwatch()..start();
    void tune() {
      s.add(_command(0x01, plan[i] * 100000));
      seen = 0;
      since.reset();
    }

    tune();
    try {
      await for (var d in s.timeout(const Duration(seconds: 6))) {
        if (head > 0) {
          final k = d.length < head ? d.length : head;
          head -= k;
          d = Uint8List.sublistView(d, k);
          if (d.isEmpty) continue;
        }
        if (seen == 0 && since.elapsedMilliseconds < (sure ? 400 : 60)) continue;
        // (The first of it lets the filters settle.)
        seen += d.length;
        fm.process(d);
        if (seen < part ~/ 3) {
          fm.takeQuality();
          continue;
        }
        if (seen < part * (sure ? 2 : 1)) continue;
        final q = fm.takeQuality();
        if (sure) {
          again[plan[i]] = q;
        } else {
          all.add(FmFound(plan[i] / 10, q));
        }
        if (++i < plan.length) {
          tune();
          if (!sure && i % 5 == 0) yield (plan[i] / 10, peaks(all));
          continue;
        }
        if (sure) break;
        sure = true;
        i = 0;
        plan = {
          for (final f in peaks(all))
            for (var n = (f.mhz * 10).round() - 1; n <= (f.mhz * 10).round() + 1; n++)
              if (n >= first && n <= last) n,
        }.toList();
        if (plan.isEmpty) break;
        tune();
      }
    } finally {
      s.destroy();
    }
    final waves = again.keys.toList()..sort();
    yield (
      to,
      [
        for (final n in waves)
          if (again[n]! > 0.35 && again[n]! >= (again[n - 1] ?? 0) && again[n]! > (again[n + 1] ?? 0)) FmFound(n / 10, again[n]!),
      ]
    );
  }

  /// Stations: waves clearly steadier than their neighbours.
  static List<FmFound> peaks(List<FmFound> all) => [
        for (var i = 0; i < all.length; i++)
          if (all[i].quality > 0.35 &&
              (i == 0 || all[i].quality >= all[i - 1].quality) &&
              (i + 1 == all.length || all[i].quality > all[i + 1].quality))
            all[i],
      ];
}
