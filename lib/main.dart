import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'app/catalog.dart';
import 'app/player.dart';
import 'app/scope.dart';
import 'app/settings.dart';
import 'captions/capture/capture.dart' as capture;
import 'captions/hub.dart';
import 'captions/spelling.dart';
import 'media/relay.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

/// Where the community-maintained channel directory is published.
final catalogUrl =
    Uri.parse('https://raw.githubusercontent.com/ElyasOmarcodes/TV-System/main/catalog/channels.json');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final settings = await Settings.load();
  final catalog = Catalog(remote: catalogUrl);
  await catalog.load(prefs: settings.prefs);
  final transcripts = await _folders();
  final services = AppServices(
    settings: settings,
    catalog: catalog,
    player: PlayerController(
      quality: () => settings.quality.value,
      lastGood: settings.goodSource,
      onGood: settings.setGoodSource,
      relay: createRelay(),
    ),
    hub: CaptionHub(settings: () => settings.engine, transcriptDir: transcripts),
    transcriptDir: transcripts,
  );
  runApp(TvSystemApp(services: services));
  unawaited(catalog.refresh(settings.prefs));
  unawaited(_loadWords());
}

/// The Pashto word list, once the first screen stands.
Future<void> _loadWords() async {
  await Future<void>.delayed(const Duration(seconds: 2));
  try {
    final data = await rootBundle.load('assets/ps_lexicon.bin');
    PashtoSpeller.shared = await compute(PashtoSpeller.parse, Uint8List.sublistView(data));
  } catch (e) {
    debugPrint('word list: $e');
  }
}

/// Sets the capture pipe folder; returns the transcripts folder.
Future<String?> _folders() async {
  if (kIsWeb) return null;
  try {
    capture.captureTempDir = (await getTemporaryDirectory()).path;
    final base = defaultTargetPlatform == TargetPlatform.android
        ? (await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory())
        : await getApplicationDocumentsDirectory();
    final sep = defaultTargetPlatform == TargetPlatform.windows ? r'\' : '/';
    return '${base.path}${sep}TV-System${sep}transcripts';
  } catch (_) {
    return null;
  }
}

class TvSystemApp extends StatelessWidget {
  const TvSystemApp({super.key, required this.services});

  final AppServices services;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: services,
      // Only a theme change rebuilds the app; everything else updates the
      // widget that shows it.
      child: ValueListenableBuilder<ThemeMode>(
        valueListenable: services.settings.themeMode,
        builder: (context, mode, _) => MaterialApp(
          title: 'ټي وي سیستم',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ps'),
          supportedLocales: const [Locale('ps'), Locale('fa'), Locale('en')],
          localizationsDelegates: const [
            ...GlobalMaterialLocalizations.delegates,
            _PsCupertinoLocalizationsDelegate(),
          ],
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: mode,
          home: const AppShell(),
        ),
      ),
    );
  }
}

/// Pashto is not in the Cupertino localizations; use the default strings.
class _PsCupertinoLocalizationsDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const _PsCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ps';

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      SynchronousFuture<CupertinoLocalizations>(const DefaultCupertinoLocalizations());

  @override
  bool shouldReload(_PsCupertinoLocalizationsDelegate old) => false;
}
