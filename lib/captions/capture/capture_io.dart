import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../types.dart';
import 'capture_api.dart';
import 'mpv_ffi.dart';
import 'pcm_pipe.dart';

const bool captureSupported = true;

/// Override for tests and the probe tool (path to libmpv).
String? libmpvPathOverride;

/// Where the capture pipe is created. The app sets this to its cache
/// directory at start-up (Android has no usable system temp directory).
String? captureTempDir;

/// Decodes [url] with a headless libmpv in a worker isolate and streams
/// 100 ms blocks of 16 kHz mono PCM. The playing video or radio is not
/// touched: this is a second, silent decoder of the same stream.
///
/// Cancelling the subscription stops the worker; the blocking libmpv
/// teardown runs in the worker, never on the UI thread.
Stream<CaptureEvent> captureAudio(String url, {String? userAgent}) {
  late StreamController<CaptureEvent> out;
  ReceivePort? port;
  SendPort? control;
  Isolate? isolate;
  var closed = false;

  Future<void> start() async {
    final p = ReceivePort();
    port = p;
    final tmp = captureTempDir ?? Directory.systemTemp.path;
    p.listen((msg) {
      if (msg is TransferableTypedData) {
        out.add(CapturePcm(msg.materialize().asInt16List()));
      } else if (msg is SendPort) {
        control = msg;
        if (closed) msg.send('stop');
      } else if (msg is List && msg.length == 2 && msg[0] is int) {
        out.add(CaptureStatus(CaptureState.values[msg[0] as int], msg[1] as String?));
      } else if (msg is List && msg.length == 2) {
        // An uncaught error in the worker: [error, stack].
        out.add(CaptureStatus(CaptureState.failed, '${msg[0]}'));
      } else if (msg == null) {
        // The worker exited.
        p.close();
        if (!out.isClosed) out.close();
      }
    });
    try {
      isolate = await Isolate.spawn(
        _worker,
        _Args(p.sendPort, url, userAgent, tmp, libmpvPathOverride),
        debugName: 'caption-capture',
        onExit: p.sendPort,
        onError: p.sendPort,
      );
    } catch (e) {
      out.add(CaptureStatus(CaptureState.failed, '$e'));
      await out.close();
    }
  }

  out = StreamController<CaptureEvent>(
    onListen: start,
    onCancel: () async {
      closed = true;
      control?.send('stop');
      // The worker exits by itself; kill it if libmpv hangs.
      final i = isolate;
      if (i != null) {
        Timer(const Duration(seconds: 8), () {
          i.kill(priority: Isolate.immediate);
          port?.close();
        });
      }
    },
  );
  return out.stream;
}

class _Args {
  const _Args(this.reply, this.url, this.userAgent, this.tmp, this.libPath);
  final SendPort reply;
  final String url;
  final String? userAgent;
  final String tmp;
  final String? libPath;
}

