import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import '../captions/engines/model_router.dart';
import '../captions/policy.dart';
import '../rules/rule.dart';
import '../rules/templates.dart';
import 'channel.dart';

/// Everything the user can set, saved on the device.
class Settings {
  Settings(this._p);

  final SharedPreferences _p;

  /// The Gemini API key. Stored only on this device.
  final apiKey = ValueNotifier<String>('');
  final writer = ValueNotifier<CaptionWriter>(CaptionWriter.gemini);

  /// The address of our own speech model, and its token (of the type
  /// "Read"). Stored only on this device.
  final server = ValueNotifier<String>('');
  final serverToken = ValueNotifier<String>('');

  /// The class where people teach that model: its address, and the code
  /// this person was invited with. Its owner has none: the token above is
  /// theirs.
  final teachServer = ValueNotifier<String>('');
  final teachCode = ValueNotifier<String>('');

  /// The owner's own notebook on Kaggle, where the training is started.
  final teachNotebook = ValueNotifier<String>('');
  final engineMode = ValueNotifier<EngineMode>(EngineMode.auto);
  /// Who corrects the text of our own model.
  final textModel = ValueNotifier<TextModel>(TextModel.gemini);
  final checkScope = ValueNotifier<CheckScope>(CheckScope.all);
  final skipSongs = ValueNotifier<bool>(false);

