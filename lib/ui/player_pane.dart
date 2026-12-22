import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app/channel.dart';
import '../app/player.dart';
import '../app/scope.dart';
import '../app/settings.dart';
import '../captions/hub.dart';
import 'caption_view.dart';
import 'listenable.dart';
import 'theme.dart';
import 'widgets.dart';

/// The channel being watched or heard, with its live text beside it (wide
/// windows) or below it.
class PlayerPane extends StatelessWidget {
  const PlayerPane({super.key, this.compact = false});

  /// The phone page: edge to edge, no theatre switch.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, channel, _) {
        return AnimatedSwitcher(
          duration: Motion.medium,
          switchInCurve: Motion.enter,
          switchOutCurve: Motion.exit,
          child: channel == null
              ? const _Empty(key: ValueKey('empty'))
              : _Stage(channel, compact: compact, key: ValueKey(channel.id)),
        );
      },
    );
  }
}

class _Stage extends StatelessWidget {
  const _Stage(this.channel, {super.key, required this.compact});

  final Channel channel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final media = channel.isRadio ? _RadioStage(channel, compact: compact) : _VideoBox(channel, compact: compact);
    return LayoutBuilder(builder: (context, box) {
      final side = !compact && box.maxWidth >= 1180;
      final controls = _Controls(channel, compact: compact);
      if (side) {
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Column(children: [
              Expanded(child: Center(child: media)),
              const SizedBox(height: 10),
              controls,
            ]),
          ),
          const SizedBox(width: 16),
          SizedBox(width: box.maxWidth >= 1500 ? 500 : 430, child: _CaptionPanel(channel)),
        ]);
      }
      return Column(children: [
        media,
        Padding(padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 0, vertical: 8), child: controls),
        Expanded(
          child: Padding(
            padding: compact ? const EdgeInsets.fromLTRB(8, 0, 8, 8) : EdgeInsets.zero,
            child: _CaptionPanel(channel),
          ),
        ),
      ]);
    });
  }
}

class _Empty extends StatelessWidget {
  const _Empty({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return EmptyState(
      icon: Icons.play_circle_outline_rounded,
      title: 'یو چینل وټاکئ',
      text: 'تلویزیون یا راډیو به دلته چلېږي. د «ژوندی متن» تڼۍ یې خبرې کلمه په کلمه لیکي، '
          'او هره جمله وروسته د قوي موډل له خوا سمېږي.',
      actions: [
        for (final id in const ['radio-rta', 'radio-shariat', 'tv-rta-news'])
          if (app.catalog.byId(id) case final c?)
            ActionChip(
              avatar: Icon(c.isRadio ? Icons.radio_rounded : Icons.live_tv_rounded, size: 18),
              label: Text(c.name),
              onPressed: () => app.player.play(c),
            ),
      ],
    );
  }
}

class _VideoBox extends StatelessWidget {
  const _VideoBox(this.channel, {required this.compact});

  final Channel channel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<StreamQuality>(
      valueListenable: app.settings.quality,
      builder: (context, q, _) {
        if (q == StreamQuality.audio) return _RadioStage(channel, compact: compact, audioOnly: true);
        return LayoutBuilder(builder: (context, box) {
          // At most half the height (beside the text: all of it), so the
          // live text keeps its room.
          final h = MediaQuery.sizeOf(context).height;
          final maxH = box.maxHeight.isFinite ? box.maxHeight : h * (compact ? 0.36 : 0.5);
          var w = box.maxWidth;
          if (w * 9 / 16 > maxH) w = maxH * 16 / 9;
          final r = BorderRadius.circular(compact ? 0 : 20);
          return SizedBox(
            width: w,
            height: w * 9 / 16,
            child: ClipRRect(
              borderRadius: r,
              child: Stack(fit: StackFit.expand, children: [
                RepaintBoundary(
                  child: app.player.enabled
                      ? Video(controller: app.player.video, controls: NoVideoControls, fill: Colors.black)
                      : const ColoredBox(color: Colors.black),
                ),
                const _Overlay(),
              ]),
            ),
          );
        });
      },
    );
  }
}