void _worker(_Args a) async {
  final control = ReceivePort();
  a.reply.send(control.sendPort);
  var stop = false;
  control.listen((m) {
    if (m == 'stop') stop = true;
  });
  void status(CaptureState s, [String? m]) => a.reply.send([s.index, m]);

  LibMpv mpv;
  try {
    mpv = LibMpv.open(a.libPath);
  } catch (e) {
    status(CaptureState.failed, 'libmpv: $e');
    control.close();
    return;
  }
  _setNumericLocale();

  final relayed = a.url.startsWith('http://127.0.0.1:');
  final name = 'tvsys-$pid-${DateTime.now().microsecondsSinceEpoch}';
  final buf = calloc<Uint8>(65536);
  const blockBytes = kBlockSamples * 2;
  final pending = BytesBuilder(copy: false);
  var failures = 0;

  try {
    while (!stop) {
      status(failures == 0 ? CaptureState.opening : CaptureState.retrying);
      PcmPipe? pipe;
      Pointer<Void> h = nullptr;
      String? error;
      var gotAudio = false;
      try {
        pipe = PcmPipe.create(a.tmp, name);
        h = mpv.create();
        if (h == nullptr) throw StateError('mpv_create failed');
        final opts = <String, String>{
          'config': 'no',
          'terminal': 'no',
          'load-scripts': 'no',
          'ytdl': 'no',
          'osc': 'no',
          'input-default-bindings': 'no',
          'vid': 'no',
          'sid': 'no',
          'video': 'no',
          'audio-display': 'no',
          'ao': 'pcm',
          'ao-pcm-file': pipe.path,
          'ao-pcm-waveheader': 'no',
          'audio-samplerate': '$kSampleRate',
          'audio-channels': 'mono',
          // (L+R)/2: a loud stereo mix must not clip when folded to mono.
          'audio-normalize-downmix': 'yes',
          'audio-format': 's16',
          'audio-pitch-correction': 'no',
          'hls-bitrate': 'min',
          'cache': 'yes',
          'cache-pause': 'no',
          // A live stream needs only a little buffer; mpv's default would
          // allow 150 MiB per channel.
          'demuxer-max-bytes': '4MiB',
          'demuxer-max-back-bytes': '0',
          'demuxer-readahead-secs': '4',
          'network-timeout': '15',
          'user-agent': a.userAgent ?? 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) TVSystem/0.8',
          // The relay's playlist begins exactly where the sound is wanted.
          'demuxer-lavf-o': 'seg_max_retry=5,allowed_extensions=ALL${relayed ? ',live_start_index=0' : ''}',
          // Only for one endless file. With HLS, ffmpeg takes the end of
          // every piece without a stated length for a lost connection and
          // waits 1 to 4 s each time; the relay reconnects by itself.
          if (!relayed && !a.url.contains('.m3u8'))
            'stream-lavf-o': 'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=4',
          'idle': 'yes',
          'keep-open': 'no',
          'pause': 'no',
          'mute': 'no',
          'volume': '100',
        };
        opts.forEach((k, v) => mpv.setOption(h, k, v));
        if (mpv.initialize(h) < 0) throw StateError('mpv_initialize failed');
        mpv.requestLog(h, 'error');
        mpv.command(h, ['loadfile', a.url]);

        var lastData = DateTime.now();
        var ended = false;
        while (!stop && !ended) {
          // libmpv events (non-blocking).
          while (true) {
            final ev = mpv.waitEvent(h, 0);
            final id = ev.ref.eventId;
            if (id == MpvEvents.none) break;
            if (id == MpvEvents.logMessage) {
              final l = ev.ref.data.cast<MpvEventLogMessage>().ref;
              error = '${l.prefix.toDartString()}: ${l.text.toDartString().trim()}';
            } else if (id == MpvEvents.endFile) {
              final e = ev.ref.data.cast<MpvEventEndFile>().ref;
              if (e.reason == MpvEndReason.error) {
                error = mpv.errorString(e.error);
              }
              ended = true;
            } else if (id == MpvEvents.shutdown) {
              ended = true;
            }
          }
          // Audio.
          var n = 0;
          while ((n = pipe.read(buf, 65536)) > 0) {
            pending.add(Uint8List.fromList(buf.asTypedList(n)));
            lastData = DateTime.now();
          }
          if (pending.length >= blockBytes) {
            final all = pending.takeBytes();
            var o = 0;
            while (all.length - o >= blockBytes) {
              final block = Uint8List.sublistView(all, o, o + blockBytes);
              a.reply.send(TransferableTypedData.fromList([block]));
              o += blockBytes;
            }
            if (o < all.length) pending.add(Uint8List.sublistView(all, o));
            if (!gotAudio) {
              gotAudio = true;
              failures = 0;
              status(CaptureState.running);
            }
          }
          if (DateTime.now().difference(lastData) > const Duration(seconds: 25)) {
            error ??= 'no audio for 25 s';
            ended = true;
          }
          await Future<void>.delayed(const Duration(milliseconds: 30));
        }
      } catch (e) {
        error = '$e';
      } finally {
        if (h != nullptr) mpv.terminateDestroy(h);
        pipe?.close();
        pending.clear();
      }
      if (stop) break;
      failures++;
      final wait = Duration(seconds: const [1, 2, 4, 8, 15, 30][(failures - 1).clamp(0, 5)]);
      status(CaptureState.retrying, error);
      final until = DateTime.now().add(wait);
      while (!stop && DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  } finally {
    calloc.free(buf);
    status(CaptureState.stopped);
    control.close();
  }
}

/// libmpv refuses to start unless numbers are formatted the C way.
void _setNumericLocale() {
  if (Platform.isWindows) return;
  try {
    final libc = DynamicLibrary.process();
    final setlocale = libc.lookupFunction<Pointer<Utf8> Function(Int32, Pointer<Utf8>),
        Pointer<Utf8> Function(int, Pointer<Utf8>)>('setlocale');
    final c = 'C'.toNativeUtf8();
    setlocale(Platform.isMacOS ? 4 : 1, c); // LC_NUMERIC
    calloc.free(c);
  } catch (_) {}
}
