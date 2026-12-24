import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app/channel.dart';
import '../app/player.dart';
import '../app/scope.dart';
import '../app/settings.dart';
import '../captions/hub.dart';
import '../captions/policy.dart';
import 'add_station.dart';
import 'channel_info.dart';
import 'glass.dart';
import 'listenable.dart';
import 'live_text.dart';
import 'theme.dart';
import 'widgets.dart';

/// The channel being watched or heard, with its live text beside it (wide
/// windows) or below it (phones, under a floating bar of controls).
class PlayerPane extends StatelessWidget {
  const PlayerPane({super.key, this.compact = false});

  /// The phone page: edge to edge.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, channel, _) => channel == null
          ? const _Empty()
          : compact
              ? _PhoneStage(channel, key: ValueKey(channel.id))
              : _WideStage(channel, key: ValueKey(channel.id)),
    );
  }
}

class _WideStage extends StatelessWidget {
  const _WideStage(this.channel, {super.key});
  final Channel channel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final side = box.maxWidth >= 1040;
      final stage = Column(children: [
        Expanded(child: channel.isRadio ? _RadioStage(channel) : Center(child: _VideoBox(channel))),
        const SizedBox(height: 12),
        PlayerControls(channel),
      ]);
      if (side) {
        return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: stage),
          const SizedBox(width: 14),
          SizedBox(width: (box.maxWidth * 0.4).clamp(400, 560), child: _TextPanel(channel)),
        ]);
      }
      return Column(children: [
        SizedBox(height: channel.isRadio ? 250 : box.maxHeight * 0.56, child: stage),
        const SizedBox(height: 12),
        Expanded(child: _TextPanel(channel)),
      ]);
    });
  }
}

class _PhoneStage extends StatelessWidget {
  const _PhoneStage(this.channel, {super.key});
  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    const bar = 78.0;
    return Stack(children: [
      Column(children: [
        channel.isRadio ? _RadioStrip(channel) : _VideoBox(channel, compact: true),
        Expanded(child: _TextPanel(channel, plain: true, bottom: bar + inset + 12)),
      ]),
      Positioned(
        left: 14,
        right: 14,
        bottom: inset + 10,
        child: Glass(
          radius: bar / 2,
          child: SizedBox(height: bar, child: PlayerControls(channel, compact: true)),
        ),
      ),
    ]);
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return EmptyState(
      icon: Icons.play_circle_outline_rounded,
      title: 'یو چینل وټاکئ',
      text: 'تلویزیون یا راډیو به دلته چلېږي او خبرې یې ورسره سم لیکل کېږي.',
      actions: [
        for (final id in const ['radio-rta', 'radio-shariat', 'tv-rta-news'])
          if (app.catalog.byId(id) case final c?)
            ActionChip(
              avatar: Icon(c.isRadio ? Icons.radio_rounded : Icons.live_tv_rounded, size: 18),
              label: Text(c.name),
              onPressed: () => app.open(c),
            ),
      ],
    );
  }
}

class _VideoBox extends StatelessWidget {
  const _VideoBox(this.channel, {this.compact = false});

  final Channel channel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<StreamQuality>(
      valueListenable: app.settings.quality,
      builder: (context, q, _) {
        if (q == StreamQuality.audio) return compact ? _RadioStrip(channel) : _RadioStage(channel);
        return LayoutBuilder(builder: (context, box) {
          // On a phone at most two fifths of the height: the text needs room.
          final maxH = box.maxHeight.isFinite ? box.maxHeight : MediaQuery.sizeOf(context).height * 0.4;
          var w = box.maxWidth;
          if (w * 9 / 16 > maxH) w = maxH * 16 / 9;
          return SizedBox(
            width: w,
            height: w * 9 / 16,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(compact ? 0 : 28),
              child: Stack(fit: StackFit.expand, children: [
                RepaintBoundary(
                  child: app.player.enabled
                      ? Video(controller: app.player.video, controls: NoVideoControls, fill: AppColors.stage)
                      : const ColoredBox(color: AppColors.stage),
                ),
                _Overlay(channel),
              ]),
            ),
          );
        });
      },
    );
  }
}

