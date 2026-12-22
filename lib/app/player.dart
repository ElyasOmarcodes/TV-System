import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'channel.dart';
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
class PlayerController {
  PlayerController({
    this.enabled = true,
    StreamQuality Function()? quality,
    this.lastGood,
    this.onGood,
    this.clock = DateTime.now,
  }) : _quality = quality ?? (() => StreamQuality.auto);

  /// False in widget tests (no native player there).
  final bool enabled;
  final StreamQuality Function() _quality;

  /// The source that worked last for a channel id, and where to save it.
  final String? Function(String id)? lastGood;
  final void Function(String id, String url)? onGood;
  final DateTime Function() clock;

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

  Future<void> play(Channel c) async {
    current.value = c;
    final good = lastGood?.call(c.id);
    _order = good != null && c.sources.contains(good) ? [good, ...c.sources.where((u) => u != good)] : c.sources;
    _source = 0;
    _low = _quality() == StreamQuality.low;
    stepped.value = false;
    _stalls.clear();
    await _open();
  }

  /// mpv settings for the chosen quality; set before each open.
  @visibleForTesting
  Map<String, String> properties({required bool radio}) {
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
      'stream-lavf-o': 'reconnect=1,reconnect_streamed=1,reconnect_on_network_error=1,reconnect_delay_max=4',
      // HLS: retry a lost segment instead of failing the stream.
      'demuxer-lavf-o': 'seg_max_retry=4',
      // Read ahead and start (or resume after a stall) only with 2 s in
      // hand, so a slow line plays steadily instead of stuttering.
      'cache': 'yes',
      'demuxer-readahead-secs': '20',
      'cache-pause-initial': 'yes',
      'cache-pause-wait': '2',
    };
  }

  Future<void> _open() async {
    final u = url;
    final c = current.value;
    if (u == null || c == null) return;
    status.value = PlayerStatus.loading;
    message.value = null;
    buffered.value = 0;
    _openedAt = clock();
    _lastProgress = null;
    _lastBuffer = Duration.zero;
    _arm(const Duration(seconds: 15));
    if (!enabled) return;
    final p = _p;
    if (p.platform case final NativePlayer n) {
      for (final e in properties(radio: c.isRadio).entries) {
        try {
          await n.setProperty(e.key, e.value);
        } catch (err) {
          debugPrint('mpv ${e.key}: $err');
        }
      }
    }
    await p.open(Media(u), play: true);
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
    if (status.value == PlayerStatus.loading || status.value == PlayerStatus.buffering) {
      _next(e);
    } else {
      debugPrint('player: $e');
    }
  }

  void _next(String why) {
    final c = current.value;
    if (c == null) return;
    debugPrint('source ${_source + 1}/${_order.length} of ${c.id} failed: $why');
    if (_source + 1 < _order.length) {
      _source++;
      _open();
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
    PlayerStatus next;
    if (s.buffering) {
      next = was == PlayerStatus.loading ? PlayerStatus.loading : PlayerStatus.buffering;
    } else if (s.playing) {
      next = PlayerStatus.playing;
      if (was == PlayerStatus.loading) {
        _watchdog?.cancel();
        message.value = null;
        final u = url;
        if (u != null) onGood?.call(c.id, u);
      }
    } else {
      next = was == PlayerStatus.loading ? PlayerStatus.loading : PlayerStatus.paused;
    }
    if (was == PlayerStatus.playing && next == PlayerStatus.buffering) _stalled();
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
    if (status.value == PlayerStatus.error) return retry();
    if (enabled) await _p.playOrPause();
  }

  Future<void> retry() async {
    _source = 0;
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
    current.value = null;
    status.value = PlayerStatus.idle;
    message.value = null;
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
