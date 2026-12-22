import 'package:material_ui/material_ui.dart';

import '../app_state.dart';
import '../models.dart';
import '../theme.dart';
import '../widgets/ui.dart';

typedef OpenChannel = void Function(Channel channel);

/// Dashboard modelled on the reference: a left stack of counters and a
/// ring, a centre activity chart with highlight cards, and pastel
/// summary cards on the far side.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.state,
    required this.onOpen,
    required this.onGoTab,
  });

  final AppState state;
  final OpenChannel onOpen;
  final ValueChanged<int> onGoTab;

  static const _featuredIds = [
    'tv-tolonews',
    'tv-afintl',
    'radio-bbc-pashto',
    'radio-azadi-pashto',
  ];

  static const _heroIds = [
    'tv-afintl',
    'tv-rta',
    'tv-tolonews',
    'tv-shamshad',
    'tv-amu',
    'tv-ariana-news',
    'tv-1tv',
    'tv-lemar',
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          final live = _livePanel(context);
          final ring = _ringPanel(context);
          final activity = _activityPanel(context);
          final featured = _featuredPanel(context, w);
          final groups = _groupsPanel(context);
          const gap = SizedBox(height: 16, width: 16);
          Widget body;
          if (w >= 1180) {
            body = Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 300, child: Column(children: [live, gap, ring])),
                gap,
                Expanded(child: Column(children: [activity, gap, featured])),
                gap,
                SizedBox(width: 260, child: groups),
              ],
            );
          } else if (w >= 760) {
            body = Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 300, child: Column(children: [live, gap, ring])),
                    gap,
                    Expanded(child: Column(children: [activity, gap, groups])),
                  ],
                ),
                gap,
                featured,
              ],
            );
          } else {
            body = Column(
              children: [live, gap, featured, gap, ring, gap, activity, gap, groups],
            );
          }
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(w < 600 ? 14 : 24, 20, w < 600 ? 14 : 24, 110),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _header(context),
                const SizedBox(height: 18),
                _hero(context, w),
                const SizedBox(height: 18),
                body,
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ټي وي سیستم', style: t.headlineSmall),
              Text(
                'افغاني تلویزیونونه او راډیوګانې — ژوندۍ',
                style: t.bodySmall,
              ),
            ],
          ),
        ),
        FilledButton.tonalIcon(
          onPressed: () => onGoTab(5),
          icon: const Icon(Icons.search_rounded),
          label: const Text('لټون'),
        ),
      ],
    );
  }

  /// Big horizontally scrolling banner of headline channels.
  Widget _hero(BuildContext context, double width) {
    final items = [for (final id in _heroIds) ?state.byId(id)];
    final cardW = width < 600 ? width * 0.78 : 300.0;
    return SizedBox(
      height: 168,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 14),
        itemBuilder: (context, i) => _HeroCard(
          state: state,
          channel: items[i],
          width: cardW,
          index: i,
          onOpen: () => onOpen(items[i]),
        ),
      ),
    );
  }

  /// "Intake counters" equivalent: quick live picks.
  Widget _livePanel(BuildContext context) {
    final picks = [
      for (final id in ['tv-rta', 'radio-bbc-pashto', 'radio-azadi-pashto'])
        ?state.byId(id),
    ];
    final t = Theme.of(context).textTheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('اوس ژوندي', subtitle: 'چټک انتخاب'),
          const SizedBox(height: 12),
          for (final c in picks)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(18),
              ),
              child: InkWell(
                onTap: () => onOpen(c),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.name, style: t.titleMedium),
                          Text(c.latinName, style: t.bodySmall),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          c.isTv ? 'تلویزیون' : 'راډیو',
                          style: t.bodySmall,
                        ),
                        Text(
                          c.category.label,
                          style: t.labelSmall?.copyWith(
                            color: AppColors.pastelInks[2],
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 10),
                    PlayButton(state: state, channel: c, size: 36),
                  ],
                ),
              ),
            ),
          Center(
            child: IconButton.filled(
              style: IconButton.styleFrom(backgroundColor: AppColors.rail),
              tooltip: 'ټول چینلونه',
              onPressed: () => onGoTab(1),
              icon: const Icon(Icons.add_rounded, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  /// Ring with today's watched/listened minutes and a 5-day strip.
  Widget _ringPanel(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    final (tv, radio) = state.usageOn(now);
    return Panel(
      child: Column(
        children: [
          UsageRing(
            tv: tv.toDouble(),
            radio: radio.toDouble(),
            goal: 3600,
            center: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  formatMinutes(tv + radio),
                  style: numeralStyle(size: 26),
                ),
                Text('دقیقې نن', style: t.bodySmall),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(child: _stat(context, 'کتل شوي', tv, 0)),
              const SizedBox(width: 10),
              Expanded(child: _stat(context, 'اورېدل شوي', radio, 2)),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 4; i >= 0; i--)
                _dayDot(context, now.subtract(Duration(days: i)), i == 0),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String label, int seconds, int color) {
    final dark = isDark(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.pastel(color, dark),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: AppColors.pastelInk(color, dark),
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            '${formatMinutes(seconds)} دقیقې',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
      ),
    );
  }

  Widget _dayDot(BuildContext context, DateTime d, bool today) {
    final (tv, radio) = state.usageOn(d);
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        Text(
          '${d.day}',
          style: numeralStyle(
            size: 14,
            weight: today ? FontWeight.w800 : FontWeight.w500,
            color: today ? accent : null,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: tv + radio > 0
                ? accent
                : Theme.of(context).colorScheme.outline,
          ),
        ),
      ],
    );
  }

  /// "Activity tracking" equivalent: minutes per day this week.
  Widget _activityPanel(BuildContext context) {
    final now = DateTime.now();
    final days = [for (var i = 6; i >= 0; i--) now.subtract(Duration(days: i))];
    final tv = <double>[], radio = <double>[];
    for (final d in days) {
      final (a, b) = state.usageOn(d);
      tv.add(a / 60);
      radio.add(b / 60);
    }
    final empty = tv.every((v) => v == 0) && radio.every((v) => v == 0);
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PanelTitle(
            'ستاسو کتنه او اورېدنه',
            subtitle: 'تېرې اوه ورځې، په دقیقو',
            trailing: Wrap(
              spacing: 12,
              children: [
                LegendDot(color: scheme.primary, label: 'تلویزیون'),
                LegendDot(color: AppColors.pastelInks[2], label: 'راډیو'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 190,
            child: Stack(
              children: [
                WeekChart(
                  labels: [for (final d in days) '${d.day}/${d.month}'],
                  tv: tv,
                  radio: radio,
                ),
                if (empty)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: scheme.outline),
                      ),
                      child: Text(
                        'یو چینل پیل کړئ؛ ستاسو وخت دلته ښکاري',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _circle(context, Icons.newspaper_rounded, 'خبرونه', 1),
              _circle(context, Icons.music_note_rounded, 'موسیقي', 2),
              _circle(context, Icons.mosque_rounded, 'دیني', 2),
              _circle(context, Icons.school_rounded, 'ښوونه', 1),
              _circle(context, Icons.movie_rounded, 'فلمونه', 1),
              _circle(context, Icons.favorite_rounded, 'خوښې', 4),
              _circle(context, Icons.sensors_rounded, 'څپې', 3),
            ],
          ),
        ],
      ),
    );
  }

  Widget _circle(BuildContext context, IconData icon, String label, int tab) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => onGoTab(tab),
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: scheme.outline),
          ),
          child: Icon(icon, size: 21, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }

  /// "Today's achievement" equivalent: highlight cards with a button.
  Widget _featuredPanel(BuildContext context, double width) {
    final t = Theme.of(context).textTheme;
    final items = [for (final id in _featuredIds) ?state.byId(id)];
    final cols = width >= 1180 ? 4 : (width >= 560 ? 4 : 2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const PanelTitle('ځانګړي چینلونه', subtitle: 'خبرونه په پښتو او دري'),
        const SizedBox(height: 12),
        GridView(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: cols,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent: 196,
          ),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final c in items)
              Panel(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: AppColors.rail,
                          child: Icon(
                            c.isTv ? Icons.live_tv_rounded : Icons.radio_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            c.isTv ? 'تلویزیون' : 'راډیو',
                            style: t.bodySmall,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      c.name,
                      style: t.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(c.region.label, style: t.bodySmall),
                    const Spacer(),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton(
                        onPressed: () => onOpen(c),
                        child: Text(c.isTv ? 'وګورئ' : 'واورئ'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// "Workouts" equivalent: pastel summary cards.
  Widget _groupsPanel(BuildContext context) {
    final tvChannels = state.tv, radioStations = state.radio;
    final tvIn = tvChannels.where((c) => c.region == Region.inside).length;
    final rIn = radioStations.where((c) => c.region == Region.inside).length;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const PanelTitle('ټولګې', subtitle: 'د ټولو سرچینو لنډیز'),
          const SizedBox(height: 12),
          _group(context, 0, 'تلویزیونونه', '${tvChannels.length}',
              'دننه $tvIn · بهر ${tvChannels.length - tvIn}', 1),
          const SizedBox(height: 10),
          _group(context, 1, 'راډیوګانې', '${radioStations.length}',
              'دننه $rIn · بهر ${radioStations.length - rIn}', 2),
          const SizedBox(height: 10),
          _group(context, 2, 'خوښې', '${state.favorites.length}',
              'هغه چې تاسو زړه پرې ولګاوه', 4),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, int color, String title, String count,
      String detail, int tab) {
    final dark = isDark(context);
    final ink = AppColors.pastelInk(color, dark);
    return Material(
      color: AppColors.pastel(color, dark),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => onGoTab(tab),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(detail, style: TextStyle(fontSize: 12, color: ink)),
                  ],
                ),
              ),
              Text(count, style: numeralStyle(size: 28, color: ink)),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.state,
    required this.channel,
    required this.width,
    required this.index,
    required this.onOpen,
  });

  final AppState state;
  final Channel channel;
  final double width;
  final int index;
  final VoidCallback onOpen;

  static const _grads = [
    [Color(0xFFA70D67), Color(0xFF5B0A3C)],
    [Color(0xFF1D1F30), Color(0xFF3A3F66)],
    [Color(0xFF0B6E63), Color(0xFF0A3F3A)],
    [Color(0xFF2C4A8A), Color(0xFF172848)],
  ];

  @override
  Widget build(BuildContext context) {
    final g = _grads[index % _grads.length];
    final playing = state.isCurrent(channel);
    return SizedBox(
      width: width,
      child: Material(
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Ink(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: g,
              ),
            ),
            child: Stack(
              children: [
                PositionedDirectional(
                  end: -30,
                  bottom: -40,
                  child: Container(
                    width: 150,
                    height: 150,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.07),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          ChannelLogo(channel, size: 46),
                          const Spacer(),
                          SourceBadge(channel: channel),
                          const SizedBox(width: 6),
                          const LiveBadge(small: true),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        channel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${channel.category.label} · ${channel.region.label}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.75),
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                          Container(
                            width: 40,
                            height: 40,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              playing && state.isPlaying
                                  ? Icons.graphic_eq_rounded
                                  : Icons.play_arrow_rounded,
                              color: g[0],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