/// Over the picture: connecting, buffering or failed.
class _Overlay extends StatelessWidget {
  const _Overlay(this.channel);
  final Channel channel;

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
            // While connecting the logo stands in for the old picture.
            child: ColoredBox(
              color: s == PlayerStatus.buffering ? AppColors.stage.withValues(alpha: 0.35) : AppColors.stage,
              child: !show
                  ? null
                  : Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (s != PlayerStatus.buffering) ...[
                          ChannelAvatar(channel, size: 64),
                          const SizedBox(height: 14),
                        ],
                        if (s == PlayerStatus.error) const _Failed(light: true) else const _Connecting(light: true),
                      ]),
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({this.light = false});
  final bool light;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      ValueListenableBuilder<String?>(
        valueListenable: app.player.message,
        builder: (context, m, _) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(m ?? 'نه چلېږي',
              textAlign: TextAlign.center,
              style: TextStyle(color: light ? Colors.white : null, fontWeight: FontWeight.w600)),
        ),
      ),
      const SizedBox(height: 10),
      Row(mainAxisSize: MainAxisSize.min, children: [
        FilledButton.icon(
          onPressed: app.player.retry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('بیا هڅه'),
        ),
        if (app.player.current.value case final c? when c.waveOnly) ...[
          const SizedBox(width: 8),
          FilledButton.icon(
            onPressed: () => showAddStation(context, station: c),
            icon: const Icon(Icons.travel_explore_rounded),
            label: const Text('جریان ولټوئ'),
          ),
        ],
      ]),
    ]);
  }
}

/// A thin line that fills with the buffer, and what the player is doing.
class _Connecting extends StatelessWidget {
  const _Connecting({this.light = false});

  final bool light;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([app.player.buffered, app.player.message]),
      builder: (context, _) {
        final p = app.player.buffered.value;
        final known = p > 0 && p < 100;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            width: 120,
            child: LinearProgressIndicator(
              minHeight: 4,
              borderRadius: BorderRadius.circular(4),
              color: light ? Colors.white : null,
              backgroundColor: light ? Colors.white24 : null,
              value: known ? p / 100 : null,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            app.player.message.value ?? (known ? 'ډکېږي ${p.round()}٪' : 'نښلېږي…'),
            style: TextStyle(color: light ? Colors.white : null, fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ]);
      },
    );
  }
}

/// A radio on a wide window: its picture on a colour field with the voice
/// around it.
class _RadioStage extends StatelessWidget {
  const _RadioStage(this.channel);
  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Container(
      width: double.infinity,
      decoration: const ColorField([Color(0xFF2F4FDD), AppColors.lapisDeep, AppColors.stage], stops: [0, 0.55, 1], radius: 28),
      foregroundDecoration: const ShapeDecoration(shape: GlassBorder(radius: 28, dark: true, strength: 1.6)),
      child: LayoutBuilder(builder: (context, box) {
        final small = box.maxHeight < 260;
        return Stack(alignment: Alignment.center, children: [
          // (The widest rings are wider than the card.)
          Positioned.fill(child: ClipRRect(borderRadius: BorderRadius.circular(28), child: VoiceField(channel.id))),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
            ChannelAvatar(channel, size: small ? 60 : 116),
            SizedBox(height: small ? 6 : 18),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth - 32),
              child: Text(channel.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white, fontSize: small ? 17 : 24, fontWeight: FontWeight.w800)),
            ),
            if (channel.fm != null)
              Text(channel.fm!,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white70, fontFamily: 'Manrope', fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            SizedBox(
              height: small ? 34 : 74,
              child: ValueListenableBuilder<PlayerStatus>(
                valueListenable: app.player.status,
                builder: (context, s, _) => switch (s) {
                  PlayerStatus.loading || PlayerStatus.buffering => const _Connecting(light: true),
                  PlayerStatus.error => const SingleChildScrollView(child: _Failed(light: true)),
                  _ => const SizedBox.shrink(),
                },
              ),
            ),
            ]),
          ),
        ]);
      }),
    );
  }
}

/// Rings that follow the loudness of the channel's voice. Repaints five
/// times a second, only while there is a session.
class VoiceField extends StatelessWidget {
  const VoiceField(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) {
    final hub = AppScope.of(context).hub;
    return RepaintBoundary(
      child: LiveBuilder(
        listenable: ObservableListenable(hub),
        builder: (context, _) {
          final s = hub.sessionOf(id);
          if (s == null) return const CustomPaint(painter: _Rings(0.35));
          return LiveBuilder(
            listenable: ObservableListenable(s.meter),
            // (No tween: it would draw sixty frames a second for as long as
            // a radio plays.)
            builder: (context, _) => CustomPaint(painter: _Rings(((s.level + 55) / 45).clamp(0.0, 1.0))),
          );
        },
      ),
    );
  }
}