/// Connecting, buffering (with how full the buffer is) or failed.
class _Overlay extends StatelessWidget {
  const _Overlay();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<PlayerStatus>(
      valueListenable: app.player.status,
      builder: (context, s, _) {
        final show = s == PlayerStatus.loading || s == PlayerStatus.buffering || s == PlayerStatus.error;
        return IgnorePointer(
          ignoring: s != PlayerStatus.error,
          child: AnimatedOpacity(
            opacity: show ? 1 : 0,
            duration: Motion.medium,
            child: ColoredBox(
              color: Colors.black.withValues(alpha: s == PlayerStatus.error ? 0.7 : 0.35),
              child: Center(
                child: s == PlayerStatus.error
                    ? Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 36),
                        const SizedBox(height: 8),
                        ValueListenableBuilder<String?>(
                          valueListenable: app.player.message,
                          builder: (context, m, _) => Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Text(m ?? 'نه چلېږي', textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: app.player.retry,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('بیا هڅه'),
                        ),
                      ])
                    : const _Connecting(light: true),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A spinner with the buffer's fill and what the player is doing.
class _Connecting extends StatelessWidget {
  const _Connecting({this.light = false});

  final bool light;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final color = light ? Colors.white : Theme.of(context).colorScheme.primary;
    return ValueListenableBuilder<double>(
      valueListenable: app.player.buffered,
      builder: (context, p, _) => Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: color,
            value: p > 0 && p < 100 ? p / 100 : null,
          ),
        ),
        const SizedBox(height: 8),
        ValueListenableBuilder<String?>(
          valueListenable: app.player.message,
          builder: (context, m, _) => Text(
            m ?? (p > 0 && p < 100 ? 'ډکېږي ${p.round()}٪' : 'نښلېږي…'),
            style: TextStyle(color: light ? Colors.white : null, fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      ]),
    );
  }
}

class _RadioStage extends StatelessWidget {
  const _RadioStage(this.channel, {required this.compact, this.audioOnly = false});

  final Channel channel;
  final bool compact;
  final bool audioOnly;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 8 : 0, compact ? 8 : 0, compact ? 8 : 0, 0),
      child: Panel(
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          Hero(tag: 'avatar-${channel.id}', child: ChannelAvatar(channel, size: compact ? 64 : 84)),
          const SizedBox(width: 18),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(channel.name, style: t.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (channel.fm != null) Tag(channel.fm!, icon: Icons.sensors_rounded, latin: true),
                if (channel.langLabel.isNotEmpty) Tag(channel.langLabel, icon: Icons.translate_rounded),
                if (audioOnly) const Tag('یوازې غږ', icon: Icons.headphones_rounded),
              ]),
              const SizedBox(height: 10),
              ValueListenableBuilder<PlayerStatus>(
                valueListenable: app.player.status,
                builder: (context, s, _) => AnimatedSwitcher(
                  duration: Motion.medium,
                  child: switch (s) {
                    PlayerStatus.loading || PlayerStatus.buffering => const Align(
                        alignment: AlignmentDirectional.centerStart, child: _ConnectingInline()),
                    PlayerStatus.error => Row(key: const ValueKey('e'), children: [
                        Icon(Icons.wifi_off_rounded, size: 18, color: scheme.error),
                        const SizedBox(width: 6),
                        Flexible(
                          child: ValueListenableBuilder<String?>(
                            valueListenable: app.player.message,
                            builder: (context, m, _) =>
                                Text(m ?? 'نه چلېږي', style: t.bodySmall?.copyWith(color: scheme.error)),
                          ),
                        ),
                        TextButton(onPressed: app.player.retry, child: const Text('بیا هڅه')),
                      ]),
                    PlayerStatus.playing => _OnAir(channel.id, key: const ValueKey('on')),
                    _ => const SizedBox(height: 20),
                  },
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _ConnectingInline extends StatelessWidget {
  const _ConnectingInline();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<double>(
      valueListenable: app.player.buffered,
      builder: (context, p, _) => Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(strokeWidth: 2, value: p > 0 && p < 100 ? p / 100 : null),
        ),
        const SizedBox(width: 8),
        Text(p > 0 && p < 100 ? 'ډکېږي ${p.round()}٪' : 'نښلېږي…', style: Theme.of(context).textTheme.labelMedium),
      ]),
    );
  }
}

/// "On air", with the level of the channel's caption session if it runs.
class _OnAir extends StatelessWidget {
  const _OnAir(this.id, {super.key});

