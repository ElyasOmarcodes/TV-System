import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../media/relay.dart';
import 'channel.dart';
import 'play_clock.dart';
import 'settings.dart';

enum PlayerStatus { idle, loading, playing, buffering, paused, error }

/// The one player that is heard.
///
/// Made for slow internet:
/// * mpv picks the HIGHEST quality of an HLS stream by default, which
///   only a fast line can carry. "Auto" starts at about 1.3 Mbit/s and
///   steps down to the lowest quality after two stalls in 45 s; "low"
///   starts there; "audio" drops the picture.
/// * A source is given up only when nothing arrives: one that loads
///   slowly keeps its chance (up to a minute) instead of being skipped
///   after a fixed 15 s.
/// * The source that worked last for a channel is tried first next time.
/// * HTTP streams reconnect by themselves after a dropped connection.
///
/// And made to feel light: a tap shows its result at once, whatever mpv
/// is doing; the stream comes through the [StreamRelay], which has the
/// playlist and the first piece on the way before mpv asks.
class PlayerController {
  PlayerController({
    this.enabled = true,
    StreamQuality Function()? quality,
    this.behind,
    this.lastGood,
    this.onGood,
    this.clock = DateTime.now,
    this.relay,
  }) : _quality = quality ?? (() => StreamQuality.auto);

  /// False in widget tests (no native player there).
  final bool enabled;
  final StreamQuality Function() _quality;

  /// How far behind the newest sound a channel begins, in seconds: with
  /// captions far enough that the text is ready before it is heard.
  final double Function()? behind;
  double get _behind => behind?.call() ?? 14;

  /// The source that worked last for a channel id, and where to save it.
  final String? Function(String id)? lastGood;
  final void Function(String id, String url)? onGood;
  final DateTime Function() clock;

  /// One download shared with the captions; null: play addresses directly.
  final StreamRelay? relay;
  RelayLink? _link;
  int _opening = 0;
  late final _clock = PlayClock(clock);

  /// The moment of [source] that is heard now, in seconds on its clock;
  /// null when the player is not playing that very download.
  double? heardOn(RelaySource source) {
    final l = _link;
    final o = l?.origin;
    if (l == null || o == null || l.source != source || status.value == PlayerStatus.loading) return null;
    return o + _clock.seconds;
  }

  /// How much sound is in hand: from what is heard to the newest that
  /// arrived, in seconds. Null when that is not known.
  double? get inHand {
    final l = _link;
    if (l == null) return null;
    final at = heardOn(l.source);
    return at == null ? null : l.source.edge - at;
  }

  /// How fast it plays. A few hundredths slower is not heard (the pitch
  /// stays), and lets a station that sends only its newest seconds build up
  /// the lead the captions need.
  double get pace => _pace;
  double _pace = 1;
  set pace(double v) {
    if (v == _pace) return;
    _pace = v;
    if (enabled) unawaited(_player?.setRate(v));
  }

  /// What the user asked for last, until mpv reports the same.
  bool? _want;
  DateTime? _wantAt;
  DateTime? _pausedAt;
  final _sent = <String, String>{};

  final current = ValueNotifier<Channel?>(null);
  final status = ValueNotifier<PlayerStatus>(PlayerStatus.idle);
  final message = ValueNotifier<String?>(null);
  final muted = ValueNotifier<bool>(false);

  /// How full the buffer is while loading or stalled, 0–100.
  final buffered = ValueNotifier<double>(0);

  /// The quality step in use now (auto can step down).
  final stepped = ValueNotifier<bool>(false);

  /// Bits per second "auto" starts at (about 480p on most channels).
  static const autoCap = 1300000;

  Player? _player;
  VideoController? _video;
  final List<StreamSubscription<Object?>> _subs = [];
  List<String> _order = const [];
  int _source = 0;

  /// The addresses are being tried for the second time.
  bool _again = false;
  Timer? _watchdog;
  DateTime? _openedAt;
  Duration _lastBuffer = Duration.zero;
  DateTime? _lastProgress;
  final List<DateTime> _stalls = [];
  bool _low = false;
  double _volume = 100;

  String? get url => _order.isEmpty ? null : _order[_source.clamp(0, _order.length - 1)];

