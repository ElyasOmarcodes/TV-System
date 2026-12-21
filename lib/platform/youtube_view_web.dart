import 'dart:ui_web' as ui_web;

import 'package:material_ui/material_ui.dart';
import 'package:web/web.dart' as web;

import 'youtube_view.dart' show youtubeLiveEmbedUrl;

final _registered = <String>{};

class YoutubeLiveView extends StatelessWidget {
  const YoutubeLiveView({super.key, required this.channelId});

  final String channelId;

  @override
  Widget build(BuildContext context) {
    final type = 'yt-live-$channelId';
    if (_registered.add(type)) {
      ui_web.platformViewRegistry.registerViewFactory(type, (int _) {
        return web.HTMLIFrameElement()
          ..src = youtubeLiveEmbedUrl(channelId)
          ..allow = 'autoplay; encrypted-media; picture-in-picture; fullscreen'
          ..allowFullscreen = true
          ..referrerPolicy = 'strict-origin-when-cross-origin'
          ..style.border = '0'
          ..style.width = '100%'
          ..style.height = '100%';
      });
    }
    return HtmlElementView(viewType: type);
  }
}