  final String id;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.of(context).hub;
    return ListenableBuilder(
      listenable: ObservableListenable(hub),
      builder: (context, _) {
        final s = hub.sessionOf(id);
        return Row(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: AppColors.live, borderRadius: BorderRadius.circular(6)),
            child: const Text('ژوندی',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5, height: 1.4)),
          ),
          if (s != null) ...[const SizedBox(width: 10), LevelMeter(s, height: 16)],
        ]);
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls(this.channel, {required this.compact});

  final Channel channel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final wide = MediaQuery.sizeOf(context).width >= 940;
    return Row(children: [
      ValueListenableBuilder<PlayerStatus>(
        valueListenable: app.player.status,
        builder: (context, s, _) => IconButton.filled(
          tooltip: s == PlayerStatus.playing ? 'ودرول' : 'چلول',
          iconSize: 26,
          style: IconButton.styleFrom(shape: const CircleBorder(), padding: const EdgeInsets.all(12)),
          onPressed: app.player.toggle,
          icon: AnimatedSwitcher(
            duration: Motion.fast,
            child: switch (s) {
              PlayerStatus.loading || PlayerStatus.buffering => const SizedBox(
                  key: ValueKey('l'),
                  width: 26,
                  height: 26,
                  child: Padding(
                      padding: EdgeInsets.all(3), child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))),
              PlayerStatus.playing => const Icon(Icons.pause_rounded, key: ValueKey('p')),
              PlayerStatus.error => const Icon(Icons.refresh_rounded, key: ValueKey('e')),
              _ => const Icon(Icons.play_arrow_rounded, key: ValueKey('s')),
            },
          ),
        ),
      ),
      const SizedBox(width: 4),
      ValueListenableBuilder<bool>(
        valueListenable: app.player.muted,
        builder: (context, m, _) => IconButton(
          tooltip: m ? 'غږ پرانیزئ' : 'غږ بند کړئ',
          onPressed: app.player.toggleMute,
          icon: Icon(m ? Icons.volume_off_rounded : Icons.volume_up_rounded),
        ),
      ),
      if (wide)
        SizedBox(
          width: 110,
          child: ValueListenableBuilder<double>(
            valueListenable: app.settings.volume,
            builder: (context, v, _) => Slider(
              value: v,
              max: 100,
              onChanged: (x) {
                app.settings.volume.value = x;
                app.player.setVolume(x);
              },
            ),
          ),
        ),
      const SizedBox(width: 6),
      Expanded(
        child: compact || channel.isRadio
            ? const SizedBox.shrink()
            : Row(children: [
                Flexible(
                  child: Text(channel.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium),
                ),
              ]),
      ),
      const _QualityMenu(),
      if (wide && !compact)
        ValueListenableBuilder<bool>(
          valueListenable: app.theatre,
          builder: (context, on, _) => IconButton(
            tooltip: on ? 'لېست ښکاره کړئ' : 'لوی ننداره (لېست پټ)',
            onPressed: () => app.theatre.value = !on,
            icon: Icon(on ? Icons.view_sidebar_rounded : Icons.fit_screen_rounded),
          ),
        ),
      const SizedBox(width: 4),
      _CcButton(channel),
    ]);
  }
}

/// Video quality: picks what slow internet can carry.
class _QualityMenu extends StatelessWidget {
  const _QualityMenu();