class _Rings extends CustomPainter {
  const _Rings(this.v);
  final double v;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.4);
    final p = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < 5; i++) {
      final r = size.shortestSide * (0.24 + i * 0.13) * (1 + 0.10 * v * (1 - i * 0.12));
      p
        ..strokeWidth = 1.5 + 3.5 * v * (1 - i / 5)
        ..color = Colors.white.withValues(alpha: (0.20 - i * 0.035) * (0.5 + v));
      canvas.drawCircle(c, r, p);
    }
  }

  @override
  bool shouldRepaint(_Rings old) => old.v != v;
}

/// The same on a phone: low, so the text has the page.
class _RadioStrip extends StatelessWidget {
  const _RadioStrip(this.channel);
  final Channel channel;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: SizedBox(height: 190, child: _RadioStage(channel)),
      );
}

/// Play or stop, live text, quality, sound: the same everywhere.
class PlayerControls extends StatelessWidget {
  const PlayerControls(this.channel, {super.key, this.compact = false});

  final Channel channel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const _MuteButton(),
          const _QualityMenu(iconOnly: true),
          const PlayButton(size: 58),
          const _LiveNowButton(),
          CcButton(channel, iconOnly: true),
        ]),
      );
    }
    final t = Theme.of(context).textTheme;
    return Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: LayoutBuilder(builder: (context, box) {
        final roomy = box.maxWidth >= 620;
        return Row(children: [
          const PlayButton(size: 50),
          const SizedBox(width: 8),
          const _LiveNowButton(),
          const _MuteButton(),
          if (box.maxWidth >= 520)
            SizedBox(
              width: 104,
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
            child: roomy
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(channel.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                    ValueListenableBuilder<PlayerStatus>(
                      valueListenable: app.player.status,
                      builder: (context, s, _) => Text(statusText(s), style: t.labelSmall),
                    ),
                  ])
                : const SizedBox.shrink(),
          ),
          IconButton(
            tooltip: 'د سټېشن معلومات',
            onPressed: () => showChannelInfo(context, channel),
            icon: const Icon(Icons.info_outline_rounded),
          ),
          const _QualityMenu(iconOnly: true),
          ValueListenableBuilder<bool>(
            valueListenable: app.theatre,
            builder: (context, on, _) => IconButton(
              tooltip: on ? 'لېست ښکاره کړئ' : 'لویه ننداره (لېست پټ)',
              onPressed: () => app.theatre.value = !on,
              icon: Icon(on ? Icons.view_sidebar_rounded : Icons.fit_screen_rounded),
            ),
          ),
          const SizedBox(width: 6),
          CcButton(channel, iconOnly: !roomy),
        ]);
      }),
    );
  }
}

String statusText(PlayerStatus s) => switch (s) {
      PlayerStatus.loading => 'نښلېږي…',
      PlayerStatus.buffering => 'ډکېږي…',
      PlayerStatus.playing => 'ژوندی روان',
      PlayerStatus.paused => 'درول شوی',
      PlayerStatus.error => 'نه چلېږي',
      PlayerStatus.idle => '',
    };

/// Play and pause. The icon answers to the finger, not to the network:
/// the state changes in the same frame as the tap.
class PlayButton extends StatelessWidget {
  const PlayButton({super.key, this.size = 52, this.flat = false});

  final double size;

  /// Without the coloured disc (on a coloured card).
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<PlayerStatus>(
      valueListenable: app.player.status,
      builder: (context, s, _) {
        final busy = s == PlayerStatus.loading || s == PlayerStatus.buffering;
        final on = busy || s == PlayerStatus.playing;
        final ink = flat ? AppColors.lapis : scheme.onPrimary;
        return Pressable(
          key: const Key('play-button'),
          scale: 0.88,
          label: s == PlayerStatus.loading ? 'بند یې کړئ' : (on ? 'ودرول' : 'چلول'),
          onTap: app.player.toggle,
          child: SizedBox.square(
            dimension: size,
            child: DecoratedBox(
              decoration: BoxDecoration(shape: BoxShape.circle, color: flat ? Colors.white : scheme.primary),
              child: Stack(alignment: Alignment.center, children: [
                if (busy)
                  SizedBox.square(
                    dimension: size - 6,
                    child: CircularProgressIndicator(strokeWidth: 2.5, color: ink.withValues(alpha: 0.7)),
                  ),
                TweenAnimationBuilder<double>(
                  tween: Tween(end: on ? 1 : 0),
                  duration: const Duration(milliseconds: 160),
                  builder: (context, v, _) => s == PlayerStatus.error
                      ? Icon(Icons.refresh_rounded, size: size * 0.5, color: ink)
                      : CustomPaint(size: Size.square(size * 0.4), painter: _PlayGlyph(v, ink)),
                ),
              ]),
            ),
          ),
        );
      },
    );
  }
}

