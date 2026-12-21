import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_windows/webview_windows.dart' as win;

import 'youtube_view.dart';

/// https origin the embed page is served from (any name works; it never
/// reaches the network: Android loads the page from memory, Windows maps
/// the host to a local folder).
const _origin = 'tv-system.app';

class YoutubeLiveView extends StatelessWidget {
  const YoutubeLiveView({super.key, required this.channelId});

  final String channelId;

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows) return _WindowsView(channelId: channelId);
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      return _MobileView(channelId: channelId);
    }
    return const SizedBox.shrink();
  }
}

class _MobileView extends StatefulWidget {
  const _MobileView({required this.channelId});

  final String channelId;

  @override
  State<_MobileView> createState() => _MobileViewState();
}

class _MobileViewState extends State<_MobileView> {
  late final WebViewController _c = _build();

  WebViewController _build() {
    final c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..loadHtmlString(
        youtubeEmbedPage(widget.channelId),
        baseUrl: 'https://$_origin/',
      );
    final p = c.platform;
    if (p is AndroidWebViewController) {
      p.setMediaPlaybackRequiresUserGesture(false);
    }
    return c;
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _c);
}

class _WindowsView extends StatefulWidget {
  const _WindowsView({required this.channelId});

  final String channelId;

  @override
  State<_WindowsView> createState() => _WindowsViewState();
}

class _WindowsViewState extends State<_WindowsView> {
  final _c = win.WebviewController();
  String? _error;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final dir = Directory(
        '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}yt',
      );
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}${widget.channelId}.html');
      await file.writeAsString(youtubeEmbedPage(widget.channelId));
      await _c.initialize();
      await _c.setBackgroundColor(Colors.black);
      await _c.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.deny);
      await _c.addVirtualHostNameMapping(
        _origin,
        dir.path,
        win.WebviewHostResourceAccessKind.allow,
      );
      await _c.loadUrl('https://$_origin/${widget.channelId}.html');
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      // Usually: the WebView2 runtime is missing (Windows 10 before 2021).
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'د YouTube پلیر د پرانیستلو لپاره Microsoft Edge WebView2 ته اړتیا ده.',
            style: TextStyle(color: Colors.white),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (!_ready) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return win.Webview(_c);
  }
}
