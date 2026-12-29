import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../captions/capture/capture.dart';
import '../captions/hub.dart';
import '../captions/policy.dart';
import '../media/relay.dart';
import '../rules/alert.dart';
import '../rules/alert_store.dart';
import '../rules/judge.dart';
import '../rules/rule_watch.dart';
import '../teach/teacher.dart';
import 'catalog.dart';
import 'channel.dart';
import 'player.dart';
import 'settings.dart';

/// The app's services, created once and handed down the widget tree.
class AppServices {
  AppServices({
    required this.settings,
    required this.catalog,
    required this.player,
    required this.hub,
    this.transcriptDir,
    String? alertDir,
    String? teachDir,
    http.Client? teachClient,
  })  : alerts = AlertStore(dir: alertDir),
        teacher = Teacher(settings, dir: teachDir, client: teachClient) {
    hub.router = _route;
    watch = RuleWatch(
      hub: hub,
      rules: () => settings.rules.value,
      store: alerts,
      judge: Judge(router: () => routerFor(settings.engine)),
      onAlert: (a) => newAlert.value = a,
    );
    player.current.addListener(() => settings.lastChannel.value = player.current.value?.id ?? settings.lastChannel.value);
    // Keep the heard caption session in step with the player.
    player.status.addListener(_syncCaptions);
    player.current.addListener(_syncCaptions);
    hub.addListener(() {
      if (hub.sessions.isEmpty) {
        _pacer?.cancel();
        _pacer = null;
        player.pace = 1;
      } else {
        _pacer ??= Timer.periodic(const Duration(seconds: 1), (_) => _pace());
      }
    });
    settings.writer.addListener(rewrite);
    void receiver() => player.relay?.receiver = settings.receiver.value;
    receiver();
    settings.receiver.addListener(receiver);
    settings.customChannels.addListener(() => catalog.setCustom(settings.customChannels.value));
    catalog.setCustom(settings.customChannels.value);
  }

  final Settings settings;
  final Catalog catalog;
  final PlayerController player;
  final CaptionHub hub;
  final String? transcriptDir;

  /// Warnings the user's rules made, and what makes them.
  final AlertStore alerts;
  late final RuleWatch watch;

  /// This person's place in the class where people teach our model.
  final Teacher teacher;

  /// The newest warning that asks for attention.
  final newAlert = ValueNotifier<Alert?>(null);

  /// The place shown now, one of [Tabs].
  final tab = ValueNotifier<int>(Tabs.home);

  /// Desktop: the channel list folded away, the player and text larger.
  final theatre = ValueNotifier<bool>(false);

  /// The texts that run go on with the writer of now.
  Future<void> rewrite() => settings.canCaption ? hub.restart() : hub.stopAll();

  /// How far behind the newest sound a channel is played.
  static double behind(Settings s) => (s.autoCaptions.value && !s.nearLive.value ? s.engine.lead : null) ?? 14;

  Timer? _pacer;

  /// Lets a station that gave only its newest seconds fall back slowly,
  /// until the text is ready before the sound. Only speech is slowed, by
  /// 5 %; music keeps its beat.
  void _pace() {
    final c = player.current.value;
    final s = c == null ? null : hub.sessionOf(c.id);
    final hand = player.inHand;
    final engine = settings.engine;
    final lead = engine.checks && s?.hearsTwice != true ? null : engine.lead;
    if (s == null || hand == null || lead == null || settings.nearLive.value || player.status.value != PlayerStatus.playing) {
      player.pace = 1;
      return;
    }
    final goal = lead - (player.pace < 1 ? 3 : 6);
    player.pace = hand < goal && s.scene.hasSpeech ? 0.95 : 1;
  }

  /// Captions read the player's own download, so text and sound share one
  /// clock.
  Future<AudioRoute?> _route(String url, {double? Function()? from}) async {
    final relay = player.relay;
    if (relay == null || !relay.supported) return null;
    final link = await relay.open(url,
        role: RelayRole.capture, maxBitrate: PlayerController.autoCap, from: from, behind: behind(settings));
    return link == null ? null : RelayRoute(link, player);
  }

  void _syncCaptions() {
    final c = player.current.value;
    hub.setAudible(c?.id);
    if (c != null) {
      final s = player.status.value;
      hub.setPlaybackPaused(c.id, s != PlayerStatus.playing);
    }
  }

  /// The session [open] started by itself: it follows the channel that is
  /// heard. One the user started (or watches in the live page) stays.
  String? _follows;

  /// Plays [c]; its live text starts with it, unless switched off.
  void open(Channel c) {
    final same = player.current.value?.id == c.id;
    final old = _follows;
    if (old != null && old != c.id) {
      _follows = null;
      hub.stop(old);
    }
    if (!same) player.play(c);
    if (settings.autoCaptions.value && settings.canCaption && !hub.isOn(c.id) && toggleCaptions(c) == null) {
      _follows = c.id;
    }
  }

  /// Something else is to be heard now (a clip, or the microphone).
  void quiet() {
    if (player.status.value == PlayerStatus.playing || player.status.value == PlayerStatus.buffering) unawaited(player.toggle());
  }

  /// The user wants this text to stay when another channel is opened.
  void pin(String id) {
    if (_follows == id) _follows = null;
  }

  bool isPinned(String id) => hub.isOn(id) && _follows != id;

  /// Starts or stops live captions for [c]. Returns an error text (Pashto)
  /// when they cannot start.
  String? toggleCaptions(Channel c) {
    if (hub.isOn(c.id)) {
      if (_follows == c.id) _follows = null;
      hub.stop(c.id);
      return null;
    }
    if (!settings.canCaption) return settings.captionsNeed;
    if (hub.full) return 'تر ${CaptionHubLimits.max} چینلونو زیات په یو وخت نه شي. یو یې بند کړئ.';
    final playing = player.current.value?.id == c.id;
    final target = c.captionTarget;
    // Capture the same source the player found working.
    final url = playing ? player.url : null;
    final urls = url == null ? target.urls : [url, ...target.urls.where((u) => u != url)];
    hub.start(
      target.copyWithUrls(urls),
      audible: playing,
    );
    return null;
  }
}

/// The places of the app.
abstract final class Tabs {
  static const home = 0, live = 1, alerts = 2, rules = 3, teach = 4, settings = 5;
}

class RelayRoute implements AudioRoute {
  RelayRoute(this.link, this.player);

  final RelayLink link;
  final PlayerController player;

  @override
  String get url => link.url;
  @override
  double? get origin => link.origin;
  @override
  double? get heard => player.heardOn(link.source);
  @override
  Future<(Uint8List, String)?> clip(double from, double to) async {
    final c = await link.source.clip(from, to);
    return c == null ? null : (c.bytes, c.extension);
  }

  @override
  void close() => link.close();
}

abstract final class CaptionHubLimits {
  static const max = CaptionHub.maxSessions;
}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.services;

  @override
  bool updateShouldNotify(AppScope oldWidget) => false;
}