  Player get _p {
    final existing = _player;
    if (existing != null) return existing;
    final p = Player(
      configuration: const PlayerConfiguration(
        title: 'TV-System',
        bufferSize: 24 * 1024 * 1024,
        logLevel: MPVLogLevel.error,
      ),
    );
    _subs
      ..add(p.stream.playing.listen((_) => _sync()))
      ..add(p.stream.position.listen(_clock.report))
      ..add(p.stream.buffering.listen((_) => _sync()))
      ..add(p.stream.bufferingPercentage.listen((v) {
        buffered.value = v;
        if (v > 0) _lastProgress = clock();
      }))
      ..add(p.stream.buffer.listen((b) {
        if (b > _lastBuffer) _lastProgress = clock();
        _lastBuffer = b;
      }))
      ..add(p.stream.error.listen(_onError))
      ..add(p.stream.completed.listen((done) {
        if (done && current.value != null) _next('the stream ended');
      }));
    p.setVolume(muted.value ? 0 : _volume);
    _player = p;
    return p;
  }

  /// Video output, made the first time a TV channel is shown.
  VideoController get video => _video ??= VideoController(_p);

  /// The most bits per second to ask for.
  int get _cap => switch (_quality()) {
        StreamQuality.high => 1 << 40,
        StreamQuality.low || StreamQuality.audio => 0,
        StreamQuality.auto => _low ? 0 : autoCap,
      };

  bool _soundOnly(Channel c) => c.isRadio || _quality() == StreamQuality.audio;

  /// A finger or the pointer is on [c]: get its stream ready.
  void warm(Channel c) {
    if (!enabled || current.value?.id == c.id || c.sources.isEmpty || c.waveOnly) return;
    final good = lastGood?.call(c.id);
    relay?.warm(good != null && c.sources.contains(good) ? good : c.sources.first,
        maxBitrate: _quality() == StreamQuality.auto ? autoCap : _cap, soundOnly: _soundOnly(c), behind: _behind);
  }

  Future<void> play(Channel c) async {
    final before = current.value;
    current.value = c;
    // The old channel falls silent at once.
    if (before != null && before.id != c.id && enabled) unawaited(_player?.pause());
    final good = lastGood?.call(c.id);
    _order = good != null && c.sources.contains(good) ? [good, ...c.sources.where((u) => u != good)] : c.sources;
    _source = 0;
    _again = false;
    _low = _quality() == StreamQuality.low;
    stepped.value = false;
    _stalls.clear();
    await _open();
  }

  /// mpv settings for the chosen quality; set before each open.
  @visibleForTesting
  Map<String, String> properties({required bool radio, bool relayed = false, bool hls = false}) {
    final q = _quality();
    final bitrate = switch (q) {
      StreamQuality.high => 'max',
      StreamQuality.low || StreamQuality.audio => 'min',
      StreamQuality.auto => _low ? 'min' : '$autoCap',
    };
    return {
      'hls-bitrate': bitrate,
      'vid': q == StreamQuality.audio || radio ? 'no' : 'auto',
      // Wait at most 20 s for a server, then try again or move on.
      'network-timeout': '20',
      // Plain HTTP radio streams: come back after a dropped connection.
      // Not for HLS: ffmpeg takes the end of every piece without a stated
      // length for a lost connection and waits 1 to 4 s each time. The
      // relay reconnects by itself.
      'stream-lavf-o': relayed || hls
          ? ''
          : 'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=4',
      // HLS: retry a lost segment instead of failing the stream.
      'demuxer-lavf-o': relayed ? 'seg_max_retry=4,live_start_index=0,allowed_extensions=ALL' : 'seg_max_retry=4',
      // One quality only: a short look at the stream is enough.
      'demuxer-lavf-analyzeduration': relayed ? '1.5' : '0',
      // Read ahead and start (or resume after a stall) only with 2 s in
      // hand, so a slow line plays steadily instead of stuttering.
      'cache': 'yes',
      'demuxer-readahead-secs': '20',
      'cache-pause-initial': 'yes',
      'cache-pause-wait': relayed ? '1' : '2',
    };
  }

