import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import 'channels_page.dart';
import 'listenable.dart';
import 'monitor_page.dart';
import 'settings_page.dart';
import 'theme.dart';

class _Dest {
  const _Dest(this.label, this.icon, this.selected);

  final String label;
  final IconData icon;
  final IconData selected;
}

const _dests = [
  _Dest('چینلونه', Icons.live_tv_outlined, Icons.live_tv_rounded),
  _Dest('ژوندی متن', Icons.subtitles_outlined, Icons.subtitles_rounded),
  _Dest('تنظیمات', Icons.tune_outlined, Icons.tune_rounded),
];

/// Three places: channels (watch and read), live text of several
/// channels, settings. A dark rail on desktop, a bottom bar on phones.
class AppShell extends StatelessWidget {
  const AppShell({super.key});

  static const _pages = [ChannelsPage(), MonitorPage(), SettingsPage()];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<int>(
      valueListenable: app.tab,
      builder: (context, tab, _) {
        final body = _Pages(index: tab, children: _pages);
        final wide = MediaQuery.sizeOf(context).width >= 760;
        if (wide) {
          return Scaffold(
            body: Row(children: [
              _Rail(selected: tab, onSelect: (i) => app.tab.value = i),
              Expanded(child: SafeArea(child: body)),
            ]),
          );
        }
        return Scaffold(
          body: SafeArea(bottom: false, child: body),
          bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => app.tab.value = i,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              for (var i = 0; i < _dests.length; i++)
                NavigationDestination(
                  icon: i == 1 ? _LiveBadge(child: Icon(_dests[i].icon)) : Icon(_dests[i].icon),
                  selectedIcon: i == 1 ? _LiveBadge(child: Icon(_dests[i].selected)) : Icon(_dests[i].selected),
                  label: _dests[i].label,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Keeps every page alive (the player and captions keep running) but
/// paints only the visible one, which fades and rises in when chosen.
class _Pages extends StatelessWidget {
  const _Pages({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Stack(fit: StackFit.expand, children: [
      for (var i = 0; i < children.length; i++) _PageSlot(active: i == index, child: children[i]),
    ]);
  }
}

class _PageSlot extends StatefulWidget {
  const _PageSlot({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_PageSlot> createState() => _PageSlotState();
}

class _PageSlotState extends State<_PageSlot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.medium, value: widget.active ? 1 : 0);
  late final _fade = CurvedAnimation(parent: _c, curve: Motion.enter);
  late final _rise = Tween(begin: const Offset(0, 0.012), end: Offset.zero).animate(_fade);

  @override
  void didUpdateWidget(_PageSlot old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _c.forward(from: 0);
    if (!widget.active) _c.value = 0;
  }

  @override
  void dispose() {
    _c.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: !widget.active,
      child: TickerMode(
        enabled: widget.active,
        child: FadeTransition(
          opacity: _fade,
          child: SlideTransition(position: _rise, child: widget.child),
        ),
      ),
    );
  }
}

/// The desktop rail: the brand, three places with a sliding marker, and
/// a quick light/dark switch.
class _Rail extends StatelessWidget {
  const _Rail({required this.selected, required this.onSelect});

  final int selected;
  final ValueChanged<int> onSelect;

  static const _itemHeight = 72.0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Container(
      width: 92,
      color: AppColors.rail,
      child: SafeArea(
        child: Column(children: [
          const SizedBox(height: 16),
          const _Brand(),
          const SizedBox(height: 22),
          SizedBox(
            width: 92,
            height: _itemHeight * _dests.length,
            child: Stack(children: [
              AnimatedPositioned(
                duration: Motion.medium,
                curve: Motion.enter,
                top: selected * _itemHeight + 6,
                left: 12,
                right: 12,
                height: _itemHeight - 12,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              Column(children: [
                for (var i = 0; i < _dests.length; i++)
                  _RailItem(
                    dest: _dests[i],
                    selected: i == selected,
                    height: _itemHeight,
                    badge: i == 1,
                    onTap: () => onSelect(i),
                  ),
              ]),
            ]),
          ),
          const Spacer(),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: app.settings.themeMode,
            builder: (context, mode, _) {
              final dark = mode == ThemeMode.dark ||
                  (mode == ThemeMode.system && MediaQuery.platformBrightnessOf(context) == Brightness.dark);
              return IconButton(
                tooltip: dark ? 'روښانه بڼه' : 'تیاره بڼه',
                onPressed: () => app.settings.themeMode.value = dark ? ThemeMode.light : ThemeMode.dark,
                icon: AnimatedSwitcher(
                  duration: Motion.medium,
                  transitionBuilder: (c, a) => RotationTransition(turns: Tween(begin: 0.75, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: c)),
                  child: Icon(dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      key: ValueKey(dark), color: AppColors.railInk),
                ),
              );
            },
          ),
          const SizedBox(height: 14),
        ]),
      ),
    );
  }
}

class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'ټي وي سیستم',
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFD6297F), Color(0xFF8A0C58)],
          ),
        ),
        child: const Icon(Icons.closed_caption_rounded, color: Colors.white, size: 26),
      ),
    );
  }
}

class _RailItem extends StatefulWidget {
  const _RailItem({required this.dest, required this.selected, required this.height, required this.onTap, this.badge = false});

  final _Dest dest;
  final bool selected;
  final double height;
  final VoidCallback onTap;
  final bool badge;

  @override
  State<_RailItem> createState() => _RailItemState();
}

class _RailItemState extends State<_RailItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.selected;
    final color = on ? Colors.white : (_hover ? const Color(0xFFE4E6EE) : AppColors.railInk);
    Widget icon = Icon(on ? widget.dest.selected : widget.dest.icon, color: color, size: 24);
    if (widget.badge) icon = _LiveBadge(child: icon);
    return Semantics(
      selected: on,
      button: true,
      label: widget.dest.label,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: SizedBox(
            width: 92,
            height: widget.height,
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              AnimatedScale(scale: on ? 1.08 : 1, duration: Motion.medium, curve: Motion.enter, child: icon),
              const SizedBox(height: 5),
              AnimatedDefaultTextStyle(
                duration: Motion.fast,
                style: TextStyle(
                  fontFamily: 'Vazirmatn',
                  fontSize: 11.5,
                  height: 1.2,
                  fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                  color: color,
                ),
                child: Text(widget.dest.label),
              ),
            ]),
          ),
        ),
      ),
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
        return Badge(
          isLabelVisible: n > 0,
          backgroundColor: AppColors.live,
          label: Text('$n', style: const TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w800)),
          child: child,
        );
      },
    );
  }
}
