import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/channels.dart';
import 'data/frequencies.dart';
import 'models.dart';
import 'platform/files.dart' as files;

enum PlaybackStatus { idle, loading, playing, paused, error }

/// What shows the current channel: the app's own player (direct stream)
/// or YouTube's embedded player (YouTube live channels).
enum PlaybackMode { native, youtube }

/// App-wide state: catalogue (built-in + user channels), playback with
/// YouTube fallback, recordings, stream health, favorites, settings and
/// watch/listen time. Saved on the device.
class AppState extends ChangeNotifier {
  AppState({this.enablePlayback = true});

  /// False in widget tests, where no native player exists.
  final bool enablePlayback;

  Player? _player;
  VideoController? _video;
  final List<StreamSubscription<Object?>> _subs = [];
  SharedPreferences? _prefs;
  Timer? _ticker;
  Timer? _timeout;
  Timer? _scheduler;
  Timer? _sleep;

  // ---- catalogue ----
  final List<Channel> customChannels = [];

  List<Channel> get tv =>
      [...tvChannels, ...customChannels.where((c) => c.isTv)];
  List<Channel> get radio =>
      [...radioStations, ...customChannels.where((c) => !c.isTv)];
  List<Channel> get all => [...tv, ...radio];

  Channel? byId(String id) {
    for (final c in all) {
      if (c.id == id) return c;
    }
    return null;
  }

  // ---- frequencies (tuner) ----
  /// Frequencies the user registered.
  final List<Frequency> customFrequencies = [];

  /// User's own link for a built-in frequency: frequency id -> channel id.
  final Map<String, String> frequencyLinks = {};

  /// Last FM frequency the tuner showed.
  double tunerMhz = 105.2;

  List<Frequency> get fmFrequencies => [
        for (final f in fmDirectory)
          if (frequencyLinks[f.id] case final id?) f.copyWith(channelId: id)
          else f,
        ...customFrequencies.where((f) => f.isFm),
      ];

  List<Frequency> get satFrequencies => [
        for (final f in satDirectory)
          if (frequencyLinks[f.id] case final id?) f.copyWith(channelId: id)
          else f,
        ...customFrequencies.where((f) => !f.isFm),
      ];

  /// FM stations on [mhz] (±0.05), in one province or all of them.
  List<Frequency> fmAt(double mhz, {String? province}) => [
        for (final f in fmFrequencies)
          if ((f.mhz - mhz).abs() < 0.05 &&
              (province == null || f.place == province))
            f,
      ];

  /// The FM frequency after (or before) [mhz] that has a station.
  double? seekFm(double mhz, {required bool up, String? province}) {
    final values = {
      for (final f in fmFrequencies)
        if (province == null || f.place == province) f.mhz,
    }.toList()
      ..sort();
    if (up) {
      for (final v in values) {
        if (v > mhz + 0.05) return v;
      }
      return values.isEmpty ? null : values.first;
    }
    for (final v in values.reversed) {
      if (v < mhz - 0.05) return v;
    }
    return values.isEmpty ? null : values.last;
  }

  /// Satellite entries matching a typed transponder (±2 MHz).
  List<Frequency> satMatching(SatQuery q, {String? satellite}) => [
        for (final f in satFrequencies)
          if ((f.mhz - q.mhz).abs() <= 2 &&
              (q.pol == null || f.pol == q.pol) &&
              (satellite == null || f.place == satellite))
            f,
      ];

  /// The channel that plays [f]: its link, else a catalogue station with
  /// the same name (same kind of medium).
  Channel? channelOf(Frequency f) {
    final id = f.channelId;
    if (id != null) return byId(id);
    for (final c in all) {
      if (f.isFm && c.isTv) continue;
      if (sameStation(f.name, c.name) ||
          sameStation(f.name, c.latinName) ||
          (f.latin.isNotEmpty &&
              (sameStation(f.latin, c.latinName) ||
                  sameStation(f.latin, c.name)))) {
        return c;
      }
    }
    return null;
  }

  /// Frequencies linked to [c], for showing "105.2 FM · Kabul" in the UI.
  List<Frequency> frequenciesOf(Channel c) => [
        for (final f in [...fmFrequencies, ...satFrequencies])
          if (f.channelId == c.id) f,
      ];

