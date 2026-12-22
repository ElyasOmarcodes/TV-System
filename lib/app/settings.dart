import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:shared_preferences/shared_preferences.dart';

import '../captions/policy.dart';
import 'channel.dart';

/// Everything the user can set, saved on the device.
class Settings {
  Settings(this._p);

  final SharedPreferences _p;

  /// The Gemini API key. Stored only on this device.
  final apiKey = ValueNotifier<String>('');
  final engineMode = ValueNotifier<EngineMode>(EngineMode.auto);
  final liveModel = ValueNotifier<String>('gemini-transcribe-live-1');
  final clipModel = ValueNotifier<String>('gemini-3.5-flash-lite');
  final transcribeMusic = ValueNotifier<bool>(false);
  final captionSize = ValueNotifier<double>(20);
  final themeMode = ValueNotifier<ThemeMode>(ThemeMode.system);
  final favourites = ValueNotifier<Set<String>>({});
  final customChannels = ValueNotifier<List<Channel>>([]);
  final volume = ValueNotifier<double>(100);

  static Future<Settings> load() async => Settings(await SharedPreferences.getInstance()).._read();

  SharedPreferences get prefs => _p;

  void _read() {
    apiKey.value = _p.getString('gemini.key') ?? '';
    engineMode.value = EngineMode.values.asNameMap()[_p.getString('engine.mode')] ?? EngineMode.auto;
    liveModel.value = _p.getString('engine.live') ?? liveModel.value;
    clipModel.value = _p.getString('engine.clip') ?? clipModel.value;
    transcribeMusic.value = _p.getBool('engine.music') ?? false;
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

    apiKey.addListener(() => _p.setString('gemini.key', apiKey.value.trim()));
    engineMode.addListener(() => _p.setString('engine.mode', engineMode.value.name));
    liveModel.addListener(() => _p.setString('engine.live', liveModel.value.trim()));
    clipModel.addListener(() => _p.setString('engine.clip', clipModel.value.trim()));
    transcribeMusic.addListener(() => _p.setBool('engine.music', transcribeMusic.value));
    captionSize.addListener(() => _p.setDouble('captions.size', captionSize.value));
    themeMode.addListener(() => _p.setString('theme', themeMode.value.name));
    favourites.addListener(() => _p.setStringList('favourites', favourites.value.toList()));
    volume.addListener(() => _p.setDouble('volume', volume.value));
    customChannels.addListener(() => _p.setString(
        'channels.custom', jsonEncode([for (final c in customChannels.value) c.toJson()])));
  }

  EngineSettings get engine => EngineSettings(
        apiKey: apiKey.value.trim(),
        mode: engineMode.value,
        liveModel: liveModel.value.trim().isEmpty ? 'gemini-transcribe-live-1' : liveModel.value.trim(),
        clipModel: clipModel.value.trim().isEmpty ? 'gemini-3.5-flash-lite' : clipModel.value.trim(),
        transcribeMusic: transcribeMusic.value,
      );

  bool get hasKey => apiKey.value.trim().isNotEmpty;

  void toggleFavourite(String id) {
    final s = {...favourites.value};
    if (!s.remove(id)) s.add(id);
    favourites.value = s;
  }
}