  Future<void> _open() async {
    final u = url;
    final c = current.value;
    if (u == null || c == null) return;
    final n = ++_opening;
    _want = null;
    _pausedAt = null;
    status.value = PlayerStatus.loading;
    message.value = null;
    buffered.value = 0;
    _openedAt = clock();
    _lastProgress = null;
    _lastBuffer = Duration.zero;
    _arm(const Duration(seconds: 15));
    if (!enabled) return;
    if (relay?.supported != true && fmWave(u) != null) {
      _watchdog?.cancel();
      status.value = PlayerStatus.error;
      message.value = 'د FM څپه یوازې د وینډوز یا اندرایډ اپ اورېدلی شي.';
      return;
    }
    RelayLink? link;
    try {
      link = await relay?.open(u, role: RelayRole.player, maxBitrate: _cap, soundOnly: _soundOnly(c), behind: _behind);
    } on RelayRefused catch (e) {
      if (n == _opening) _next('$e');
      return;
    } on NoReceiver catch (e) {
      if (n != _opening) return;
      if (_source + 1 < _order.length) return _next('$e');
      _watchdog?.cancel();
      status.value = PlayerStatus.error;
      message.value = 'د ${e.mhz} FM لپاره رسیور ونه موندل شو.';
      return;
    } catch (e) {
      debugPrint('relay: $e'); // mpv may still manage
    }
    if (n != _opening) {
      link?.close();
      return;
    }
    _link?.close();
    _link = link;
    _clock.reset();
    final p = _p;
    pace = 1;
    if (p.platform case final NativePlayer native) {
      for (final e in properties(radio: c.isRadio, relayed: link != null, hls: u.contains('.m3u8')).entries) {
        if (_sent[e.key] == e.value) continue;
        _sent[e.key] = e.value;
        try {
          // Dynamic: the web's stand-in for this class has no such method,
          // and is never here.
          await (native as dynamic).setProperty(e.key, e.value);
        } catch (err) {
          debugPrint('mpv ${e.key}: $err');
        }
      }
    }
    if (n != _opening) return;
    await p.open(Media(link?.url ?? u), play: true);
  }

  /// Gives up on a source only if nothing arrived for 15 s, or after a
  /// minute of loading without starting.
  void _arm(Duration after) {
    _watchdog?.cancel();
    _watchdog = Timer(after, () {
      if (status.value != PlayerStatus.loading) return;
      final now = clock();
      final since = now.difference(_openedAt ?? now);
      final last = _lastProgress;
      final moving = last != null && now.difference(last) < const Duration(seconds: 10);
      if (moving && since < const Duration(seconds: 60)) {
        message.value = 'انټرنېټ سست دی، لا ډکېږي…';
        _arm(const Duration(seconds: 5));
      } else {
        _next('nothing arrived in ${since.inSeconds} s');
      }
    });
  }

  void _onError(String e) {
    // mpv also reports what it gets over by itself (a picture decoder this
    // machine does not have, a broken frame). Only a stream that did not
    // open is given up at once; for the rest there is the watchdog.
    final dead = isFatal(e);
    if (dead && (status.value == PlayerStatus.loading || status.value == PlayerStatus.buffering)) {
      _next(e);
    } else {
      debugPrint('player: $e');
    }
  }

  static bool isFatal(String e) {
    final s = e.toLowerCase();
    return s.contains('failed to open http') || s.contains('failed to recognize') || s.contains('no video or audio streams');
  }

  void _next(String why) {
    final c = current.value;
    if (c == null) return;
    debugPrint('source ${_source + 1}/${_order.length} of ${c.id} failed: $why');
    if (_source + 1 < _order.length) {
      _source++;
      _open();
    } else if (!_again) {
      // Every address failed once: a short break in the line, most often.
      _again = true;
      _source = 0;
      _watchdog?.cancel();
      _watchdog = Timer(const Duration(milliseconds: 1500), () {
        if (current.value?.id == c.id && status.value != PlayerStatus.idle) _open();
      });
    } else {
      _watchdog?.cancel();
      status.value = PlayerStatus.error;
      message.value = 'دا چینل اوس نه چلېږي. وروسته بیا هڅه وکړئ.';
    }
  }

