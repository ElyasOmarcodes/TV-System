import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import 'channels_page.dart';
import 'listenable.dart';
import 'monitor_page.dart';
import 'settings_page.dart';

/// Three places only: channels, live text, settings.
class AppShell extends StatelessWidget {
  const AppShell({super.key});

  static const _pages = [ChannelsPage(), MonitorPage(), SettingsPage()];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: app.tab,
      builder: (context, tab, _) {
        // Pages stay alive (the player and captions keep running), but
        // only the visible one is painted.
        final body = IndexedStack(index: tab, children: _pages);
        final wide = MediaQuery.sizeOf(context).width >= 700;
        if (wide) {
          return Scaffold(
            body: Row(children: [
              NavigationRail(
                selectedIndex: tab,
                onDestinationSelected: (i) => app.tab.value = i,
                labelType: NavigationRailLabelType.all,
                leading: const Padding(
                  padding: EdgeInsets.only(top: 8, bottom: 12),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: Color(0xFFA70D67),
                    child: Icon(Icons.closed_caption_rounded, color: Colors.white),
                  ),
                ),
                destinations: [
                  const NavigationRailDestination(
                      icon: Icon(Icons.live_tv_outlined), selectedIcon: Icon(Icons.live_tv_rounded), label: Text('چینلونه')),
                  NavigationRailDestination(
                      icon: _LiveBadge(child: const Icon(Icons.subtitles_outlined)),
                      selectedIcon: _LiveBadge(child: const Icon(Icons.subtitles_rounded)),
                      label: const Text('ژوندی متن')),
                  const NavigationRailDestination(
                      icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: Text('تنظیمات')),
                ],
              ),
              Expanded(child: SafeArea(child: body)),
            ]),
          );
        }
        return Scaffold(
          body: SafeArea(bottom: false, child: body),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => app.tab.value = i,
            destinations: [
              const NavigationDestination(
                  icon: Icon(Icons.live_tv_outlined), selectedIcon: Icon(Icons.live_tv_rounded), label: 'چینلونه'),
              NavigationDestination(
                  icon: _LiveBadge(child: const Icon(Icons.subtitles_outlined)),
                  selectedIcon: _LiveBadge(child: const Icon(Icons.subtitles_rounded)),
                  label: 'ژوندی متن'),
              const NavigationDestination(
                  icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'تنظیمات'),
            ],
          ),
        );
      },
    );
  }
}

/// How many channels are being captioned.
class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.of(context).hub;
    return ListenableBuilder(
      listenable: ObservableListenable(hub),
      builder: (context, _) {
        final n = hub.sessions.length;
        return Badge(isLabelVisible: n > 0, label: Text('$n'), child: child);
      },
    );
  }
}

