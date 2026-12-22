import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'package:media_kit/media_kit.dart';

import 'app_state.dart';
import 'models.dart';
import 'screens/browse_screen.dart';
import 'screens/home_screen.dart';
import 'screens/library_screens.dart';
import 'screens/player_screen.dart';
import 'screens/recordings_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/tuner_screen.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  runApp(const TvSystemApp());
}

class TvSystemApp extends StatefulWidget {
  const TvSystemApp({super.key, this.enablePlayback = true});

  /// False in widget tests (no native player there).
  final bool enablePlayback;

  @override
  State<TvSystemApp> createState() => _TvSystemAppState();
}

class _TvSystemAppState extends State<TvSystemApp> {
  late final AppState _state = AppState(enablePlayback: widget.enablePlayback)
    ..load();

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _state,
      builder: (context, _) {
        return MaterialApp(
          title: 'ټي وي سیستم',
          debugShowCheckedModeBanner: false,
          locale: const Locale('ps'),
          supportedLocales: const [Locale('ps'), Locale('fa'), Locale('en')],
          localizationsDelegates: const [
            ...GlobalMaterialLocalizations.delegates,
            _PsCupertinoLocalizationsDelegate(),
          ],
          theme: buildAppTheme(dark: false, accent: _state.accent),
          darkTheme: buildAppTheme(dark: true, accent: _state.accent),
          themeMode: _state.darkMode ? ThemeMode.dark : ThemeMode.light,
          home: AppShell(state: _state),
        );
      },
    );
  }
}

class _Destination {
  const _Destination(this.icon, this.selectedIcon, this.label);

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

const _destinations = <_Destination>[
  _Destination(Icons.home_outlined, Icons.home_rounded, 'کور'),
  _Destination(Icons.live_tv_outlined, Icons.live_tv_rounded, 'تلویزون'),
  _Destination(Icons.radio_outlined, Icons.radio_rounded, 'راډیو'),
  _Destination(Icons.sensors_rounded, Icons.sensors_rounded, 'څپې'),
  _Destination(Icons.favorite_border_rounded, Icons.favorite_rounded, 'خوښې'),
  _Destination(Icons.search_rounded, Icons.search_rounded, 'لټون'),
  _Destination(
    Icons.fiber_manual_record_outlined,
    Icons.fiber_manual_record_rounded,
    'ثبتونه',
  ),
  _Destination(Icons.settings_outlined, Icons.settings_rounded, 'تنظیمات'),
];

/// Responsive shell: dark slim rail on wide screens (right side in RTL,
/// like the reference), flat bottom navigation on phones. Screens stay
/// mounted in an [IndexedStack] so nav taps never reset scroll or state.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.state});

  final AppState state;

  @override
  State<AppShell> createState() => _AppShellState();
}

const _phoneTabs = [0, 1, 2, 3, 6, 7];

class _AppShellState extends State<AppShell> {
  int _tab = 0;

  AppState get state => widget.state;

  void _goTab(int tab) {
    if (tab != _tab) setState(() => _tab = tab);
  }

  void _openPlayer(Channel channel) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(state: state, channel: channel),
      ),
    );
  }

  void _openCurrentPlayer() {
    final c = state.current;
    if (c != null) _openPlayer(c);
  }

  @override
  Widget build(BuildContext context) {
    final screens = <Widget>[
      HomeScreen(state: state, onOpen: _openPlayer, onGoTab: _goTab),
      BrowseScreen(
        state: state,
        title: 'تلویزیونونه',
        items: () => state.tv,
        onOpen: _openPlayer,
      ),
      BrowseScreen(
        state: state,
        title: 'راډیوګانې',
        items: () => state.radio,
        onOpen: _openPlayer,
      ),
      TunerScreen(state: state, onOpen: _openPlayer),
      FavoritesScreen(state: state, onOpen: _openPlayer),
      SearchScreen(state: state, onOpen: _openPlayer),
      RecordingsScreen(state: state, onOpenPlayer: _openCurrentPlayer),
      SettingsScreen(state: state),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 900;
        if (wide) {
          return Scaffold(
            body: Row(
              children: [
                _rail(context),
                Expanded(
                  child: Stack(
                    children: [
                      IndexedStack(index: _tab, children: screens),
                      PositionedDirectional(
                        start: 0,
                        end: 0,
                        bottom: 6,
                        child: ListenableBuilder(
                          listenable: state,
                          builder: (context, _) => MiniPlayer(
                            state: state,
                            onOpen: _openCurrentPlayer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }
        return Scaffold(
          body: IndexedStack(index: _tab, children: screens),
          bottomNavigationBar: ListenableBuilder(
            listenable: state,
            builder: (context, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MiniPlayer(state: state, onOpen: _openCurrentPlayer),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                    ),
                    // Phones: search and favourites live on the home screen, so
                    // the bar keeps six items.
                    child: NavigationBar(
                      selectedIndex: !_phoneTabs.contains(_tab)
                          ? 0
                          : _phoneTabs.indexOf(_tab),
                      onDestinationSelected: (i) => _goTab(_phoneTabs[i]),
                      labelBehavior:
                          NavigationDestinationLabelBehavior.alwaysShow,
                      destinations: [
                        for (final i in _phoneTabs)
                          if (_destinations[i] case final d)
                          NavigationDestination(
                            icon: Icon(d.icon),
                            selectedIcon: Icon(d.selectedIcon),
                            label: d.label,
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  /// Slim dark-navy rail with a pastel-pink active pill, per the reference.
  Widget _rail(BuildContext context) {
    return Container(
      width: 86,
      // In RTL the rail sits on the right; margins inset it from both edges.
      margin: const EdgeInsets.fromLTRB(6, 18, 18, 18),
      decoration: BoxDecoration(
        color: AppColors.rail,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Column(
        children: [
          const SizedBox(height: 18),
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.magenta,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.play_arrow_rounded,
              color: Colors.white,
              size: 28,
            ),
          ),
          const SizedBox(height: 22),
          for (var i = 0; i < _destinations.length; i++) _railItem(context, i),
          const Spacer(),
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: CircleAvatar(
              radius: 21,
              backgroundColor: AppColors.pastels[2],
              child: Text(
                'ټ',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: AppColors.pastelInks[2],
                  fontFamily: 'Vazirmatn',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _railItem(BuildContext context, int index) {
    final d = _destinations[index];
    final active = index == _tab;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Tooltip(
        message: d.label,
        child: Material(
          color: active ? AppColors.pastels[0] : Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _goTab(index),
            child: SizedBox(
              width: 54,
              height: 54,
              child: Icon(
                active ? d.selectedIcon : d.icon,
                color: active
                    ? AppColors.pastelInks[0]
                    : Colors.white.withValues(alpha: 0.82),
                size: 25,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pashto ('ps') is not shipped in the Cupertino localizations; fall back
/// to the default strings so the RTL Pashto UI has no missing delegate.
class _PsCupertinoLocalizationsDelegate
    extends LocalizationsDelegate<CupertinoLocalizations> {
  const _PsCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ps';

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      SynchronousFuture<CupertinoLocalizations>(
        const DefaultCupertinoLocalizations(),
      );

  @override
  bool shouldReload(_PsCupertinoLocalizationsDelegate old) => false;
}
