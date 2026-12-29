import 'package:material_ui/material_ui.dart';

import '../app/channel.dart';
import '../app/scope.dart';
import 'alerts_page.dart';
import 'brand.dart';
import 'channels_page.dart';
import 'glass.dart';
import 'intro.dart';
import 'listenable.dart';
import 'live_page.dart';
import 'rules_page.dart';
import 'settings_page.dart';
import 'teach/teach_page.dart';
import 'theme.dart';
import 'widgets.dart';

final _items = <BarItem>[
  const BarItem('چینلونه', Icons.podcasts_outlined, Icons.podcasts_rounded),
  BarItem('لایو', Icons.subtitles_outlined, Icons.subtitles_rounded, badge: (i) => _LiveBadge(child: i)),
  BarItem('خبرداري', Icons.notifications_none_rounded, Icons.notifications_rounded, badge: (i) => _AlertBadge(child: i)),
  const BarItem('اصول', Icons.rule_outlined, Icons.rule_rounded),
  BarItem('ښوونه', Icons.school_outlined, Icons.school_rounded, badge: (i) => _TeachBadge(child: i)),
  const BarItem('تنظیمات', Icons.tune_outlined, Icons.tune_rounded),
];

/// Six places: channels, live text of several channels, warnings, rules,
/// teaching our model, settings. A side bar on desktop, a floating glass bar on phones.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late final _tab = AppScope.of(context).tab;

  @override
  void initState() {
    super.initState();
    // A page left behind stops its clock: its open hint would stay.
    _tab.addListener(Tooltip.dismissAllToolTips);
  }

  @override
  void dispose() {
    _tab.removeListener(Tooltip.dismissAllToolTips);
    super.dispose();
  }

  static const _pages = [ChannelsPage(), LivePage(), AlertsPage(), RulesPage(), TeachPage(), SettingsPage()];

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: app.settings.introSeen,
      builder: (context, seen, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 500),
        child: !seen ? const Intro() : _shell(context, app),
      ),
    );
  }

  Widget _shell(BuildContext context, AppServices app) {
    return ValueListenableBuilder<int>(
      valueListenable: app.tab,
      builder: (context, tab, _) {
        final body = _Pages(index: tab, children: _pages);
        void openAlerts() {
          Navigator.of(context).popUntil((r) => r.isFirst);
          app.tab.value = Tabs.alerts;
        }

        final size = MediaQuery.sizeOf(context);
        if (size.width >= 760) {
          return Scaffold(
            body: AlertBanner(
              onOpen: openAlerts,
              child: Row(children: [
                _Side(selected: tab, onSelect: (i) => app.tab.value = i, open: size.width >= 1240),
                Expanded(child: SafeArea(child: body)),
              ]),
            ),
          );
        }
        final media = MediaQuery.of(context);
        final gap = media.padding.bottom > 0 ? media.padding.bottom : 12.0;
        return Scaffold(
          resizeToAvoidBottomInset: false,
          body: AlertBanner(
            onOpen: openAlerts,
            child: ValueListenableBuilder<Channel?>(
              valueListenable: app.player.current,
              builder: (context, playing, _) {
                // The first page shows what is on in its own card.
                final mini = playing != null && tab != Tabs.home;
                final typing = media.viewInsets.bottom > 80;
                final under = gap + GlassBar.height + 10 + (mini ? MiniPlayer.height + 8 : 0);
                return Stack(children: [
                  Positioned.fill(
                    child: MediaQuery(
                      // Pages end above the bar, but scroll under it.
                      data: media.copyWith(
                          padding: media.padding.copyWith(bottom: typing ? media.viewInsets.bottom + 12 : under)),
                      child: SafeArea(bottom: false, child: body),
                    ),
                  ),
                  AnimatedPositioned(
                    duration: Motion.medium,
                    curve: Motion.enter,
                    left: 14,
                    right: 14,
                    bottom: typing ? -160 : gap,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 460),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          if (mini) const MiniPlayer(),
                          GlassBar(items: _items, selected: tab, onSelect: (i) => app.tab.value = i),
                        ]),
                      ),
                    ),
                  ),
                ]);
              },
            ),
          ),
        );
      },
    );
  }
}

/// Keeps every opened page alive (captions keep running) but paints only
/// the visible one, which fades in when chosen. A page is built the first
/// time it is opened, so the app starts with one page's work.
class _Pages extends StatefulWidget {
  const _Pages({required this.index, required this.children});

  final int index;
  final List<Widget> children;

  @override
  State<_Pages> createState() => _PagesState();
}

class _PagesState extends State<_Pages> {
  late final _opened = {widget.index};

