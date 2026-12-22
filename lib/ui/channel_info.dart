import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app/channel.dart';
import '../app/scope.dart';
import 'glass.dart';
import 'listenable.dart';
import 'player_pane.dart';
import 'theme.dart';
import 'widgets.dart';

/// Everything known about a station: stream addresses, FM frequencies by
/// province, satellites and how to tune them, languages, website.
Future<void> showChannelInfo(BuildContext context, Channel c) {
  if (MediaQuery.sizeOf(context).width >= 760) {
    Tooltip.dismissAllToolTips();
    return showDialog<void>(
      context: context,
      builder: (d) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 560, maxHeight: MediaQuery.sizeOf(d).height * 0.86),
          child: _Info(c, ScrollController()),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      maxChildSize: 0.96,
      builder: (context, scroll) => _Info(c, scroll),
    ),
  );
}

String categoryName(String c) => switch (c) {
      'news' => 'خبري',
      'general' => 'عمومي',
      'music' => 'موسیقي',
      'education' => 'ښوونیز',
      'religious' => 'دیني',
      'entertainment' => 'تفریحي',
      'movies' => 'فلمونه',
      'sport' => 'سپورټ',
      _ => c,
    };

class _Info extends StatelessWidget {
  const _Info(this.c, this.scroll);

  final Channel c;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final fm = [for (final f in app.catalog.fm) if (f.channelId == c.id) f];
    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      children: [
        Row(children: [
          ChannelAvatar(c, size: 76),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: t.titleLarge),
              if (c.latin.isNotEmpty)
                Text(c.latin,
                    textDirection: TextDirection.ltr,
                    style: t.bodySmall?.copyWith(fontFamily: 'Manrope', fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                Tag(c.isRadio ? 'راډیو' : 'تلویزیون', icon: c.isRadio ? Icons.radio_rounded : Icons.live_tv_rounded),
                if (c.category.isNotEmpty) Tag(categoryName(c.category)),
                if (c.region.isNotEmpty)
                  Tag(c.region == 'inside' ? 'له افغانستان څخه' : 'له بهر څخه', icon: Icons.place_outlined),
                if (c.langLabel.isNotEmpty) Tag(c.langLabel, icon: Icons.translate_rounded),
              ]),
            ]),
          ),
        ]),
        if (c.about.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 14), child: Text(c.about, style: t.bodyMedium?.copyWith(height: 1.7))),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: !c.playable
                  ? null
                  : () {
                      final nav = Navigator.of(context);
                      final phone = MediaQuery.sizeOf(context).width < 760;
                      final again = app.player.current.value?.id == c.id;
                      app.open(c);
                      nav.pop();
                      if (phone && !again) nav.push(MaterialPageRoute<void>(builder: (_) => const PlayerPage()));
                    },
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('چلول'),
            ),
          ),
          const SizedBox(width: 8),
          CcButton(c),
          FavouriteButton(c),
        ]),
        const SizedBox(height: 8),
        _Part('د جریان پته', Icons.link_rounded, children: [
          for (var i = 0; i < c.sources.length; i++) _Source(c, c.sources[i], i),
          if (c.sources.isEmpty) const _Note('آنلاین جریان یې نه دی موندل شوی.'),
        ]),
        if (c.isRadio || fm.isNotEmpty)
          _Part('د FM څپې', Icons.radio_rounded, children: [
            if (fm.isEmpty && c.fm == null) const _Note('د FM څپه یې په ډاډمنو سرچینو کې نه ده موندل شوې.'),
            if (fm.isEmpty && c.fm != null) _Row(c.fm!, 'کابل', latin: true),
            for (final f in fm)
              _Row(f.label, app.catalog.provinces[f.place] ?? f.place, latin: true, unsure: f.unconfirmed),
          ]),
        if (!c.isRadio || c.sats.isNotEmpty)
          _Part('سپوږمکۍ', Icons.satellite_alt_rounded, children: [
            if (c.sats.isEmpty) const _Note('د سپوږمکۍ څپه یې په ډاډمنو سرچینو کې نه ده موندل شوې.'),
            for (final s in c.sats) _Sat(s),
          ]),
        if (c.web != null)
          _Part('وېبپاڼه', Icons.language_rounded, children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: () => launchUrl(Uri.parse(c.web!), mode: LaunchMode.externalApplication),
                child: Text(Uri.parse(c.web!).host, textDirection: TextDirection.ltr),
              ),
            ),
          ]),
        LiveBuilder(
          listenable: ObservableListenable(app.hub),
          builder: (context, _) {
            final s = app.hub.sessionOf(c.id);
            if (s == null) return const SizedBox.shrink();
            return _Part('ژوندی متن', Icons.subtitles_rounded, children: [
              _Row('لیکل شوې کرښې', '${s.captions.lines.length}'),
              _Row('سمې شوې', '${s.checked}'),
              if (s.engineLabel.isNotEmpty) _Row('ماډل', s.engineLabel),
            ]);
          },
        ),
      ],
    );
  }
}