  /// Video quality: auto picks by the network, low saves data.
  final quality = ValueNotifier<StreamQuality>(StreamQuality.auto);
  final captionSize = ValueNotifier<double>(20);
  final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);
  final favourites = ValueNotifier<Set<String>>({});
  final customChannels = ValueNotifier<List<Channel>>([]);
  final volume = ValueNotifier<double>(100);

  /// What to watch for (the rules page).
  final rules = ValueNotifier<List<Rule>>([]);

  /// The introduction was seen.
  final introSeen = ValueNotifier<bool>(false);

  /// The channel heard last, for "go on listening".
  final lastChannel = ValueNotifier<String?>(null);

  /// Captions start with every channel that is opened.
  final autoCaptions = ValueNotifier<bool>(true);

  /// The player stays closer to the moment on air: the text is right a
  /// little later than its sound, instead of before it.
  final nearLive = ValueNotifier<bool>(false);

  /// Coming words are shown dimly before they are heard.
  final showAhead = ValueNotifier<bool>(true);

  /// Glass, blur and moving pictures. Off: flat surfaces, for old phones.
  final effects = ValueNotifier<bool>(true);

  /// A short buzz under the finger (phones).
  final haptics = ValueNotifier<bool>(true);

  /// Where the FM receiver (rtl_tcp) is.
  final receiver = ValueNotifier<String>('127.0.0.1:1234');

  /// A sound with every new warning.
  final alertSound = ValueNotifier<bool>(true);

  static Future<Settings> load() async {
    final s = Settings(await SharedPreferences.getInstance()).._read();
    // The model router keeps which models rest and their learned limits.
    ModelRouter.store = _PrefsRouterStore(s._p);
    return s;
  }

  SharedPreferences get prefs => _p;

  void _read() {
    apiKey.value = _p.getString('gemini.key') ?? '';
    writer.value = CaptionWriter.values.asNameMap()[_p.getString('engine.writer')] ?? CaptionWriter.gemini;
    textModel.value = TextModel.values.asNameMap()[_p.getString('engine.text')] ?? TextModel.gemini;
    server.value = _p.getString('sammaa.server') ?? '';
    serverToken.value = _p.getString('sammaa.token') ?? '';
    teachServer.value = _p.getString('teach.server') ?? '';
    teachCode.value = _p.getString('teach.code') ?? '';
    teachNotebook.value = _p.getString('teach.notebook') ?? '';
    engineMode.value = EngineMode.values.asNameMap()[_p.getString('engine.mode')] ?? EngineMode.auto;
    checkScope.value = CheckScope.values.asNameMap()[_p.getString('engine.check')] ?? CheckScope.all;
    skipSongs.value = _p.getBool('engine.skipSongs') ?? false;
    quality.value = StreamQuality.values.asNameMap()[_p.getString('video.quality')] ?? StreamQuality.auto;
    captionSize.value = _p.getDouble('captions.size') ?? 20;
    themeMode.value = ThemeMode.values.asNameMap()[_p.getString('theme')] ?? ThemeMode.system;
    favourites.value = (_p.getStringList('favourites') ?? const []).toSet();
    volume.value = _p.getDouble('volume') ?? 100;
    try {
      final raw = _p.getString('channels.custom');
      if (raw != null) {
        customChannels.value = [
          for (final j in (jsonDecode(raw) as List).cast<Map<String, dynamic>>()) Channel.fromJson(j, custom: true),
        ];
      }
    } catch (_) {}

    introSeen.value = _p.getBool('intro.seen') ?? false;
    lastChannel.value = _p.getString('player.last');
    autoCaptions.value = _p.getBool('captions.auto') ?? true;
    nearLive.value = _p.getBool('captions.nearLive') ?? false;
    showAhead.value = _p.getBool('captions.ahead') ?? true;
    effects.value = _p.getBool('look.effects') ?? true;
    haptics.value = _p.getBool('look.haptics') ?? true;
    receiver.value = _p.getString('fm.receiver') ?? '127.0.0.1:1234';
    alertSound.value = _p.getBool('alerts.sound') ?? true;
    try {
      final raw = _p.getString('rules');
      rules.value = raw == null
          ? [for (final id in _firstRules) templateById[id]!.copyWith(enabled: id != 'phone-call')]
          : [for (final j in (jsonDecode(raw) as List).cast<Map<String, dynamic>>()) Rule.fromJson(j)];
    } catch (_) {}

    effects.addListener(() => _p.setBool('look.effects', effects.value));
    haptics.addListener(() => _p.setBool('look.haptics', haptics.value));
    receiver.addListener(() => _p.setString('fm.receiver', receiver.value));
    alertSound.addListener(() => _p.setBool('alerts.sound', alertSound.value));
    introSeen.addListener(() => _p.setBool('intro.seen', introSeen.value));
    lastChannel.addListener(() => lastChannel.value == null ? null : _p.setString('player.last', lastChannel.value!));
    autoCaptions.addListener(() => _p.setBool('captions.auto', autoCaptions.value));
    nearLive.addListener(() => _p.setBool('captions.nearLive', nearLive.value));
    showAhead.addListener(() => _p.setBool('captions.ahead', showAhead.value));
    rules.addListener(() => _p.setString('rules', jsonEncode([for (final r in rules.value) r.toJson()])));
    apiKey.addListener(() => _p.setString('gemini.key', apiKey.value.trim()));
    writer.addListener(() => _p.setString('engine.writer', writer.value.name));
    textModel.addListener(() => _p.setString('engine.text', textModel.value.name));
    server.addListener(() => _p.setString('sammaa.server', server.value.trim()));
    serverToken.addListener(() => _p.setString('sammaa.token', serverToken.value.trim()));
    teachServer.addListener(() => _p.setString('teach.server', teachServer.value.trim()));
    teachCode.addListener(() => _p.setString('teach.code', teachCode.value.trim()));
    teachNotebook.addListener(() => _p.setString('teach.notebook', teachNotebook.value.trim()));
    engineMode.addListener(() => _p.setString('engine.mode', engineMode.value.name));
    checkScope.addListener(() => _p.setString('engine.check', checkScope.value.name));
    skipSongs.addListener(() => _p.setBool('engine.skipSongs', skipSongs.value));
    quality.addListener(() => _p.setString('video.quality', quality.value.name));
    captionSize.addListener(() => _p.setDouble('captions.size', captionSize.value));
    themeMode.addListener(() => _p.setString('theme', themeMode.value.name));
    favourites.addListener(() => _p.setStringList('favourites', favourites.value.toList()));
    volume.addListener(() => _p.setDouble('volume', volume.value));
    customChannels.addListener(() => _p.setString(
        'channels.custom', jsonEncode([for (final c in customChannels.value) c.toJson()])));
  }

  EngineSettings get engine => EngineSettings(
        apiKey: apiKey.value.trim(),
        writer: writer.value,
        textModel: textModel.value,
        server: server.value.trim(),
        serverToken: serverToken.value.trim(),
        mode: engineMode.value,
        check: checkScope.value,
        skipSongs: skipSongs.value,
      );

  /// Rules a new user finds, to see how they work.
  static const _firstRules = ['breaking', 'blast', 'phone-call'];

  /// Adds [r], or replaces the rule with its id.
  void saveRule(Rule r) {
    final l = [...rules.value];
    final i = l.indexWhere((x) => x.id == r.id);
    i < 0 ? l.insert(0, r) : l[i] = r;
    rules.value = l;
  }

  void removeRule(String id) => rules.value = [for (final r in rules.value) if (r.id != id) r];

  /// Changes when captions may start, or may not any more.
  late final Listenable captionAccess = Listenable.merge([writer, apiKey, server]);

  bool get canCaption => engine.ready;

  /// What captions still need, for the user.
  String get captionsNeed => switch (writer.value) {
        CaptionWriter.gemini => 'لومړی په تنظیماتو کې د Gemini API کیلي ورکړئ.',
        CaptionWriter.sammaa => 'لومړی په تنظیماتو کې د سمّاع سرور ونښلوئ.',
      };

  /// The source that played last for each channel: tried first next time.
  late final Map<String, String> _good = () {
    try {
      final raw = _p.getString('player.good');
      if (raw != null) return (jsonDecode(raw) as Map).cast<String, String>();
    } catch (_) {}
    return <String, String>{};
  }();

  String? goodSource(String id) => _good[id];

  void setGoodSource(String id, String url) {
    if (_good[id] == url) return;
    _good[id] = url;
    _p.setString('player.good', jsonEncode(_good));
  }

  void toggleFavourite(String id) {
    final s = {...favourites.value};
    if (!s.remove(id)) s.add(id);
    favourites.value = s;
  }
}

/// Video quality of the player.
enum StreamQuality {
  /// Starts at a middle quality and moves down when the network is slow.
  auto,

  /// The lowest quality the channel offers (least data).
  low,

  /// The highest quality (fast networks).
  high,

  /// Sound only: no video is downloaded (radio-like, for slow networks).
  audio,
}

class _PrefsRouterStore implements RouterStore {
  _PrefsRouterStore(this._p);

  final SharedPreferences _p;

  @override
  String? read(String key) => _p.getString(key);

  @override
  void write(String key, String value) => _p.setString(key, value);
}