/// A triangle that turns into two bars.
class _PlayGlyph extends CustomPainter {
  const _PlayGlyph(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    double m(double a, double b) => a + (b - a) * t;
    final p = Paint()
      ..color = color
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = w * 0.1
      ..style = PaintingStyle.fill;
    final left = Path()
      ..moveTo(m(w * 0.16, w * 0.10), m(0, 0))
      ..lineTo(m(w * 0.58, w * 0.38), m(h * 0.25, 0))
      ..lineTo(m(w * 0.58, w * 0.38), m(h * 0.75, h))
      ..lineTo(m(w * 0.16, w * 0.10), m(h, h))
      ..close();
    final right = Path()
      ..moveTo(m(w * 0.57, w * 0.62), m(h * 0.245, 0))
      ..lineTo(m(w, w * 0.90), m(h * 0.5, 0))
      ..lineTo(m(w, w * 0.90), m(h * 0.5, h))
      ..lineTo(m(w * 0.57, w * 0.62), m(h * 0.755, h))
      ..close();
    canvas
      ..drawPath(left, p)
      ..drawPath(right, p);
  }

  @override
  bool shouldRepaint(_PlayGlyph old) => old.t != t || old.color != color;
}

class _MuteButton extends StatelessWidget {
  const _MuteButton();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: app.player.muted,
      builder: (context, m, _) => IconButton(
        tooltip: m ? 'غږ پرانیزئ' : 'غږ بند کړئ',
        onPressed: app.player.toggleMute,
        icon: Icon(m ? Icons.volume_off_rounded : Icons.volume_up_rounded),
      ),
    );
  }
}

/// Leaves a pause behind: jumps to what is on air now.
class _LiveNowButton extends StatelessWidget {
  const _LiveNowButton();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return IconButton(
      tooltip: 'اوسنۍ خپرونې ته ورشئ',
      onPressed: app.player.goLive,
      icon: const Icon(Icons.sensors_rounded),
    );
  }
}

/// Video quality: picks what slow internet can carry.
class _QualityMenu extends StatelessWidget {
  const _QualityMenu({this.iconOnly = false});
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<StreamQuality>(
      valueListenable: app.settings.quality,
      builder: (context, q, _) => PopupMenuButton<StreamQuality>(
        tooltip: 'کیفیت: ${qualityLabels[q]!.$1}',
        initialValue: q,
        icon: Icon(qualityLabels[q]!.$3),
        onSelected: (v) {
          app.settings.quality.value = v;
          app.player.applyQuality();
        },
        itemBuilder: (_) => [
          for (final e in qualityLabels.entries)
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
      ),
    );
  }
}

const qualityLabels = {
  StreamQuality.auto: ('اتومات', 'د انټرنېټ سره سم؛ په سستۍ کې ټیټېږي', Icons.auto_mode_rounded),
  StreamQuality.low: ('ټیټ', 'لږ ډېټا، سست انټرنېټ', Icons.signal_cellular_alt_1_bar_rounded),
  StreamQuality.high: ('لوړ', 'تر ټولو ښه انځور، چټک انټرنېټ', Icons.hd_rounded),
  StreamQuality.audio: ('یوازې غږ', 'ویډیو نه ښکاري، تر ټولو کمه ډېټا', Icons.headphones_rounded),
};

/// Live text on or off for this channel.
class CcButton extends StatelessWidget {
  const CcButton(this.channel, {super.key, this.iconOnly = false});

  final Channel channel;
  final bool iconOnly;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LiveBuilder(
      listenable: ObservableListenable(app.hub),
      builder: (context, _) {
        final on = app.hub.isOn(channel.id);
        final scheme = Theme.of(context).colorScheme;
        final ink = on ? scheme.onPrimary : scheme.onPrimaryContainer;
        return Pressable(
          key: const Key('cc-button'),
          label: on ? 'ژوندی متن بند کړئ' : 'ژوندی متن پیل کړئ',
          selected: on,
          onTap: () => startText(context, channel),
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: EdgeInsets.symmetric(horizontal: iconOnly ? 12 : 16, vertical: 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              color: on ? scheme.primary : Palette.of(context).accentSoft,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(on ? Icons.subtitles_rounded : Icons.subtitles_outlined, size: 21, color: ink),
              if (!iconOnly) ...[
                const SizedBox(width: 8),
                Text(on ? 'متن روان دی' : 'ژوندی متن',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: ink)),
              ],
            ]),
          ),
        );
      },
    );
  }
}

