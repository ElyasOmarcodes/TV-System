import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'fm_receiver.dart';
import 'frame_clock.dart';
import 'hls.dart';
import 'mp4.dart';
import 'relay_api.dart';
import 'splice.dart';

StreamRelay createRelay() => IoRelay();

/// See [StreamRelay].
class IoRelay implements StreamRelay {
  IoRelay({
    this.userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) TVSystem/1.0',
    this.log,
    this.silentAfter = const Duration(seconds: 5),
  });

  final String userAgent;

  /// How long a silent radio connection is waited for before a second one is
  /// opened beside it. A station sends sound several times a second.
  final Duration silentAfter;
  final void Function(String)? log;

  @override
  bool get supported => true;

  @override
  String receiver = '127.0.0.1:1234';

  @override
  Stream<double>? signalOf(String url) => _sources[url]?._fm?.quality;

  /// How much of each stream stays in memory.
  static const keepSeconds = 150.0;
  static const keepBytes = 40 * 1024 * 1024;

  late final HttpClient http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 25)
    ..maxConnectionsPerHost = 8
    ..userAgent = userAgent
    // Several Afghan stations serve their public stream with an expired
    // certificate. mpv plays those too; nothing private is sent.
    ..badCertificateCallback = (cert, host, port) => _hosts.contains(host);
  final _hosts = <String>{};

  HttpServer? _server;
  Future<HttpServer>? _starting;
  final _token = List.generate(16, (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  final _links = <String, _Link>{};
  final _sources = <String, _Source>{};
  final _playlists = <int, _Playlist>{};
  int _ids = 0;
  bool _closed = false;

  Future<HttpServer> _serve() => _starting ??= () async {
        final s = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        s.autoCompress = false;
        s.listen(_handle, onError: (Object e) => log?.call('relay: $e'));
        return _server = s;
      }();

  String get _base => 'http://127.0.0.1:${_server!.port}/$_token';

  Future<_Source> _source(String url) async {
    final known = _sources[url];
    if (known != null && !known.dead) {
      known.touch();
      await known.ready;
      return known;
    }
    // One receiver hears one wave.
    if (url.startsWith('fm://')) {
      for (final s in [..._sources.values.where((s) => s._fm != null)]) {
        s.dispose();
      }
    }
    final s = _Source(this, url);
    _sources[url] = s;
    try {
      await s.ready;
    } catch (_) {
      if (_sources[url] == s) _sources.remove(url);
      s.dispose();
      rethrow;
    }
    return s;
  }

  @override
  Future<RelayLink?> open(
    String url, {
    required RelayRole role,
    int maxBitrate = 1 << 40,
    bool soundOnly = false,
    double? Function()? from,
    double behind = 14,
  }) async {
    if (_closed || !(url.startsWith('http') || url.startsWith('fm://'))) return null;
    await _serve();
    final s = await _source(url);
    if (s.kind == _Kind.other) return null;
    final link = _Link(this, '${++_ids}', s, role, maxBitrate, soundOnly || role == RelayRole.capture, from, behind);
    _links[link.id] = link;
    s.links++;
    s.touch();
    if (s.kind == _Kind.hls) {
      try {
        await link.prepare();
      } catch (_) {
        link.close();
        rethrow;
      }
    }
    return link;
  }

  @override
  void warm(String url, {int maxBitrate = 1 << 40, bool soundOnly = false, double behind = 14}) {
    if (_closed || !url.startsWith('http')) return;
    unawaited(() async {
      try {
        final s = await _source(url);
        if (s.kind != _Kind.hls) return;
        final link = _Link(this, 'w', s, RelayRole.player, maxBitrate, soundOnly, null, behind);
        await link.prepare();
      } catch (_) {
        // The real open will say what is wrong.
      }
    }());
  }

  Future<void> _handle(HttpRequest r) async {
    final res = r.response;
    try {
      final p = r.uri.pathSegments;
      if (p.length < 3 || p[0] != _token) {
        res.statusCode = 404;
      } else if (p[1] == 'l') {
        final link = _links[p[2]];
        if (link == null) {
          res.statusCode = 410;
        } else if (p.length == 4) {
          await link.serveOpen(res);
        } else {
          await link.servePlaylist(res, int.parse(p[3]), p[4]);
        }
      } else if (p[1] == 's' && p.length == 4) {
        final list = _playlists[int.parse(p[2])];
        await list?.serveSegment(res, int.parse(p[3].split('.').first));
        if (list == null) res.statusCode = 410;
      } else if (p[1] == 'm' && p.length == 4) {
        final list = _playlists[int.parse(p[2])];
        await list?.serveMap(res, int.parse(p[3].split('.').first));
        if (list == null) res.statusCode = 410;
      } else {
        res.statusCode = 404;
      }
    } catch (e) {
      try {
        res.statusCode = 502;
      } catch (_) {} // the answer had begun
    }
    try {
      await res.close();
    } catch (_) {} // the reader left
  }

  /// GET with the relay's settings. The caller reads the body.
  Future<(HttpClientResponse, Uri)> get(Uri uri, {HlsRange? range, int? fromByte}) async {
    _hosts.add(uri.host);
    final q = await http.getUrl(uri).timeout(const Duration(seconds: 12));
    q.headers.set('Accept', '*/*');
    q.headers.removeAll(HttpHeaders.acceptEncodingHeader);
    if (range != null) q.headers.set('Range', range.header);
    final res = await q.close().timeout(const Duration(seconds: 15));
    var at = uri;
    for (final r in res.redirects) {
      at = at.resolveUri(r.location);
      _hosts.add(at.host);
    }
    if (res.statusCode >= 400) {
      unawaited(res.drain<void>().catchError((_) {}));
      throw RelayRefused(res.statusCode);
    }
    return (res, at);
  }

  Future<(String, Uri)> text(Uri uri) async {
    final (res, at) = await get(uri);
    final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join().timeout(const Duration(seconds: 15));
    return (body, at);
  }

  @override
  Future<void> close() async {
    _closed = true;
    for (final s in [..._sources.values]) {
      s.dispose();
    }
    _sources.clear();
    _links.clear();
    await _server?.close(force: true);
    http.close(force: true);
  }
}

/// The head of a WAV file: 48 kHz, mono, 16 bit.
Uint8List wavHead(int bytes) {
  final b = ByteData(44);
  void tag(int at, String s) {
    for (var i = 0; i < 4; i++) {
      b.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  b.setUint32(4, bytes + 36, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  b
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, 48000, Endian.little)
    ..setUint32(28, 96000, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  tag(36, 'data');
  b.setUint32(40, bytes, Endian.little);
  return b.buffer.asUint8List();
}

enum _Kind { hls, radio, other }

class _Link implements RelayLink {
  _Link(this.relay, this.id, this.source, this.role, this.maxBitrate, this.soundOnly, this.from, this.behind);

  final IoRelay relay;
  final String id;
  @override
  final _Source source;
  final RelayRole role;
  final int maxBitrate;
  final bool soundOnly;
  final double? Function()? from;
  final double behind;

  @override
  double? origin;

  bool closed = false;
  _Playlist? _main;
  _Playlist? _sound;
  int _bandwidth = 1000000;
  String? _codecs;
  int _epoch = 0;
  final _starts = <int, (int, int)>{};

  @override
  String get url => '${relay._base}/l/$id/open${source.kind == _Kind.hls ? '.m3u8' : source.extension}';

  /// Chooses the quality and loads its playlist; a quality whose playlist
  /// does not answer gives way to the next one.
  Future<void> prepare() async {
    while (true) {
      try {
        return await _prepare();
      } catch (_) {
        final v = _variant;
        final left = source.master?.variants.where((e) => !source.broken.contains(e.uri)).length ?? 0;
        if (v == null || left < 2) rethrow;
        source.broken.add(v.uri);
      }
    }
  }

  HlsVariant? _variant;

  Future<void> _prepare() async {
    final m = source.master;
    if (m == null) {
      _main = source.playlist(source.at);
    } else {
      final v = _variant = m.pick(maxBitrate, broken: source.broken);
      if (v == null) throw const RelayRefused(404);
      final sound = m.soundOnly(v);
      if (soundOnly && sound != null) {
        _main = source.playlist(sound);
        _bandwidth = 128000;
      } else {
        _main = source.playlist(v.uri);
        _bandwidth = v.bandwidth;
        _codecs = v.codecs;
        final a = soundOnly ? null : m.audioOf(v);
        if (a != null && a.uri != v.uri) _sound = source.playlist(a.uri);
        if (!soundOnly) source.video = (_main!, _sound);
      }
    }
    await Future.wait([_main!.refresh(), if (_sound != null) _sound!.refresh()]);
    // The first piece is on its way before mpv asks for it.
    final start = _start();
    _main!.preload(start);
    if (_sound != null) _sound!.preload(_sound!.at(_main!.seg(start)?.start ?? 0));
  }

  int _start() {
    final list = _main!;
    if (list.segs.isEmpty) throw const RelayRefused(404);
    if (list.ended) return list.segs.first.seq;
    final wanted = from?.call();
    if (wanted != null) return list.at(wanted);
    // Far enough behind the newest piece to ride out a slow moment.
    var i = list.segs.length - 1;
    var have = list.segs[i].duration;
    var n = 1;
    while (i > 0 && (n < 3 || have < behind)) {
      i--;
      n++;
      have += list.segs[i].duration;
    }
    return list.segs[i].seq;
  }

  Future<void> serveOpen(HttpResponse res) async {
    source.touch();
    if (source.kind == _Kind.radio) {
      await source.serveRadio(res, this);
      return;
    }
    await Future.wait([_main!.refresh(), if (_sound != null) _sound!.refresh()]);
    final start = _start();
    final first = _main!.seg(start)!;
    origin = first.start;
    final n = ++_epoch;
    _starts[n] = (start, _sound == null ? 0 : _sound!.at(first.start + 0.05));
    first.load();
    if (_sound == null) {
      _sendPlaylist(res, '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=$_bandwidth\n'
          '${relay._base}/l/$id/$n/v.m3u8\n');
      return;
    }
    _sendPlaylist(res, '#EXTM3U\n#EXT-X-VERSION:6\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="a",DEFAULT=YES,AUTOSELECT=YES,URI="${relay._base}/l/$id/$n/a.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=$_bandwidth,${_codecs == null ? '' : 'CODECS="$_codecs",'}AUDIO="a"\n'
        '${relay._base}/l/$id/$n/v.m3u8\n');
  }

  Future<void> servePlaylist(HttpResponse res, int epoch, String name) async {
    source.touch();
    final list = name.startsWith('a') ? _sound : _main;
    final start = _starts[epoch];
    if (list == null || start == null) {
      res.statusCode = 404;
      return;
    }
    await list.refresh();
    _sendPlaylist(res, list.write(name.startsWith('a') ? start.$2 : start.$1));
  }

  /// With its length: ffmpeg otherwise waits for more.
  static void _sendPlaylist(HttpResponse res, String text) {
    final b = utf8.encode(text);
    res.headers.contentType = ContentType('application', 'vnd.apple.mpegurl');
    res.contentLength = b.length;
    res.add(b);
  }

  @override
  void close() {
    if (closed) return;
    closed = true;
    relay._links.remove(id);
    source.links--;
    source.touch();
  }
}

class _Source implements RelaySource {
  _Source(this.relay, this.url) {
    ready = _probe();
    _idle = Timer.periodic(const Duration(seconds: 5), (_) {
      if (links <= 0 && DateTime.now().difference(_touched) > const Duration(seconds: 20)) dispose();
    });
  }

  final IoRelay relay;
  @override
  final String url;
  late final Future<void> ready;
  late final Timer _idle;
  DateTime _touched = DateTime.now();
  int links = 0;
  bool dead = false;
  _Kind kind = _Kind.other;

  /// After redirects.
  late Uri at = Uri.parse(url);
  HlsMaster? master;

  /// Qualities whose playlist did not answer.
  final broken = <Uri>{};
  final playlists = <Uri, _Playlist>{};

  /// The playlists of the picture somebody watches (or watched).
  (_Playlist, _Playlist?)? video;
  String extension = '';

  /// The broadcast time that is 0 on the stream clock.
  DateTime? zero;

  @override
  int bytesIn = 0;

  void touch() => _touched = DateTime.now();

  @override
  double get edge => kind == _Kind.radio
      ? clock.seconds
      : playlists.values.fold<double>(0, (m, p) => p.segs.isEmpty ? m : max(m, p.segs.last.end));

  _Playlist playlist(Uri uri) => playlists.putIfAbsent(uri, () {
        final p = _Playlist(this, ++relay._ids, uri);
        relay._playlists[p.id] = p;
        return p;
      });

  FmReceiver? _fm;

  Future<void> _tune(double mhz) async {
    try {
      final fm = await FmReceiver.open(mhz, relay.receiver);
      if (dead) return fm.close();
      _fm = fm;
      _fmSub = fm.pcm.listen((d) {
        bytesIn += d.length;
        _append(d);
      }, onDone: () => _fmLost(mhz));
    } on NoFmReceiver {
      throw NoReceiver(mhz);
    }
  }

  StreamSubscription<Uint8List>? _fmSub;

  /// The stick was taken out: look for it for a while.
  void _fmLost(double mhz) {
    if (dead) return;
    if (_tries++ > 6) {
      dead = true;
      _wake();
      return;
    }
    Timer(Duration(seconds: 1 + _tries), () async {
      if (dead) return;
      try {
        await _tune(mhz);
        _tries = 0;
      } catch (_) {
        _fmLost(mhz);
      }
    });
  }

  Future<void> _probe() async {
    if (fmWave(url) case final mhz?) {
      clock = PcmClock();
      extension = '.wav';
      kind = _Kind.radio;
      _contentType = ContentType('audio', 'wav');
      return _tune(mhz);
    }
    final (res, to) = await relay.get(Uri.parse(url));
    at = to;
    final type = (res.headers.contentType?.mimeType ?? '').toLowerCase();
    final path = to.path.toLowerCase();
    if (type.contains('mpegurl') || path.endsWith('.m3u8')) {
      final body = await res.transform(const Utf8Decoder(allowMalformed: true)).join().timeout(const Duration(seconds: 15));
      if (!body.trimLeft().startsWith('#EXTM3U')) return;
      if (HlsMaster.matches(body)) {
        master = HlsMaster.parse(body, to);
        kind = _Kind.hls;
      } else if (body.contains('#EXTINF')) {
        kind = _Kind.hls;
        playlist(to).take(HlsMedia.parse(body, to));
      }
      return;
    }
    if (type == 'audio/mpeg' || type == 'audio/mp3' || type == 'audio/aac' || type == 'audio/aacp' || type == 'audio/x-aac') {
      extension = type.contains('aac') ? '.aac' : '.mp3';
      kind = _Kind.radio;
      _contentType = res.headers.contentType;
      _listen(res);
      return;
    }
    unawaited(res.listen((_) {}).cancel());
  }

  // ---- one endless file (Icecast, Shoutcast)

  FrameClock clock = FrameClock();
  bool get _pcm => clock is PcmClock;
  ContentType? _contentType;
  final _chunks = <(int, Uint8List)>[]; // (position, bytes)
  int _end = 0;
  StreamSubscription<List<int>>? _sub;
  Timer? _silent;
  Completer<void> _more = Completer();
  int _tries = 0;

  /// Joins a new connection to the sound of the one before.
  final splice = Splicer();

  /// A second connection, opened because the first one fell silent. The
  /// first stays open meanwhile: whichever sends sound first goes on.
  StreamSubscription<List<int>>? _spare;
  bool _reaching = false;
  DateTime? _outSince;

  /// Without any sound for this long the station counts as gone.
  static const goneAfter = Duration(minutes: 3);

  void _listen(HttpClientResponse res, [DateTime? opened]) {
    final at = opened ?? DateTime.now();
    var heard = false;
    late final StreamSubscription<List<int>> sub;
    sub = res.listen((d) {
      if (!heard) {
        heard = true;
        if (_spare == sub) _spare = null;
        _sub?.cancel();
        _sub = sub;
        splice.opened(at);
      }
      if (_spare case final spare?) {
        // The old connection speaks again: the new one is not needed.
        _spare = null;
        spare.cancel();
      }
      _tries = 0;
      _outSince = null;
      _watch();
      bytesIn += d.length;
      _append(splice.add(d is Uint8List ? d : Uint8List.fromList(d)));
    }, onError: (Object _) => _ended(sub), onDone: () => _ended(sub), cancelOnError: true);
    _spare?.cancel();
    _spare = sub;
    _watch();
  }

  void _ended(StreamSubscription<List<int>> sub) {
    if (_spare == sub) _spare = null;
    if (_sub == sub) _sub = null;
    if (_sub == null && _spare == null) _reach();
  }

  void _watch() {
    _silent?.cancel();
    _silent = Timer(relay.silentAfter, _reach);
  }

  /// Opens a new connection beside the one that ended or fell silent.
  Future<void> _reach() async {
    if (dead || _reaching) return;
    _silent?.cancel();
    _reaching = true;
    final since = _outSince ??= DateTime.now();
    final wait = [0, 1, 2, 4, 8][min(_tries++, 4)];
    if (wait > 0) await Future<void>.delayed(Duration(seconds: wait));
    try {
      if (dead || _outSince == null) return;
      final (res, _) = await relay.get(Uri.parse(url));
      if (dead || _outSince == null) {
        // Over, or the old connection speaks again.
        unawaited(res.listen((_) {}).cancel());
        return;
      }
      _listen(res);
    } catch (_) {
      if (DateTime.now().difference(since) > goneAfter) {
        dead = true;
        _wake();
      } else {
        scheduleMicrotask(_reach);
      }
    } finally {
      _reaching = false;
    }
  }

  void _append(Uint8List d) {
    if (d.isEmpty) return;
    clock.add(d);
    _chunks.add((_end, d));
    _end += d.length;
    while (_chunks.length > 2 && _end - _chunks.first.$1 > (_pcm ? 12 : 4) * 1024 * 1024) {
      _chunks.removeAt(0);
    }
    _wake();
  }

  void _wake() {
    final m = _more;
    _more = Completer();
    m.complete();
  }

  Future<void> serveRadio(HttpResponse res, _Link link) async {
    // Some sound has to be here to know where we are.
    final until = DateTime.now().add(const Duration(seconds: 12));
    while (!clock.locked && !dead && DateTime.now().isBefore(until) && _end < 128 * 1024) {
      await _more.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    }
    final wanted = link.from?.call() ?? clock.seconds - link.behind;
    var pos = _chunks.isEmpty ? 0 : _chunks.first.$1;
    if (clock.locked) {
      final m = clock.at(wanted);
      if (m != null && m.$1 >= pos) {
        pos = m.$1;
        link.origin = m.$2;
      } else {
        // The first whole frame still in memory.
        final f = _pcm ? clock.before(pos) : clock.marks.where((e) => e.$1 >= pos).firstOrNull;
        if (f != null) {
          pos = f.$1;
          link.origin = f.$2;
        }
      }
    }
    res.headers.contentType = _contentType;
    res.bufferOutput = false;
    if (_pcm) res.add(wavHead(0x7FFFFF00));
    var gone = false;
    unawaited(res.done.then((_) => gone = true, onError: (_) => gone = true));
    while (!gone && !dead && !link.closed) {
      final parts = BytesBuilder(copy: false);
      for (final c in _chunks) {
        final end = c.$1 + c.$2.length;
        if (end <= pos) continue;
        parts.add(pos <= c.$1 ? c.$2 : Uint8List.sublistView(c.$2, pos - c.$1));
        pos = end;
      }
      if (parts.length > 0) {
        res.add(parts.takeBytes());
        await res.flush();
      } else {
        await _more.future.timeout(const Duration(seconds: 2), onTimeout: () {});
      }
    }
  }

  @override
  Future<MediaClip?> clip(double from, double to) async {
    if (kind == _Kind.radio) {
      final a = clock.at(from), b = clock.at(to);
      if (a == null || b == null || b.$1 <= a.$1) return null;
      final out = BytesBuilder();
      for (final c in _chunks) {
        final end = c.$1 + c.$2.length;
        if (end <= a.$1 || c.$1 >= b.$1) continue;
        out.add(Uint8List.sublistView(c.$2, max(0, a.$1 - c.$1), min(c.$2.length, b.$1 - c.$1)));
      }
      if (_pcm && out.isNotEmpty) {
        final sound = out.takeBytes();
        out
          ..add(wavHead(sound.length))
          ..add(sound);
      }
      return out.isEmpty ? null : MediaClip(out.takeBytes(), extension.substring(1), a.$2, b.$2);
    }
    if (kind != _Kind.hls) return null;
    var v = video;
    if (v == null) {
      final m = master;
      if (m == null) {
        v = (playlist(at), null);
      } else {
        // Nobody watches it: take a small picture from the server.
        final pick = m.pick(700000, broken: broken);
        if (pick == null) return null;
        final a = m.audioOf(pick);
        v = (playlist(pick.uri), a == null ? null : playlist(a.uri));
      }
      video = v;
    }
    final list = v.$1;
    await list.refresh();
    final segs = [for (final s in list.segs) if (s.end > from && s.start < to) s];
    if (segs.isEmpty) return null;
    final picture = await _joined(list, segs);
    if (picture == null) return null;
    final start = segs.first.start, end = segs.last.end;
    if (segs.first.info.map == null) {
      return MediaClip(picture, segs.first.ext == 'aac' ? 'aac' : 'ts', start, end);
    }
    Uint8List? sound;
    final other = v.$2;
    if (other != null) {
      await other.refresh();
      final heard = [for (final s in other.segs) if (s.end > start + 0.1 && s.start < end - 0.1) s];
      if (heard.isNotEmpty) sound = await _joined(other, heard);
    }
    return MediaClip(joinMp4(picture, sound) ?? joinMp4(picture) ?? picture, 'mp4', start, end);
  }

  Future<Uint8List?> _joined(_Playlist list, List<_Seg> segs) async {
    final out = BytesBuilder(copy: false);
    if (segs.first.info.map != null) {
      final data = await list.mapOf(segs.first.info).load();
      if (data == null) return null;
      out.add(data);
    }
    for (final s in segs) {
      final data = await s.load();
      if (data != null) out.add(data);
    }
    return out.isEmpty ? null : out.takeBytes();
  }

  void dispose() {
    if (dead && !_idle.isActive) return;
    dead = true;
    _idle.cancel();
    _silent?.cancel();
    _sub?.cancel();
    _spare?.cancel();
    _fmSub?.cancel();
    _fm?.close();
    _wake();
    if (relay._sources[url] == this) relay._sources.remove(url);
    for (final p in playlists.values) {
      relay._playlists.remove(p.id);
    }
    _chunks.clear();
  }
}

class _Playlist {
  _Playlist(this.source, this.id, this.uri);

  final _Source source;
  final int id;
  final Uri uri;
  final segs = <_Seg>[];
  final _maps = <String, (int, _File)>{};
  double target = 6;
  int version = 3;
  bool ended = false;
  DateTime? _fetched;
  bool _changed = true;
  Future<void>? _busy;

  _Seg? seg(int seq) {
    if (segs.isEmpty) return null;
    final i = seq - segs.first.seq;
    if (i >= 0 && i < segs.length && segs[i].seq == seq) return segs[i];
    for (final s in segs) {
      if (s.seq == seq) return s;
    }
    return null;
  }

  /// The piece that is on air at [time].
  int at(double time) {
    for (final s in segs) {
      if (s.end > time) return s.seq;
    }
    return segs.isEmpty ? 0 : segs.last.seq;
  }

  Future<void> refresh() {
    final last = _fetched;
    final fresh = Duration(milliseconds: (target * (_changed ? 500 : 250)).round().clamp(500, 4000));
    if (last != null && (ended || DateTime.now().difference(last) < fresh)) return Future.value();
    return _busy ??= () async {
      try {
        final (body, at) = await source.relay.text(uri);
        source.bytesIn += body.length;
        take(HlsMedia.parse(body, at));
      } catch (_) {
        // A lost request: go on with what is known.
        if (segs.isEmpty) rethrow;
      } finally {
        _busy = null;
      }
    }();
  }

  void take(HlsMedia m) {
    _fetched = DateTime.now();
    target = m.target;
    version = m.version;
    ended = m.ended;
    final list = m.segments;
    if (list.isEmpty) return;
    if (segs.isNotEmpty && list.last.seq < segs.first.seq) {
      // The channel's encoder started over with new numbers.
      final end = segs.last.end;
      segs.clear();
      _add(list, end);
      return;
    }
    final known = segs.isEmpty ? -1 : segs.last.seq;
    final fresh = [for (final s in list) if (s.seq > known) s];
    _changed = fresh.isNotEmpty;
    if (fresh.isEmpty) return;
    if (segs.isEmpty) {
      _add(fresh, _align(fresh.first));
    } else {
      final lost = fresh.first.seq - segs.last.seq - 1;
      _add(fresh, segs.last.end + lost * target);
    }
  }

  void _add(List<HlsSegment> list, double at) {
    for (final s in list) {
      segs.add(_Seg(this, s, at));
      at += s.duration;
    }
    // Forget what is old, or too much.
    final edge = segs.last.end;
    var held = segs.fold<int>(0, (n, s) => n + s.size);
    while (segs.length > 3 && !ended && segs.first.seq < list.first.seq &&
        (edge - segs.first.end > IoRelay.keepSeconds || held > IoRelay.keepBytes)) {
      held -= segs.removeAt(0).size;
    }
  }

  /// The place of a second playlist on the clock of the first one.
  double _align(HlsSegment first) {
    final t = first.dateTime;
    final others = [for (final p in source.playlists.values) if (p != this && p.segs.isNotEmpty) p];
    final zero = source.zero;
    if (t != null && zero != null) return t.difference(zero).inMicroseconds / 1e6;
    var at = 0.0;
    if (others.isNotEmpty) {
      final same = others.first.seg(first.seq);
      at = same?.start ?? others.first.segs.first.start;
    }
    if (t != null) source.zero = t.subtract(Duration(microseconds: (at * 1e6).round()));
    return at;
  }

  _File mapOf(HlsSegment s) => _maps.putIfAbsent('${s.map} ${s.mapRange?.header}',
      () => (_maps.length, _File(source, s.map!, s.mapRange))).$2;

  String write(int from) {
    final b = StringBuffer('#EXTM3U\n#EXT-X-VERSION:${max(version, 3)}\n#EXT-X-TARGETDURATION:${target.ceil()}\n');
    final list = [for (final s in segs) if (s.seq >= from) s];
    b.write('#EXT-X-MEDIA-SEQUENCE:${list.isEmpty ? from : list.first.seq}\n');
    String? key, map;
    for (final s in list) {
      if (s.info.discontinuity && s != list.first) b.write('#EXT-X-DISCONTINUITY\n');
      if (s.info.key != key) {
        key = s.info.key;
        b.write('${key ?? '#EXT-X-KEY:METHOD=NONE'}\n');
      }
      if (s.info.map != null) {
        mapOf(s.info);
        final n = _maps['${s.info.map} ${s.info.mapRange?.header}']!.$1;
        final url = '${source.relay._base}/m/$id/$n.mp4';
        if (url != map) {
          map = url;
          b.write('#EXT-X-MAP:URI="$url"\n');
        }
      }
      b.write('#EXTINF:${s.duration.toStringAsFixed(5)},\n${source.relay._base}/s/$id/${s.seq}.${s.ext}\n');
    }
    if (ended) b.write('#EXT-X-ENDLIST\n');
    return b.toString();
  }

  /// Gets the piece [seq] and what is needed to play it.
  void preload(int seq) {
    final s = seg(seq);
    if (s == null) return;
    if (s.info.map != null) unawaited(mapOf(s.info).load());
    unawaited(s.load());
  }

  Future<void> serveSegment(HttpResponse res, int seq) async {
    source.touch();
    final s = seg(seq);
    if (s == null) {
      res.statusCode = 404;
      return;
    }
    // Load the next one as well: it is asked for in a moment.
    unawaited(s.load().then((_) => seg(seq + 1)?.load()));
    await s.serve(res);
  }

  Future<void> serveMap(HttpResponse res, int n) async {
    for (final m in _maps.values) {
      if (m.$1 == n) {
        await m.$2.serve(res);
        return;
      }
    }
    res.statusCode = 404;
  }
}

class _Seg extends _File {
  _Seg(_Playlist list, this.info, this.start) : super(list.source, info.uri, info.range);

  final HlsSegment info;

  /// On the stream clock.
  final double start;
  int get seq => info.seq;
  double get duration => info.duration;
  double get end => start + duration;

  String get ext {
    final f = info.uri.pathSegments.isEmpty ? '' : info.uri.pathSegments.last;
    final e = f.contains('.') ? f.split('.').last.toLowerCase() : '';
    return const {'ts', 'aac', 'mp4', 'm4s', 'm4a', 'm4v', 'mp3', 'cmfa', 'cmfv'}.contains(e) ? e : info.map != null ? 'm4s' : 'ts';
  }
}

/// One file, downloaded once and handed on while it arrives.
class _File {
  _File(this.source, this.uri, this.range);

  final _Source source;
  final Uri uri;
  final HlsRange? range;
  final _parts = <Uint8List>[];
  int size = 0;

  /// As the server stated it.
  int? _length;
  bool _done = false;
  bool _failed = false;
  Completer<void> _more = Completer();
  Future<Uint8List?>? _loading;

  void _wake() {
    final m = _more;
    _more = Completer();
    m.complete();
  }

  Future<Uint8List?> load() => _loading ??= () async {
        for (var i = 0; i < 4 && !source.dead; i++) {
          if (i > 0) await Future<void>.delayed(Duration(milliseconds: 400 * i));
          try {
            var skip = size; // these bytes were handed on already
            final (res, _) = await source.relay.get(uri, range: range);
            if (res.contentLength > 0) _length = res.contentLength;
            _wake();
            await for (final d in res.timeout(const Duration(seconds: 12))) {
              source.bytesIn += d.length;
              if (skip >= d.length) {
                skip -= d.length;
                continue;
              }
              final part = d is Uint8List ? d : Uint8List.fromList(d);
              _parts.add(skip == 0 ? part : Uint8List.sublistView(part, skip));
              size += part.length - skip;
              skip = 0;
              _wake();
            }
            _done = true;
            _wake();
            return _bytes();
          } on RelayRefused catch (e) {
            if (e.status == 403 || e.status == 410) break;
          } catch (_) {}
        }
        _failed = true;
        _loading = null; // may be asked for again
        _wake();
        return null;
      }();

  Uint8List _bytes() {
    if (_parts.length == 1) return _parts.first;
    final b = BytesBuilder(copy: false);
    _parts.forEach(b.add);
    final all = b.takeBytes();
    _parts
      ..clear()
      ..add(all);
    return all;
  }

  Future<void> serve(HttpResponse res) async {
    _failed = false;
    unawaited(load());
    if (_done) {
      final all = _bytes();
      res.contentLength = all.length;
      res.add(all);
      return;
    }
    // The first bytes, or the word that there will be none.
    while (size == 0 && !_done && !_failed && !source.dead) {
      await _more.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    }
    final length = _length;
    if (length != null && length >= size) res.contentLength = length;
    res.bufferOutput = false;
    var sent = 0;
    while (true) {
      while (sent < size) {
        // The parts can be joined into one meanwhile: go by position.
        var at = 0;
        for (final p in [..._parts]) {
          final end = at + p.length;
          if (end > sent) {
            res.add(sent <= at ? p : Uint8List.sublistView(p, sent - at));
            sent = end;
          }
          at = end;
        }
        await res.flush();
      }
      if (_done && sent >= size) return;
      if (_failed || source.dead) {
        if (sent == 0) res.statusCode = 404;
        return;
      }
      await _more.future.timeout(const Duration(seconds: 5), onTimeout: () {});
    }
  }
}
