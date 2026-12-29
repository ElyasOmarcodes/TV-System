import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path_provider/path_provider.dart';

import 'core/keep.dart';
import 'core/teacher.dart';
import 'ui/arrows.dart';
import 'ui/door.dart';
import 'ui/look.dart';
import 'ui/scope.dart';
import 'ui/words.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['IBM Plex Sans Arabic'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  runApp(School(Teacher(await Keep.load(), dir: await _folder())..watch()));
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
  const School(this.teacher, {super.key, this.sound = true, this.still = false});

  final Teacher teacher;

  /// False in tests: there is no player.
  final bool sound;

  /// Nothing moves, whatever was chosen (tests).
  final bool still;

  @override
  Widget build(BuildContext context) => Scope(
        teacher: teacher,
        sound: sound,
        child: ListenableBuilder(
          listenable: teacher.keep.looks,
          builder: (context, _) => MaterialApp(
            title: programName,
            debugShowCheckedModeBanner: false,
            locale: const Locale('ps'),
            supportedLocales: const [Locale('ps'), Locale('fa'), Locale('en')],
            localizationsDelegates: const [...GlobalMaterialLocalizations.delegates, _PsCupertino()],
            theme: Look.theme(teacher.keep, dark: false, still: still),
            darkTheme: Look.theme(teacher.keep, dark: true, still: still),
            themeMode: switch (teacher.keep.light.value) { 'light' => ThemeMode.light, 'dark' => ThemeMode.dark, _ => ThemeMode.system },
            // The size the device has, times what was chosen here.
            builder: (context, child) {
              final m = MediaQuery.of(context), k = teacher.keep.letters.value;
              return MediaQuery(data: m.copyWith(textScaler: k == 1 ? m.textScaler : TextScaler.linear(m.textScaler.scale(16) / 16 * k)), child: Arrows(child: child!));
            },
            home: const Door(),
          ),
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