  void _sync() {
    final p = _player;
    final c = current.value;
    if (p == null || c == null) return;
    if (status.value == PlayerStatus.error) return;
    final s = p.state;
    final was = status.value;
    final want = _want;
    if (want != null) {
      // mpv has not come to the user's last tap yet: keep showing it.
      if (s.playing != want && clock().difference(_wantAt!) < const Duration(seconds: 3)) return;
      _want = null;
    }
    PlayerStatus next;
    if (s.buffering) {
      next = was == PlayerStatus.loading ? PlayerStatus.loading : PlayerStatus.buffering;
    } else if (s.playing) {
      next = PlayerStatus.playing;
      if (was == PlayerStatus.loading) {
        _watchdog?.cancel();
        _again = false;
        message.value = null;
        final u = url;
        if (u != null) onGood?.call(c.id, u);
      }
    } else {
      next = was == PlayerStatus.loading ? PlayerStatus.loading : PlayerStatus.paused;
    }
    if (was == PlayerStatus.playing && next == PlayerStatus.buffering) _stalled();
    _clock.running = next == PlayerStatus.playing;
    status.value = next;
  }

  /// Two stalls within 45 s on "auto": the line cannot carry this
  /// quality, so reopen at the lowest one.
  void _stalled() {
    final now = clock();
    _stalls
      ..add(now)
      ..removeWhere((t) => now.difference(t) > const Duration(seconds: 45));
    if (_stalls.length < 2) return;
    _stalls.clear();
    if (_quality() == StreamQuality.auto && !_low && current.value?.isRadio == false) {
      _low = true;
      stepped.value = true;
      debugPrint('player: stalls, stepping down to the lowest quality');
      _open().then((_) => message.value = 'انټرنېټ سست دی: ټیټ کیفیت ته واوښتو ترڅو ونه درېږي.');
    } else if (current.value?.isRadio == false && _quality() != StreamQuality.audio) {
      message.value = 'انټرنېټ ډېر سست دی. د کیفیت مینو کې «یوازې غږ» وټاکئ.';
    }
  }

  /// Reopens the channel after the quality setting changed.
  Future<void> applyQuality() async {
    if (current.value == null) return;
    _low = _quality() == StreamQuality.low;
    stepped.value = false;
    _stalls.clear();
    await _open();
  }

  Future<void> toggle() async {
    switch (status.value) {
      case PlayerStatus.error:
        return retry();
      case PlayerStatus.idle:
        return;
      case PlayerStatus.loading:
        return stop();
      case PlayerStatus.playing:
      case PlayerStatus.buffering:
        _tap(false);
        _pausedAt = clock();
        if (enabled) await _p.pause();
      case PlayerStatus.paused:
        final since = _pausedAt;
        // After a long pause the old sound is gone: go to what is on now.
        if (since != null && clock().difference(since) > const Duration(seconds: 45)) return _open();
        _tap(true);
        if (enabled) await _p.play();
    }
  }

  /// Shows the result of a tap before mpv has done it.
  void _tap(bool playing) {
    _want = playing;
    _wantAt = clock();
    _clock.running = playing;
    status.value = playing ? PlayerStatus.playing : PlayerStatus.paused;
  }

  /// Leaves the pause behind and plays what is on air now.
  Future<void> goLive() => current.value == null ? Future.value() : _open();

  Future<void> retry() async {
    _source = 0;
    _again = false;
    await _open();
  }

  Future<void> setVolume(double v) async {
    _volume = v;
    if (_player != null) await _p.setVolume(muted.value ? 0 : v);
  }

  Future<void> toggleMute() async {
    muted.value = !muted.value;
    if (_player != null) await _p.setVolume(muted.value ? 0 : _volume);
  }

  Future<void> stop() async {
    _watchdog?.cancel();
    _opening++;
    _want = null;
    current.value = null;
    status.value = PlayerStatus.idle;
    message.value = null;
    _link?.close();
    _link = null;
    await _player?.stop();
  }

  Future<void> dispose() async {
    _watchdog?.cancel();
    for (final s in _subs) {
      await s.cancel();
    }
    await _player?.dispose();
  }
}