  static const labels = {
    StreamQuality.auto: ('اتومات', 'د انټرنېټ سره سم؛ په سستۍ کې ټیټېږي', Icons.auto_mode_rounded),
    StreamQuality.low: ('ټیټ', 'لږ ډېټا، سست انټرنېټ', Icons.signal_cellular_alt_1_bar_rounded),
    StreamQuality.high: ('لوړ', 'تر ټولو ښه انځور، چټک انټرنېټ', Icons.hd_rounded),
    StreamQuality.audio: ('یوازې غږ', 'ویډیو نه ښکاري، تر ټولو کمه ډېټا', Icons.headphones_rounded),
  };

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<StreamQuality>(
      valueListenable: app.settings.quality,
      builder: (context, q, _) => PopupMenuButton<StreamQuality>(
        tooltip: 'کیفیت: ${labels[q]!.$1}',
        initialValue: q,
        onSelected: (v) {
          app.settings.quality.value = v;
          app.player.applyQuality();
        },
        itemBuilder: (_) => [
          for (final e in labels.entries)
            PopupMenuItem(
              value: e.key,
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(e.value.$3),
                title: Text(e.value.$1),
                subtitle: Text(e.value.$2),
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(labels[q]!.$3, size: 20),
            // Phones: the icon alone.
            if (MediaQuery.sizeOf(context).width >= 560) ...[
              const SizedBox(width: 4),
              Text(labels[q]!.$1, style: Theme.of(context).textTheme.labelLarge),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Live text on or off for this channel.
class _CcButton extends StatelessWidget {
  const _CcButton(this.channel);

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: ObservableListenable(app.hub),
      builder: (context, _) {
        final on = app.hub.isOn(channel.id);
        final scheme = Theme.of(context).colorScheme;
        return AnimatedContainer(
          duration: Motion.medium,
          curve: Motion.enter,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: on ? scheme.primary : Palette.of(context).accentSoft,
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: const Key('cc-button'),
              borderRadius: BorderRadius.circular(14),
              onTap: () {
                final err = app.toggleCaptions(channel);
                if (err != null) {
                  toast(context, err);
                  if (!app.settings.hasKey) app.tab.value = 2;
                }
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(on ? Icons.closed_caption_rounded : Icons.closed_caption_off_rounded,
                      size: 20, color: on ? scheme.onPrimary : scheme.onPrimaryContainer),
                  const SizedBox(width: 8),
                  Text(
                    on ? 'متن روان دی' : 'ژوندی متن',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: on ? scheme.onPrimary : scheme.onPrimaryContainer,
                    ),
                  ),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CaptionPanel extends StatelessWidget {
  const _CaptionPanel(this.channel);

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final hub = app.hub;
    return Panel(
      clip: true,
      child: ListenableBuilder(
        listenable: ObservableListenable(hub),
        builder: (context, _) {
          final s = hub.sessionOf(channel.id);
          return AnimatedSwitcher(
            duration: Motion.medium,
            child: s == null
                ? _CaptionHint(hasKey: app.settings.hasKey, channel: channel)
                : Column(key: ValueKey(s), children: [
                    CaptionHeader(s, showName: false),
                    Divider(height: 1, color: Palette.of(context).border),
                    Expanded(child: CaptionView(s)),
                  ]),
          );
        },
      ),
    );
  }
}

class _CaptionHint extends StatelessWidget {
  const _CaptionHint({required this.hasKey, required this.channel});

  final bool hasKey;
  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return EmptyState(
      icon: Icons.subtitles_rounded,
      title: hasKey ? 'ژوندی متن' : 'د ژوندي متن لپاره کیلي',
      text: hasKey
          ? 'خبرې به دلته کلمه په کلمه ولیکل شي؛ هره جمله بیا د قوي موډل له خوا له غږ سره پرتله او سمېږي. '
              'تر ${CaptionHub.maxSessions} چینلونو په یو وخت.'
          : 'په تنظیماتو کې د Google Gemini وړیا API کیلي ورکړئ.',
      actions: [
        if (hasKey)
          FilledButton.icon(
            onPressed: () {
              final err = app.toggleCaptions(channel);
              if (err != null) toast(context, err);
            },
            icon: const Icon(Icons.closed_caption_rounded),
            label: const Text('پیل یې کړئ'),
          )
        else
          FilledButton.icon(
            onPressed: () => app.tab.value = 2,
            icon: const Icon(Icons.key_rounded),
            label: const Text('تنظیمات'),
          ),
      ],
    );
  }
}
