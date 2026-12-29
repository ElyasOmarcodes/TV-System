import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'core/keep.dart';
import 'core/teacher.dart';
import 'ui/door.dart';
import 'ui/look.dart';
import 'ui/scope.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield const LicenseEntryWithLineBreaks(['Noto Kufi Arabic', 'Noto Naskh Arabic'], 'Copyright The Noto Project Authors\n\nSIL Open Font License 1.1: https://openfontlicense.org');
  });
  runApp(School(Teacher(await Keep.load(), dir: await _folder())));
}

/// Where a voice waits that could not be sent yet.
Future<String?> _folder() async {
  if (kIsWeb) return null;
  try {
    final base = (await getApplicationSupportDirectory()).path;
    return defaultTargetPlatform == TargetPlatform.windows ? '$base\\voices' : '$base/voices';
  } catch (_) {
    return null;
  }
}

class School extends StatelessWidget {
  const School(this.teacher, {super.key, this.sound = true, this.mode = ThemeMode.system});

  final Teacher teacher;

  /// False in tests: there is no player.
  final bool sound;
  final ThemeMode mode;

  @override
  Widget build(BuildContext context) => Scope(
        teacher: teacher,
        sound: sound,
        child: MaterialApp(
          title: programName,
          debugShowCheckedModeBanner: false,
          locale: const Locale('ps'),
          supportedLocales: const [Locale('ps'), Locale('fa'), Locale('en')],
          localizationsDelegates: const [...GlobalMaterialLocalizations.delegates, _PsCupertino()],
          theme: Look.light.theme,
          darkTheme: Look.night.theme,
          themeMode: mode,
          home: const Door(),
        ),
      );
}

/// Pashto is not in the Cupertino localizations; use the default strings.
class _PsCupertino extends LocalizationsDelegate<CupertinoLocalizations> {
  const _PsCupertino();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ps';

  @override
  Future<CupertinoLocalizations> load(Locale locale) => SynchronousFuture<CupertinoLocalizations>(const DefaultCupertinoLocalizations());

  @override
  bool shouldReload(_PsCupertino old) => false;
}