  @override
  Widget build(BuildContext context) {
    _opened.add(widget.index);
    return Stack(fit: StackFit.expand, children: [
      for (var i = 0; i < widget.children.length; i++)
        if (_opened.contains(i))
          _PageSlot(key: ValueKey(i), active: i == widget.index, child: widget.children[i])
        else
          SizedBox.shrink(key: ValueKey(i)),
    ]);
  }
}

class _PageSlot extends StatefulWidget {
  const _PageSlot({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_PageSlot> createState() => _PageSlotState();
}

class _PageSlotState extends State<_PageSlot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: Motion.medium, value: 1);
  late final _fade = CurvedAnimation(parent: _c, curve: Motion.enter);
  late final _rise = Tween(begin: const Offset(0, 0.012), end: Offset.zero).animate(_fade);

  @override
  void didUpdateWidget(_PageSlot old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _c.forward(from: 0.2);
  }

  @override
  void dispose() {
    _fade.dispose();
    _c.dispose();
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

/// The desktop side bar: the brand, six places with a sliding marker, and
/// the light or dark look. Icons alone on narrower windows.
class _Side extends StatelessWidget {
  const _Side({required this.selected, required this.onSelect, required this.open});

  final int selected;
  final ValueChanged<int> onSelect;
  final bool open;

  static const _h = 52.0;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: AnimatedContainer(
        duration: Motion.medium,
        curve: Motion.enter,
        width: open ? 216 : 92,
        padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 4, 12),
        child: Panel(
          radius: 32,
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 48,
            child: Row(mainAxisAlignment: open ? MainAxisAlignment.start : MainAxisAlignment.center, children: [
              if (open) const SizedBox(width: 6),
              const AppLogo(size: 44),
              if (open) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: Text(appName, maxLines: 1, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w900, height: 1.2)),
                ),
              ],
            ]),
          ),
          const SizedBox(height: 22),
          DropColumn(selected: selected, children: [
              for (var i = 0; i < _items.length; i++)
                Pressable(
                  scale: 0.96,
                  label: open ? null : _items[i].label,
                  selected: i == selected,
                  onTap: () => onSelect(i),
                  child: SizedBox(
                    height: _h,
                    child: Row(mainAxisAlignment: open ? MainAxisAlignment.start : MainAxisAlignment.center, children: [
                      if (open) const SizedBox(width: 16),
                      () {
                        final icon = Icon(i == selected ? _items[i].selectedIcon : _items[i].icon,
                            size: 23, color: i == selected ? scheme.primary : scheme.onSurface.withValues(alpha: 0.72));
                        return _items[i].badge?.call(icon) ?? icon;
                      }(),
                      if (open) ...[
                        const SizedBox(width: 13),
                        Expanded(
                          child: Text(
                            _items[i].label,
                            maxLines: 1,
                            style: TextStyle(
                                fontSize: 14.5,
                                height: 1.3,
                                fontWeight: i == selected ? FontWeight.w800 : FontWeight.w600,
                                color: i == selected ? scheme.primary : scheme.onSurface),
                          ),
                        ),
                      ],
                    ]),
                  ),
                ),
          ]),
          const Spacer(),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: app.settings.themeMode,
            builder: (context, mode, _) {
              final dark = Theme.of(context).brightness == Brightness.dark;
              return IconButton(
                tooltip: dark ? 'روښانه بڼه' : 'تیاره بڼه',
                onPressed: () => app.settings.themeMode.value = dark ? ThemeMode.light : ThemeMode.dark,
                icon: Icon(dark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
              );
            },
          ),
          ]),
        ),
      ),
    );
  }
}

/// How many channels are being written.
class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.of(context).hub;
    return LiveBuilder(
      listenable: ObservableListenable(hub),
      builder: (context, _) => _count(context, hub.sessions.length, AppColors.turquoise, child),
    );
  }
}

/// How many warnings were not seen yet.
class _AlertBadge extends StatelessWidget {
  const _AlertBadge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final alerts = AppScope.of(context).alerts;
    return LiveBuilder(
      listenable: ObservableListenable(alerts),
      builder: (context, _) => _count(context, alerts.unseen, AppColors.live, child),
    );
  }
}

/// How many clips wait for the owner of the class.
class _TeachBadge extends StatelessWidget {
  const _TeachBadge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final teacher = AppScope.of(context).teacher;
    return ListenableBuilder(
      listenable: teacher,
      builder: (context, _) => _count(context, teacher.me?.toJudge ?? 0, AppColors.saffronInk, child),
    );
  }
}

Widget _count(BuildContext context, int n, Color color, Widget child) => Badge(
      isLabelVisible: n > 0,
      backgroundColor: color,
      textColor: Colors.white,
      label: Text(n > 99 ? '99+' : '$n', style: const TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w800, fontSize: 10.5)),
      child: child,
    );