  /// Moves the tuner; [save] is false while the dial is being dragged.
  void setTuner(double mhz, {bool save = true}) {
    tunerMhz = mhz;
    if (save) _save();
    notifyListeners();
  }

  /// Links [f] to [c] (a built-in frequency keeps the user's link).
  void linkFrequency(Frequency f, Channel c) {
    if (f.custom) {
      final i = customFrequencies.indexWhere((x) => x.id == f.id);
      if (i >= 0) customFrequencies[i] = f.copyWith(channelId: c.id);
    } else {
      frequencyLinks[f.id] = c.id;
    }
    _save();
    notifyListeners();
  }

  void removeFrequency(Frequency f) {
    customFrequencies.removeWhere((x) => x.id == f.id);
    frequencyLinks.remove(f.id);
    _save();
    notifyListeners();
  }

  static const _radioBrowser = [
    'de1.api.radio-browser.info',
    'fi1.api.radio-browser.info',
    'nl1.api.radio-browser.info',
    'at1.api.radio-browser.info',
  ];

  /// Searches radio-browser.info (a free, open directory of 50,000+
  /// internet radio streams) for a station by name. Afghan results first,
  /// then working ones, then the most listened.
  Future<List<Channel>> searchOnline(String name, {String? frequency}) async {
    final first = await _searchRadioBrowser(name, frequency);
    if (first.isNotEmpty) return first;
    // Nothing under the full name: try its most distinctive word
    // ("Shamshad Radio" -> "shamshad").
    final words = normalizeName(name).split(' ')
      ..sort((a, b) => b.length - a.length);
    if (words.isEmpty || words.first.length < 4 ||
        words.first == name.trim().toLowerCase()) {
      return first;
    }
    return _searchRadioBrowser(words.first, frequency);
  }

