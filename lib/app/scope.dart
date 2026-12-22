import 'package:material_ui/material_ui.dart';

import '../captions/capture/capture.dart';
import '../captions/hub.dart';
import '../media/relay.dart';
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
  }) {
    hub.router = _route;
    // Keep the heard caption session in step with the player.
    player.status.addListener(_syncCaptions);
    player.current.addListener(_syncCaptions);
    settings.customChannels.addListener(() => catalog.setCustom(settings.customChannels.value));
    catalog.setCustom(settings.customChannels.value);
  }

  final Settings settings;
  final Catalog catalog;
  final PlayerController player;
  final CaptionHub hub;
  final String? transcriptDir;

  /// Bumped to switch the shell's tab (0 channels, 1 live text, 2 settings).
  final tab = ValueNotifier<int>(0);

  /// Desktop: the channel list folded away, the player and text larger.
  final theatre = ValueNotifier<bool>(false);

  /// Captions read the player's own download, so text and sound share one
  /// clock.
  Future<AudioRoute?> _route(String url, {double? Function()? from}) async {
    final relay = player.relay;
    if (relay == null || !relay.supported) return null;
    final link = await relay.open(url, role: RelayRole.capture, maxBitrate: PlayerController.autoCap, from: from);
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

  /// Starts or stops live captions for [c]. Returns an error text (Pashto)
  /// when they cannot start.
  String? toggleCaptions(Channel c) {
    if (hub.isOn(c.id)) {
      hub.stop(c.id);
      return null;
    }
    if (!settings.hasKey) return 'لومړی په تنظیماتو کې د Gemini API کیلي ورکړئ.';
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
