import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../app/channel.dart';
import '../app/player.dart';
import '../app/scope.dart';
import '../captions/hub.dart';
import 'caption_view.dart';
import 'listenable.dart';
import 'widgets.dart';

/// The channel being watched or heard, with its live captions below.
class PlayerPane extends StatelessWidget {
  const PlayerPane({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return ValueListenableBuilder<Channel?>(
      valueListenable: app.player.current,
      builder: (context, channel, _) {
        if (channel == null) return const _Empty();
        return Column(children: [
          if (!channel.isRadio)
            const _VideoBox()
          else
            _RadioCard(channel),
          _Controls(channel),
          const Divider(height: 1),
          Expanded(child: _Captions(channel)),
        ]);
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.subtitles_rounded, size: 56, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text('یو چینل وټاکئ', style: t.titleMedium),
          const SizedBox(height: 6),
          Text('ویډیو یا راډیو به دلته چلېږي، او د CC په تڼۍ یې خبرې په ژوندي متن اوړي.',
              textAlign: TextAlign.center, style: t.bodySmall),
        ]),
      ),
    );
  }
}

class _VideoBox extends StatelessWidget {
  const _VideoBox();

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return LayoutBuilder(builder: (context, box) {
      // At most 45% of the height, so the captions keep their room.
      final maxH = MediaQuery.sizeOf(context).height * 0.45;
      var w = box.maxWidth;
      if (w * 9 / 16 > maxH) w = maxH * 16 / 9;
      return Container(
        color: Colors.black,
        alignment: Alignment.center,
        child: SizedBox(
          width: w,
          height: w * 9 / 16,
          child: RepaintBoundary(
            child: app.player.enabled
                ? Video(controller: app.player.video, controls: NoVideoControls, fill: Colors.black)
                : const ColoredBox(color: Colors.black),
          ),
        ),
      );
    });
  }
}

class _RadioCard extends StatelessWidget {
  const _RadioCard(this.channel);

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(children: [
        ChannelAvatar(channel, size: 64),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(channel.name, style: t.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(
              [if (channel.fm != null) channel.fm!, channel.langLabel].where((s) => s.isNotEmpty).join(' · '),
              style: t.bodySmall,
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls(this.channel);

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Row(children: [
        ValueListenableBuilder<PlayerStatus>(
          valueListenable: app.player.status,
          builder: (context, s, _) => IconButton.filledTonal(
            tooltip: s == PlayerStatus.playing ? 'ودرول' : 'چلول',
            iconSize: 28,
            onPressed: app.player.toggle,
            icon: switch (s) {
              PlayerStatus.loading || PlayerStatus.buffering => const SizedBox(
                  width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
              PlayerStatus.playing => const Icon(Icons.pause_rounded),
              PlayerStatus.error => const Icon(Icons.refresh_rounded),
              _ => const Icon(Icons.play_arrow_rounded),
            },
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: app.player.muted,
          builder: (context, m, _) => IconButton(
            tooltip: m ? 'غږ پرانیزئ' : 'غږ بند کړئ',
            onPressed: app.player.toggleMute,
            icon: Icon(m ? Icons.volume_off_rounded : Icons.volume_up_rounded),
          ),
        ),
        Expanded(
          child: ValueListenableBuilder<String?>(
            valueListenable: app.player.message,
            builder: (context, msg, _) => Text(
              msg ?? (channel.isRadio ? '' : channel.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: msg == null ? t.titleSmall : t.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
        _CcButton(channel),
      ]),
    );
  }
}

/// Live captions on or off for this channel.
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
        return FilledButton.tonalIcon(
          style: on
              ? FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.primary,
                  foregroundColor: Theme.of(context).colorScheme.onPrimary)
              : null,
          onPressed: () {
            final err = app.toggleCaptions(channel);
            if (err != null) {
              toast(context, err);
              if (!app.settings.hasKey) app.tab.value = 2;
            }
          },
          icon: Icon(on ? Icons.closed_caption_rounded : Icons.closed_caption_off_rounded),
          label: Text(on ? 'ژوندی متن روان' : 'ژوندی متن (CC)'),
        );
      },
    );
  }
}

class _Captions extends StatelessWidget {
  const _Captions(this.channel);

  final Channel channel;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final hub = app.hub;
    return ListenableBuilder(
      listenable: ObservableListenable(hub),
      builder: (context, _) {
        final s = hub.sessionOf(channel.id);
        if (s == null) return _CaptionHint(hasKey: app.settings.hasKey);
        return Column(children: [
          CaptionHeader(s),
          Expanded(child: CaptionView(s)),
        ]);
      },
    );
  }
}

class _CaptionHint extends StatelessWidget {
  const _CaptionHint({required this.hasKey});

  final bool hasKey;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          hasKey
              ? 'د «ژوندی متن» تڼۍ کېکاږئ: خبرې به دلته کلمه په کلمه ولیکل شي.\n'
                  'تر ${CaptionHub.maxSessions} چینلونو په یو وخت کې د «ژوندی متن» په پاڼه کې.'
              : 'د ژوندي متن لپاره په تنظیماتو کې د Gemini API کیلي ورکړئ (وړیا ترلاسه کېږي).',
          textAlign: TextAlign.center,
          style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}