  Future<List<Channel>> _searchRadioBrowser(
    String name,
    String? frequency,
  ) async {
    for (final host in _radioBrowser) {
      try {
        final uri = Uri.https(host, '/json/stations/search', {
          'name': name.trim(),
          'limit': '25',
          'hidebroken': 'true',
          'order': 'clickcount',
          'reverse': 'true',
        });
        final res = await http.get(uri).timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) continue;
        final list = (jsonDecode(res.body) as List)
            .cast<Map<String, dynamic>>()
            .where((j) => ((j['url_resolved'] as String?) ?? '').isNotEmpty)
            .toList()
          ..sort((a, b) {
            int score(Map<String, dynamic> j) =>
                (j['countrycode'] == 'AF' ? 4 : 0) +
                (j['lastcheckok'] == 1 ? 2 : 0) +
                (sameStation(name, j['name'] as String) ? 1 : 0);
            return score(b) - score(a);
          });
        final known = {for (final c in all) c.streamUrl};
        return [
          for (final j in list.take(12))
            if (!known.contains(j['url_resolved']))
              Channel(
                id: newCustomId(),
                kind: MediaKind.radio,
                name: (j['name'] as String).trim(),
                latinName: (j['name'] as String).trim(),
                frequency: frequency,
                region: j['countrycode'] == 'AF' ? Region.inside : Region.abroad,
                category: Category.general,
                languages: const [],
                streamUrl: j['url_resolved'] as String,
                logoUrl: ((j['favicon'] as String?) ?? '').startsWith('https')
                    ? j['favicon'] as String
                    : null,
                verified: j['lastcheckok'] == 1,
                colorIndex: customChannels.length % 6,
                custom: true,
              ),
        ];
      } catch (_) {
        continue; // try the next mirror
      }
    }
    return const [];
  }

  /// Registers a frequency and finds what plays it, in this order: the
  /// stream address the user gave, a catalogue station of the same name,
  /// the station already on that frequency in that place, and (radio)
  /// an online search by name. Returns the channel to play, or null when
  /// nothing was found (the frequency is still saved).
  Future<(Frequency, Channel?)> registerFrequency({
    required Band band,
    required double mhz,
    required String name,
    required String place,
    String latin = '',
    String? pol,
    int? symbolRate,
    String? streamUrl,
  }) async {
    var f = Frequency(
      id: 'user-${_newId()}',
      band: band,
      mhz: mhz,
      name: name.trim(),
      latin: latin.trim(),
      place: place,
      pol: pol,
      symbolRate: symbolRate,
      source: 'ستاسو ثبت',
      custom: true,
    );
    Channel? c;
    final url = streamUrl?.trim() ?? '';
    if (url.startsWith('http')) {
      c = Channel(
        id: newCustomId(),
        kind: band == Band.fm ? MediaKind.radio : MediaKind.tv,
        name: f.name.isEmpty ? f.label : f.name,
        latinName: f.latin.isEmpty ? f.name : f.latin,
        frequency: band == Band.fm ? f.label : null,
        region: Region.inside,
        category: Category.general,
        languages: const [],
        streamUrl: url,
        colorIndex: customChannels.length % 6,
        custom: true,
      );
      customChannels.add(c);
    }
    c ??= f.name.isEmpty ? null : channelOf(f);
    if (c == null) {
      final same = band == Band.fm
          ? fmAt(mhz, province: place)
          : satMatching(SatQuery(mhz, pol, symbolRate), satellite: place);
      for (final o in same) {
        final oc = channelOf(o);
        if (oc != null && (f.name.isEmpty || sameStation(o.name, f.name))) {
          c = oc;
          if (f.name.isEmpty) f = f.copyWith(name: o.name);
          break;
        }
      }
    }
    if (c == null && band == Band.fm && f.name.isNotEmpty) {
      final found = await searchOnline(
        f.latin.isNotEmpty ? f.latin : f.name,
        frequency: f.label,
      );
      // Link by itself only a clear match (the same station name); other
      // results are left for the user to try and choose (Search online).
      for (final r in found) {
        if (sameStation(r.name, f.latin.isNotEmpty ? f.latin : f.name) ||
            sameStation(r.name, f.name)) {
          c = r;
          customChannels.add(r);
          break;
        }
      }
    }
    if (c != null) f = f.copyWith(channelId: c.id);
    customFrequencies.add(f);
    _save();
    notifyListeners();
    return (f, c);
  }

  /// Saves a channel found online and links it to [f].
  void adoptForFrequency(Frequency f, Channel c) {
    if (!customChannels.any((x) => x.id == c.id)) customChannels.add(c);
    linkFrequency(f, c);
  }

  // ---- playback ----
  Channel? current;
  PlaybackStatus status = PlaybackStatus.idle;
  PlaybackMode mode = PlaybackMode.native;
  String? errorText;
  double volume = 100;

  VideoController? get videoController => _video;
  bool get isPlaying => status == PlaybackStatus.playing;
  bool get isActive => current != null;

  // ---- library ----
  final Set<String> _favorites = {};
  final List<String> recent = [];
  final List<String> recentSearches = [];

  // ---- settings ----
  bool darkMode = false;
  Color accent = const Color(0xFFA70D67);

  /// Prefer YouTube for channels that have both sources.
  bool preferYoutube = false;

  /// 'yyyy-mm-dd' -> [tv seconds, radio seconds].
  final Map<String, List<int>> usage = {};

  // ---- stream health ----
  final Map<String, StreamHealth> health = {};
  bool checking = false;
  int checked = 0;

  StreamHealth healthOf(Channel c) => c.hasDirect
      ? (health[c.id] ?? StreamHealth.unknown)
      : StreamHealth.unknown;

  // ---- sleep timer ----
  DateTime? sleepAt;

  // ---- recordings ----
  final List<Recording> recordings = [];
  final Map<String, Player> _recorders = {};
  bool get canRecord => files.canRecord && enablePlayback;

  Future<void> load() async {
    _scheduler = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _runSchedule(),
    );
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return; // storage unavailable (e.g. sandboxed web frame): run in memory
    }
    final p = _prefs!;
    _favorites.addAll(p.getStringList('favorites') ?? const []);
    recent.addAll(p.getStringList('recent') ?? const []);
    recentSearches.addAll(p.getStringList('searches') ?? const []);
    darkMode = p.getBool('dark') ?? false;
    preferYoutube = p.getBool('preferYoutube') ?? false;
    final a = p.getInt('accent');
    if (a != null) accent = Color(a);
    _decode(p.getString('usage'), (Map<String, dynamic> m) {
      m.forEach((k, v) {
        final l = (v as List).cast<int>();
        usage[k] = [l[0], l[1]];
      });
    });
    _decode(p.getString('custom'), (List<dynamic> l) {
      customChannels.addAll(
        l.map((e) => Channel.fromJson(e as Map<String, dynamic>)),
      );
    });
    _decode(p.getString('frequencies'), (List<dynamic> l) {
      customFrequencies.addAll(
        l.map((e) => Frequency.fromJson(e as Map<String, dynamic>)),
      );
    });
    _decode(p.getString('frequencyLinks'), (Map<String, dynamic> m) {
      m.forEach((k, v) => frequencyLinks[k] = v as String);
    });
    tunerMhz = p.getDouble('tuner') ?? tunerMhz;
    _decode(p.getString('recordings'), (List<dynamic> l) {
      for (final e in l) {
        final r = Recording.fromJson(e as Map<String, dynamic>);
        // A recording cut short by closing the app is kept as finished.
        if (r.status == RecordingStatus.recording) {
          r.status =
              r.path == null ? RecordingStatus.failed : RecordingStatus.done;
        }
        recordings.add(r);
      }
    });
    notifyListeners();
  }

  void _decode<T>(String? raw, void Function(T) use) {
    if (raw == null) return;
    try {
      use(jsonDecode(raw) as T);
    } catch (_) {}
  }

  void _save() {
    final p = _prefs;
    if (p == null) return;
    p.setStringList('favorites', _favorites.toList());
    p.setStringList('recent', recent);
    p.setStringList('searches', recentSearches);
    p.setBool('dark', darkMode);
    p.setBool('preferYoutube', preferYoutube);
    p.setInt('accent', accent.toARGB32());
    p.setString('usage', jsonEncode(usage));
    p.setString(
      'custom',
      jsonEncode([for (final c in customChannels) c.toJson()]),
    );
    p.setString(
      'frequencies',
      jsonEncode([for (final f in customFrequencies) f.toJson()]),
    );
    p.setString('frequencyLinks', jsonEncode(frequencyLinks));
    p.setDouble('tuner', tunerMhz);
    p.setString(
      'recordings',
      jsonEncode([for (final r in recordings) r.toJson()]),
    );
  }

  Player _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;
    final player = Player();
    _player = player;
    _video = VideoController(player);
    _subs.addAll([
      player.stream.playing.listen((playing) {
        if (current == null || mode != PlaybackMode.native) return;
        if (playing) {
          status = PlaybackStatus.playing;
          errorText = null;
          _timeout?.cancel();
          if (current!.hasDirect) health[current!.id] = StreamHealth.online;
        } else if (status == PlaybackStatus.playing) {
          status = PlaybackStatus.paused;
        }
        notifyListeners();
      }),
      player.stream.buffering.listen((buffering) {
        if (current == null ||
            mode != PlaybackMode.native ||
            status == PlaybackStatus.error) {
          return;
        }
        if (buffering && status != PlaybackStatus.paused) {
          status = PlaybackStatus.loading;
        } else if (!buffering && player.state.playing) {
          status = PlaybackStatus.playing;
        }
        notifyListeners();
      }),
      player.stream.error.listen((message) {
        if (current == null || mode != PlaybackMode.native) return;
        _directFailed(message);
      }),
    ]);
    return player;
  }

  /// The direct stream failed: fall back to YouTube when the channel has
  /// it, otherwise show the error.
  void _directFailed(String message) {
    final c = current;
    if (c == null) return;
    _timeout?.cancel();
    if (c.hasDirect) health[c.id] = StreamHealth.offline;
    if (c.hasYoutube) {
      _startYoutube(c);
      return;
    }
    status = PlaybackStatus.error;
    errorText = message;
    notifyListeners();
  }

  void _startYoutube(Channel c) {
    _timeout?.cancel();
    _player?.stop();
    mode = PlaybackMode.youtube;
    // YouTube's player has its own controls and offline screen; we treat
    // it as playing for the UI and time tracking.
    status = PlaybackStatus.playing;
    errorText = null;
    notifyListeners();
  }

  Future<void> play(Channel channel, {bool forceDirect = false}) async {
    current = channel;
    status = PlaybackStatus.loading;
    errorText = null;
    recent
      ..remove(channel.id)
      ..insert(0, channel.id);
    if (recent.length > 12) recent.removeRange(12, recent.length);
    _save();
    _startTicker();
    _timeout?.cancel();

    final useYoutube = channel.hasYoutube &&
        (!channel.hasDirect || (preferYoutube && !forceDirect));
    if (useYoutube) {
      _startYoutube(channel);
      return;
    }
    mode = PlaybackMode.native;
    _timeout = Timer(const Duration(seconds: 25), () {
      if (current?.id == channel.id && status == PlaybackStatus.loading) {
        _directFailed('timeout');
      }
    });
    notifyListeners();
    if (!enablePlayback) {
      _timeout?.cancel();
      status = PlaybackStatus.playing;
      notifyListeners();
      return;
    }
    try {
      final player = _ensurePlayer();
      await player.setVolume(volume);
      await player.open(Media(channel.streamUrl!));
    } catch (e) {
      _directFailed('$e');
    }
  }

  /// Switch the current channel between its direct stream and YouTube.
  void switchSource() {
    final c = current;
    if (c == null || !c.hasDirect || !c.hasYoutube) return;
    if (mode == PlaybackMode.youtube) {
      play(c, forceDirect: true);
    } else {
      _startYoutube(c);
    }
  }

  Future<void> togglePlayPause() async {
    final c = current;
    if (c == null) return;
    if (status == PlaybackStatus.error) return play(c);
    if (mode == PlaybackMode.youtube) return; // YouTube has its own controls
    if (!enablePlayback) {
      status = isPlaying ? PlaybackStatus.paused : PlaybackStatus.playing;
      notifyListeners();
      return;
    }
    await _player?.playOrPause();
  }

  /// Play/pause for a list item: starts it when it is not current.
  void toggle(Channel channel) {
    if (current?.id != channel.id) {
      play(channel);
    } else if (mode == PlaybackMode.native) {
      togglePlayPause();
    }
  }

  Future<void> stop() async {
    current = null;
    status = PlaybackStatus.idle;
    mode = PlaybackMode.native;
    errorText = null;
    _ticker?.cancel();
    _timeout?.cancel();
    _sleep?.cancel();
    sleepAt = null;
    notifyListeners();
    await _player?.stop();
  }

  void setVolume(double v) {
    volume = v;
    _player?.setVolume(v);
    notifyListeners();
  }

  bool isCurrent(Channel c) => current?.id == c.id;

  // ---- sleep timer ----
  void setSleep(Duration d) {
    _sleep?.cancel();
    sleepAt = DateTime.now().add(d);
    _sleep = Timer(d, stop);
    notifyListeners();
  }

  void cancelSleep() {
    _sleep?.cancel();
    sleepAt = null;
    notifyListeners();
  }

  // ---- usage tracking ----
  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  void _startTicker() {
    _ticker?.cancel();
    var unsaved = 0;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final c = current;
      if (c == null || status != PlaybackStatus.playing) return;
      final day = usage.putIfAbsent(dayKey(DateTime.now()), () => [0, 0]);
      day[c.isTv ? 0 : 1]++;
      if (++unsaved >= 30) {
        unsaved = 0;
        final cutoff =
            dayKey(DateTime.now().subtract(const Duration(days: 30)));
        usage.removeWhere((k, _) => k.compareTo(cutoff) < 0);
        _save();
      }
      if ((day[0] + day[1]) % 60 == 0) notifyListeners();
    });
  }

  (int tv, int radio) usageOn(DateTime day) {
    final u = usage[dayKey(day)];
    return u == null ? (0, 0) : (u[0], u[1]);
  }

  // ---- stream health check ----
  /// Requests the first bytes of every direct stream (6 at a time).
  Future<void> checkStreams() async {
    if (checking) return;
    checking = true;
    checked = 0;
    final targets = all.where((c) => c.hasDirect).toList();
    for (final c in targets) {
      health[c.id] = StreamHealth.checking;
    }
    notifyListeners();
    var next = 0;
    Future<void> worker() async {
      while (next < targets.length) {
        final c = targets[next++];
        health[c.id] = await probe(c.streamUrl!);
        checked++;
        notifyListeners();
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) worker()]);
    checking = false;
    notifyListeners();
  }

  int get directCount => all.where((c) => c.hasDirect).length;

  /// Online when the server answers 2xx and sends data within 10 s.
  /// On the web a server that forbids cross-origin reads cannot be
  /// probed, so it stays unknown (it may still play).
  static Future<StreamHealth> probe(String url) async {
    final abort = Completer<void>();
    final client = http.Client();
    try {
      final req = http.AbortableRequest(
        'GET',
        Uri.parse(url),
        abortTrigger: abort.future,
      )..headers['Range'] = 'bytes=0-2047';
      final res = await client.send(req).timeout(const Duration(seconds: 10));
      if (res.statusCode >= 400) return StreamHealth.offline;
      final first =
          await res.stream.first.timeout(const Duration(seconds: 10));
      return first.isNotEmpty ? StreamHealth.online : StreamHealth.offline;
    } on TimeoutException {
      return StreamHealth.offline;
    } catch (_) {
      return kIsWeb ? StreamHealth.unknown : StreamHealth.offline;
    } finally {
      if (!abort.isCompleted) abort.complete();
      client.close();
    }
  }

  // ---- recordings ----
  int _seq = 0;

  String _newId() => '${DateTime.now().microsecondsSinceEpoch}-${_seq++}';

  /// Record [c] from now for [d] in the background; playback stays free.
  Future<Recording?> recordNow(Channel c, Duration d) async {
    if (!canRecord || !c.recordable) return null;
    final r = Recording(
      id: _newId(),
      channelId: c.id,
      channelName: c.name,
      start: DateTime.now(),
      duration: d,
    );
    recordings.insert(0, r);
    await _startRecording(r);
    return r;
  }

  void schedule(Channel c, DateTime start, Duration d) {
    recordings.add(
      Recording(
        id: _newId(),
        channelId: c.id,
        channelName: c.name,
        start: start,
        duration: d,
      ),
    );
    recordings.sort((a, b) => b.start.compareTo(a.start));
    _save();
    notifyListeners();
  }

  bool isRecording(Channel c) => recordings.any(
        (r) => r.channelId == c.id && r.status == RecordingStatus.recording,
      );

  int get activeRecordings =>
      recordings.where((r) => r.status == RecordingStatus.recording).length;

  void _runSchedule() {
    final now = DateTime.now();
    for (final r in [...recordings]) {
      if (r.status != RecordingStatus.scheduled) continue;
      if (!now.isBefore(r.end)) {
        r.status = RecordingStatus.failed; // the app was closed in the slot
        _save();
        notifyListeners();
      } else if (!now.isBefore(r.start)) {
        _startRecording(r);
      }
    }
  }

  Future<void> _startRecording(Recording r) async {
    final c = byId(r.channelId);
    final dir = await files.recordingsDir();
    if (c == null || !c.recordable || dir == null || !canRecord) {
      r.status = RecordingStatus.failed;
      _save();
      notifyListeners();
      return;
    }
    final url = c.streamUrl!;
    final ext = c.isTv || url.contains('.m3u8') ? 'ts' : 'mp3';
    final t = DateTime.now();
    final stamp = '${dayKey(t)}_${t.hour.toString().padLeft(2, '0')}-'
        '${t.minute.toString().padLeft(2, '0')}';
    final safe = c.latinName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    final sep = dir.contains('\\') ? '\\' : '/';
    r.path = '$dir$sep${safe}_$stamp.$ext';
    r.status = RecordingStatus.recording;
    _save();
    notifyListeners();
    try {
      // A muted second player with no video output: mpv's stream-record
      // writes the received stream to the file while it plays.
      final rec = Player(
        configuration: const PlayerConfiguration(vo: 'null', muted: true),
      );
      _recorders[r.id] = rec;
      await _setMpv(rec, 'stream-record', r.path!);
      await rec.open(Media(url));
      final left = r.end.difference(DateTime.now());
      Timer(left.isNegative ? Duration.zero : left, () => stopRecording(r));
    } catch (_) {
      r.status = RecordingStatus.failed;
      await _recorders.remove(r.id)?.dispose();
      _save();
      notifyListeners();
    }
  }

  /// Sets an mpv property (native platforms only; the web build's player
  /// stub has no such method, so it is called dynamically).
  static Future<void> _setMpv(Player p, String name, String value) async {
    if (kIsWeb) return;
    final dynamic native = p.platform;
    await native.setProperty(name, value);
  }

  Future<void> stopRecording(Recording r) async {
    final rec = _recorders.remove(r.id);
    if (rec != null) {
      await _setMpv(rec, 'stream-record', '');
      await rec.dispose();
    }
    if (r.status == RecordingStatus.recording) {
      final size = r.path == null ? 0 : await files.fileSize(r.path!);
      r.status = size > 0 ? RecordingStatus.done : RecordingStatus.failed;
      r.duration = DateTime.now().difference(r.start);
    }
    _save();
    notifyListeners();
  }

  Future<void> removeRecording(Recording r) async {
    if (r.status == RecordingStatus.recording) await stopRecording(r);
    recordings.remove(r);
    if (r.path != null) await files.deleteFile(r.path!);
    _save();
    notifyListeners();
  }

  /// Plays a finished recording in the main player.
  Future<void> playRecording(Recording r) async {
    final path = r.path;
    if (path == null || !enablePlayback) return;
    final c = byId(r.channelId);
    current = Channel(
      id: 'rec-${r.id}',
      kind: c?.kind ?? MediaKind.tv,
      name: '${r.channelName} — ثبت',
      latinName: c?.latinName ?? '',
      region: c?.region ?? Region.inside,
      category: c?.category ?? Category.general,
      languages: c?.languages ?? const [],
      streamUrl: path,
      logoUrl: c?.logoUrl,
      colorIndex: c?.colorIndex ?? 0,
    );
    mode = PlaybackMode.native;
    status = PlaybackStatus.loading;
    notifyListeners();
    await _ensurePlayer().open(Media(path));
  }

  // ---- custom channels ----
  void addCustom(Channel c) {
    customChannels.add(c);
    _save();
    notifyListeners();
  }

  void removeCustom(Channel c) {
    customChannels.removeWhere((x) => x.id == c.id);
    _favorites.remove(c.id);
    _save();
    notifyListeners();
  }

  String newCustomId() => 'custom-${_newId()}';

  /// Parses an M3U/M3U8 playlist (#EXTINF lines) into user channels.
  /// Returns how many were added.
  int importM3u(String text, MediaKind kind) {
    var name = '';
    var logo = '';
    var added = 0;
    final known = {for (final c in all) c.streamUrl};
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.startsWith('#EXTINF')) {
        final comma = line.lastIndexOf(',');
        name = comma >= 0 ? line.substring(comma + 1).trim() : '';
        logo = RegExp(r'tvg-logo="([^"]*)"').firstMatch(line)?.group(1) ?? '';
      } else if (line.startsWith('http') && !known.contains(line)) {
        known.add(line);
        customChannels.add(
          Channel(
            id: newCustomId(),
            kind: kind,
            name: name.isEmpty ? 'چینل ${customChannels.length + 1}' : name,
            latinName: name,
            region: Region.abroad,
            category: Category.general,
            languages: const [],
            streamUrl: line,
            logoUrl: logo.startsWith('http') ? logo : null,
            colorIndex: customChannels.length % 6,
            custom: true,
          ),
        );
        added++;
        name = '';
        logo = '';
      }
    }
    if (added > 0) {
      _save();
      notifyListeners();
    }
    return added;
  }

  // ---- favorites / searches / settings ----
  bool isFavorite(Channel c) => _favorites.contains(c.id);

  List<Channel> get favorites =>
      all.where((c) => _favorites.contains(c.id)).toList();

  List<Channel> get recentChannels => [for (final id in recent) ?byId(id)];

  void toggleFavorite(Channel c) {
    if (!_favorites.remove(c.id)) _favorites.add(c.id);
    _save();
    notifyListeners();
  }

  void addRecentSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    recentSearches
      ..remove(q)
      ..insert(0, q);
    if (recentSearches.length > 6) {
      recentSearches.removeRange(6, recentSearches.length);
    }
    _save();
    notifyListeners();
  }

  void clearSearches() {
    recentSearches.clear();
    _save();
    notifyListeners();
  }

  void setDarkMode(bool v) {
    darkMode = v;
    _save();
    notifyListeners();
  }

  void setPreferYoutube(bool v) {
    preferYoutube = v;
    _save();
    notifyListeners();
  }

  void setAccent(Color c) {
    accent = c;
    _save();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _timeout?.cancel();
    _scheduler?.cancel();
    _sleep?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    for (final r in _recorders.values) {
      r.dispose();
    }
    _player?.dispose();
    super.dispose();
  }
}