/// Switches live text on or off; when nobody can write it, it leads to
/// where that is set.
void startText(BuildContext context, Channel c) {
  final app = AppScope.of(context);
  final err = app.toggleCaptions(c);
  if (err == null) return;
  toast(context, err);
  if (!app.settings.canCaption) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    app.tab.value = Tabs.settings;
  }
}

class _TextPanel extends StatelessWidget {
  const _TextPanel(this.channel, {this.plain = false, this.bottom = 0});

  final Channel channel;

  /// Straight on the page, without a card (phones).
  final bool plain;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final body = LiveBuilder(
      listenable: Listenable.merge([ObservableListenable(app.hub), app.settings.captionAccess]),
      builder: (context, _) {
        final s = app.hub.sessionOf(channel.id);
        if (s == null) return _TextHint(channel, bottom: bottom);
        final pinned = app.isPinned(channel.id);
        return Column(key: ValueKey(s), children: [
          LiveTextHeader(s, actions: [
            IconButton(
              tooltip: pinned ? 'د بل چینل په پرانیستلو سره هم پاتې کېږي' : 'وساتئ: د بل چینل سره یو ځای هم ولیکل شي',
              isSelected: pinned,
              onPressed: pinned
                  ? null
                  : () {
                      app.pin(channel.id);
                      app.hub.notify();
                      toast(context, 'دا متن به د «لایو» په پاڼه کې روان پاتې شي');
                    },
              icon: Icon(pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, size: 20),
            ),
          ]),
          Divider(height: 1, color: Palette.of(context).border),
          Expanded(child: LiveText(s, bottom: bottom)),
        ]);
      },
    );
    return plain ? body : Panel(clip: true, child: body);
  }
}

class _TextHint extends StatelessWidget {
  const _TextHint(this.channel, {required this.bottom});

  final Channel channel;
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final ready = settings.canCaption;
    final own = settings.writer.value == CaptionWriter.sammaa;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: EmptyState(
        icon: Icons.subtitles_rounded,
        title: ready
            ? 'ژوندی متن بند دی'
            : own
                ? 'د سمّاع سرور لا نه دی نښلول شوی'
                : 'د ژوندي متن لپاره کیلي پکار ده',
        text: ready
            ? 'خبرې کلمه په کلمه، د غږ سره سم لیکل کېږي. تر ${CaptionHub.maxSessions} چینلونو په یو وخت.'
            : own
                ? 'په تنظیماتو کې د Hugging Face ټوکن یو ځل ورکړئ؛ یوازې په همدې وسیله کې ساتل کېږي.'
                : 'د Google Gemini وړیا API کیلي یو ځل ورکړئ؛ یوازې په همدې وسیله کې ساتل کېږي.',
        actions: [
          FilledButton.icon(
            onPressed: () => startText(context, channel),
            icon: Icon(ready ? Icons.subtitles_rounded : Icons.key_rounded),
            label: Text(ready ? 'پیل یې کړئ' : 'تنظیماتو ته'),
          ),
        ],
      ),
    );
  }
}

/// The player on a phone, over everything else.
class PlayerPage extends StatelessWidget {
  const PlayerPage({super.key});

  static void open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PlayerPage()));

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, c, _) => Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'ښکته یې کړئ (غږ روان پاتې کېږي)',
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
            onPressed: () => Navigator.of(context).pop(),
          ),
          centerTitle: true,
          title: Text(c?.name ?? ''),
          actions: [
            if (c != null) ...[
              FavouriteButton(c),
              IconButton(
                tooltip: 'د سټېشن معلومات',
                onPressed: () => showChannelInfo(context, c),
                icon: const Icon(Icons.info_outline_rounded),
              ),
            ],
          ],
        ),
        body: const PlayerPane(compact: true),
      ),
    );
  }
}

class FavouriteButton extends StatelessWidget {
  const FavouriteButton(this.channel, {super.key});
  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).settings;
    return ValueListenableBuilder<Set<String>>(
      valueListenable: s.favourites,
      builder: (context, favs, _) {
        final fav = favs.contains(channel.id);
        return IconButton(
          tooltip: fav ? 'له خوښو لرې کړئ' : 'خوښ (پورته ښکاري)',
          onPressed: () {
            buzz(context);
            s.toggleFavourite(channel.id);
          },
          icon: AnimatedSwitcher(
            duration: Motion.medium,
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: Icon(
              fav ? Icons.star_rounded : Icons.star_outline_rounded,
              key: ValueKey(fav),
              color: fav ? AppColors.saffron : Palette.of(context).faint,
            ),
          ),
        );
      },
    );
  }
}
