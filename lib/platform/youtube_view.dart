/// Embedded YouTube live player, per platform:
/// web → an <iframe>; Android → a WebView; Windows → WebView2.
library;

export 'youtube_view_stub.dart'
    if (dart.library.js_interop) 'youtube_view_web.dart'
    if (dart.library.io) 'youtube_view_io.dart';

/// YouTube's own "current live stream of this channel" embed address.
/// Shows YouTube's offline screen when the channel is not live.
String youtubeLiveEmbedUrl(String channelId) =>
    'https://www.youtube.com/embed/live_stream?channel=$channelId'
    '&autoplay=1&playsinline=1&rel=0';

String youtubeChannelLiveUrl(String channelId) =>
    'https://www.youtube.com/channel/$channelId/live';

/// A small page that hosts the embed. YouTube refuses to play embeds that
/// have no page origin (error 153), so native WebViews load this page from
/// an https origin instead of opening the embed address directly.
String youtubeEmbedPage(String channelId) => '''<!DOCTYPE html>
<html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>html,body{margin:0;height:100%;background:#000;overflow:hidden}
iframe{position:absolute;inset:0;width:100%;height:100%;border:0}</style></head>
<body><iframe src="${youtubeLiveEmbedUrl(channelId)}"
allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
referrerpolicy="strict-origin-when-cross-origin" allowfullscreen></iframe></body></html>''';