class _Part extends StatelessWidget {
  const _Part(this.title, this.icon, {required this.children});
  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text(title, style: Theme.of(context).textTheme.titleSmall),
          ]),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(color: Palette.of(context).sunken, borderRadius: BorderRadius.circular(18)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ]),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text, style: Theme.of(context).textTheme.bodySmall),
      );
}

class _Row extends StatelessWidget {
  const _Row(this.a, this.b, {this.latin = false, this.unsure = false});
  final String a;
  final String b;
  final bool latin;
  final bool unsure;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Text(a,
            textDirection: latin ? TextDirection.ltr : null,
            style: t.titleSmall?.copyWith(fontFamily: latin ? 'Manrope' : null)),
        const SizedBox(width: 12),
        Expanded(child: Text(b, style: t.bodyMedium, textAlign: TextAlign.end)),
        if (unsure) ...[const SizedBox(width: 8), const _Sure(false)],
      ]),
    );
  }
}

class _Sure extends StatelessWidget {
  const _Sure(this.sure);
  final bool sure;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: sure ? 'په تازه لېست کې لیدل شوې' : 'له زاړه یا دویم لاس لېست څخه؛ ښایي بدله شوې وي',
        child: Icon(sure ? Icons.check_circle_rounded : Icons.help_outline_rounded,
            size: 16, color: sure ? AppColors.ok : AppColors.warn),
      );
}

class _Source extends StatelessWidget {
  const _Source(this.c, this.url, this.i);
  final Channel c;
  final String url;
  final int i;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final t = Theme.of(context).textTheme;
    final u = Uri.tryParse(url);
    final path = u?.path.toLowerCase() ?? '';
    final kind = path.contains('.m3u8')
        ? 'HLS'
        : path.contains('aac')
            ? 'AAC'
            : path.endsWith('.ts')
                ? 'MPEG-TS'
                : c.isRadio
                    ? 'MP3 / Icecast'
                    : 'HTTP';
    return ValueListenableBuilder(
      valueListenable: app.player.status,
      builder: (context, _, _) {
        final now = app.player.current.value?.id == c.id && app.player.url == url;
        return Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const SizedBox(height: 6),
              Row(children: [
                Text(i == 0 ? 'لومړنۍ' : 'بدیل $i', style: t.labelMedium),
                const SizedBox(width: 8),
                Tag(kind, latin: true),
                if (now) ...[const SizedBox(width: 6), const Tag('اوس کارېږي', color: AppColors.ok)],
              ]),
              const SizedBox(height: 2),
              SelectableText(url,
                  maxLines: 2,
                  textDirection: TextDirection.ltr,
                  style: t.bodySmall?.copyWith(fontFamily: 'Manrope', fontSize: 11.5)),
              const SizedBox(height: 6),
            ]),
          ),
          IconButton(
            tooltip: 'پته کاپي کړئ',
            onPressed: () {
              buzz(context);
              Clipboard.setData(ClipboardData(text: url));
              toast(context, 'پته کاپي شوه');
            },
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
        ]);
      },
    );
  }
}

class _Sat extends StatelessWidget {
  const _Sat(this.s);
  final SatEntry s;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s.sat} · ${s.position}',
                textDirection: TextDirection.ltr,
                style: t.titleSmall?.copyWith(fontFamily: 'Manrope')),
            const SizedBox(height: 4),
            Wrap(spacing: 6, runSpacing: 6, textDirection: TextDirection.ltr, children: [
              Tag('${s.mhz} MHz', latin: true, tooltip: 'څپه'),
              Tag(s.pol, latin: true, tooltip: s.pol == 'H' ? 'افقي (Horizontal)' : 'عمودي (Vertical)'),
              if (s.sr != null) Tag('SR ${s.sr}', latin: true, tooltip: 'Symbol rate'),
              if (s.fec != null) Tag('FEC ${s.fec}', latin: true),
              if (s.system.isNotEmpty) Tag(s.system, latin: true),
            ]),
            const SizedBox(height: 4),
            Text(
              s.confirmed ? 'تایید شوې${s.date.isEmpty ? '' : ' · ${s.date}'}' : 'نه ده تایید شوې${s.date.isEmpty ? '' : ' · ${s.date}'}',
              style: t.labelSmall?.copyWith(color: s.confirmed ? AppColors.ok : AppColors.warn),
            ),
          ]),
        ),
        IconButton(
          tooltip: 'د رسیور لپاره کاپي کړئ',
          onPressed: () {
            Clipboard.setData(ClipboardData(text: '${s.sat} ${s.position} ${s.tuning}'));
            toast(context, 'کاپي شو: ${s.tuning}');
          },
          icon: const Icon(Icons.copy_rounded, size: 19),
        ),
      ]),
    );
  }
}
