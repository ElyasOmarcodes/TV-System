import 'package:material_ui/material_ui.dart';

import '../../teach/class_room.dart';
import '../../teach/clip_sound.dart';
import '../glass.dart';
import '../theme.dart';
import '../widgets.dart';

/// `40 ثانیې`, `12 دقیقې`, `1.4 ساعته`.
String howLong(double hours) {
  final s = (hours * 3600).round();
  if (s < 60) return '$s ثانیې';
  if (s < 3600) return '${(s / 60).round()} دقیقې';
  return '${hours.toStringAsFixed(1)} ساعته';
}

String whenWas(DateTime? t, {DateTime? now}) {
  if (t == null) return 'لا یې کار نه دی کړی';
  final d = (now ?? DateTime.now()).difference(t);
  if (d.inMinutes < 2) return 'همدا اوس';
  if (d.inHours < 1) return '${d.inMinutes} دقیقې مخکې';
  if (d.inHours < 24) return '${d.inHours} ساعته مخکې';
  return d.inDays == 1 ? 'پرون' : '${d.inDays} ورځې مخکې';
}

int percent(int n, int of) => of == 0 ? 0 : (100 * n / of).round();

/// Runs [work]; what went wrong is told at the bottom of the screen.
Future<bool> attempt(BuildContext context, Future<void> Function() work) async {
  try {
    await work();
    return true;
  } on ClassError catch (e) {
    if (context.mounted) toast(context, e.message);
    return false;
  }
}

/// A title and what belongs to it, on a pane.
class Card2 extends StatelessWidget {
  const Card2({super.key, required this.children, this.title, this.icon, this.trailing});

  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Panel(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null) ...[
          Row(children: [
            if (icon != null) ...[Icon(icon, size: 21, color: scheme.primary), const SizedBox(width: 9)],
            Expanded(child: Text(title!, style: Theme.of(context).textTheme.titleMedium)),
            ?trailing,
          ]),
          const SizedBox(height: 10),
        ],
        ...children,
      ]),
    );
  }
}

/// A large button: a picture, what it does, and one line about it.
class BigButton extends StatelessWidget {
  const BigButton(this.title, this.text, this.icon, {super.key, required this.onTap, this.filled = false, this.busy = false});

  final String title;
  final String text;
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = Palette.of(context);
    final ink = filled ? Colors.white : scheme.onSurface;
    final mark = filled ? AppColors.saffron : scheme.primary;
    return Pressable(
      scale: 0.97,
      onTap: busy ? null : onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 78),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: filled
            ? const ColorField([Color(0xFF3B5BEF), AppColors.lapis, AppColors.lapisDeep], radius: 26)
            : ShapeDecoration(color: p.glass, shape: GlassBorder(radius: 26, dark: p.dark)),
        child: Row(children: [
          SizedBox.square(
            dimension: 34,
            child: busy ? Padding(padding: const EdgeInsets.all(5), child: CircularProgressIndicator(strokeWidth: 3, color: mark)) : Icon(icon, color: mark, size: 32),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16, height: 1.5)),
              Text(text, style: TextStyle(color: ink.withValues(alpha: 0.74), fontSize: 12.5, height: 1.55)),
            ]),
          ),
          Icon(Icons.chevron_right_rounded, color: ink.withValues(alpha: 0.5)),
        ]),
      ),
    );
  }
}

/// A number and what it counts.
class Count extends StatelessWidget {
  const Count(this.told, this.label, this.color, {super.key, this.onTap});

  final Told told;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final body = Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(18)),
      child: Column(children: [
        Text('${told.clips}', style: TextStyle(fontFamily: 'Manrope', fontSize: 20, height: 1.3, fontWeight: FontWeight.w800, color: color)),
        Text(label, maxLines: 1, style: t.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
        Text(told.clips == 0 ? '—' : howLong(told.hours), maxLines: 1, style: t.labelSmall),
      ]),
    );
    return onTap == null || told.clips == 0 ? body : Pressable(scale: 0.95, onTap: onTap, child: body);
  }
}

/// The three states of what somebody sent.
class Counts extends StatelessWidget {
  const Counts({super.key, required this.waiting, required this.yes, required this.no, this.onTap});

  final Told waiting;
  final Told yes;
  final Told no;
  final void Function(String state, String title)? onTap;

  @override
  Widget build(BuildContext context) {
    Widget one(Told t, String state, String label, Color c) =>
        Expanded(child: Count(t, label, c, onTap: onTap == null ? null : () => onTap!(state, label)));
    final dark = Palette.of(context).dark;
    return Row(children: [
      one(waiting, 'waiting', 'په تمه', dark ? AppColors.saffron : AppColors.saffronInk),
      const SizedBox(width: 8),
      one(yes, 'yes', 'منل شوې', AppColors.ok),
      const SizedBox(width: 8),
      one(no, 'no', 'رد شوې', AppColors.live),
    ]);
  }
}

/// In what condition these clips are: languages, where from, how clean,
/// and whether the text was looked at.
class Conditions extends StatelessWidget {
  const Conditions(this.told, {super.key});

  final Told told;

  @override
  Widget build(BuildContext context) {
    if (told.clips == 0) return const SizedBox.shrink();
    final noisy = percent(told.noisy, told.clips);
    final same = percent(told.same, told.clips);
    const from = {'mic': ('ثبت شوی', Icons.mic_rounded), 'file': ('فایل', Icons.folder_rounded), 'radio': ('راډیو', Icons.radio_rounded)};
    return Wrap(spacing: 6, runSpacing: 6, children: [
      for (final e in told.langs.entries) Tag('${teachLangs[e.key] ?? e.key}: ${howLong(e.value)}', icon: Icons.translate_rounded),
      for (final e in told.kinds.entries)
        if (from[e.key] case (final name, final icon)) Tag(name, icon: icon, tooltip: howLong(e.value)),
      Tag('پاک غږ ${percent(told.clean, told.clips)}٪', icon: Icons.volume_up_rounded, color: AppColors.ok, tooltip: 'غږونه چې شور پکې نشته'),
      if (noisy > 0) Tag('شور $noisy٪', icon: Icons.grain_rounded, color: noisy > 30 ? AppColors.live : AppColors.warn, tooltip: 'غږونه چې ډېر شور پکې دی'),
      Tag('بې بدلونه $same٪',
          icon: Icons.content_copy_rounded,
          color: same > 80 && told.clips > 5 ? AppColors.warn : null,
          tooltip: 'هغه ټوټې چې د موډل متن پکې نه دی بدل شوی. که ډېرې وي، ښایي غور پرې نه وي شوی.'),
    ]);
  }
}

/// The languages, one of them chosen.
class LangChoice extends StatelessWidget {
  const LangChoice(this.lang, {super.key, required this.onChanged});

  final String lang;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 4, children: [
        for (final e in teachLangs.entries)
          ChoiceChip(label: Text(e.value), selected: e.key == lang, showCheckmark: false, onSelected: onChanged == null ? null : (_) => onChanged!(e.key)),
      ]);
}

/// Hears a clip: play, where it is, and slower.
class SoundBar extends StatelessWidget {
  const SoundBar(this.sound, {super.key, required this.seconds, this.loading = false});

  final ClipSound sound;
  final double seconds;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: sound,
      builder: (context, _) => Row(children: [
        Pressable(
          key: const Key('clip-play'),
          label: sound.playing ? 'ودروئ' : 'واورئ',
          onTap: loading ? null : sound.toggle,
          child: Container(
            width: 64,
            height: 64,
            decoration: const ColorField([Color(0xFF3B5BEF), AppColors.lapis, AppColors.lapisDeep], radius: 32),
            child: loading
                ? const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white))
                : Icon(sound.playing ? Icons.pause_rounded : (sound.at >= 1 ? Icons.replay_rounded : Icons.play_arrow_rounded), color: Colors.white, size: 36),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Directionality(
            // Time goes to the right, as in every player.
            textDirection: TextDirection.ltr,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(trackHeight: 7, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8)),
              child: Slider(value: sound.at.clamp(0.0, 1.0), onChanged: loading ? null : sound.seek),
            ),
          ),
        ),
        Text('${seconds.round()} ث', style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(width: 6),
        Pressable(
          label: 'ورو یې واورئ',
          selected: sound.slow,
          onTap: () => sound.setSlow(!sound.slow),
          child: AnimatedContainer(
            duration: Motion.fast,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
                color: sound.slow ? scheme.primary.withValues(alpha: 0.16) : Palette.of(context).sunken.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(99)),
            child: Text('ورو', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, height: 1.4, color: sound.slow ? scheme.primary : scheme.onSurfaceVariant)),
          ),
        ),
      ]),
    );
  }
}

/// [text] with the words marked that the model had written otherwise.
class Changed extends StatelessWidget {
  const Changed(this.text, this.draft, {super.key, this.style});

  final String text;
  final String draft;
  final TextStyle? style;

  /// Which words of [now] are not in [before], in order.
  static List<bool> changed(List<String> before, List<String> now) {
    final n = before.length, m = now.length;
    final best = List.generate(n + 1, (_) => List.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        best[i][j] = before[i] == now[j] ? best[i + 1][j + 1] + 1 : (best[i + 1][j] > best[i][j + 1] ? best[i + 1][j] : best[i][j + 1]);
      }
    }
    final out = List.filled(m, true);
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (before[i] == now[j]) {
        out[j] = false;
        i++;
        j++;
      } else if (best[i + 1][j] >= best[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final words = text.split(RegExp(r'\s+'));
    final mark = changed(draft.split(RegExp(r'\s+')), words);
    final on = TextStyle(backgroundColor: AppColors.saffron.withValues(alpha: Palette.of(context).dark ? 0.32 : 0.34));
    return Text.rich(
      TextSpan(children: [
        for (final (i, w) in words.indexed) ...[TextSpan(text: w, style: mark[i] ? on : null), const TextSpan(text: ' ')],
      ]),
      style: style,
    );
  }
}

/// What went wrong, where the person looks.
class Trouble extends StatelessWidget {
  const Trouble(this.message, {super.key, this.again});

  final String? message;
  final VoidCallback? again;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return AnimatedSize(
      duration: Motion.medium,
      curve: Motion.enter,
      alignment: Alignment.topCenter,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(18)),
              child: Row(children: [
                Icon(Icons.info_outline_rounded, size: 20, color: color),
                const SizedBox(width: 10),
                Expanded(child: Text(message!, style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.6))),
                if (again != null) TextButton(onPressed: again, child: const Text('بیا هڅه')),
              ]),
            ),
    );
  }
}

/// Shows what [load] brings, a turning mark meanwhile, and its trouble.
/// Pulling down asks again.
class Loaded<T> extends StatelessWidget {
  const Loaded({super.key, required this.value, required this.trouble, required this.load, required this.builder});

  final T? value;
  final String? trouble;
  final Future<void> Function() load;
  final List<Widget> Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final bottom = MediaQuery.paddingOf(context).bottom;
    return RefreshIndicator(
      onRefresh: load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(14, 4, 14, 18 + bottom),
        children: [
          Trouble(trouble, again: load),
          if (trouble != null) const SizedBox(height: 10),
          if (v != null)
            ...builder(context, v)
          else if (trouble == null)
            const Padding(padding: EdgeInsets.only(top: 60), child: Center(child: CircularProgressIndicator())),
        ],
      ),
    );
  }
}

/// A yes or no before something that cannot be undone.
Future<bool> sure(BuildContext context, String title, String text, String yes, {bool danger = true}) async =>
    await showGlassDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text, style: const TextStyle(height: 1.7)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('نه')),
          FilledButton(
            style: danger ? FilledButton.styleFrom(backgroundColor: AppColors.live, foregroundColor: Colors.white) : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(yes),
          ),
        ],
      ),
    ) ??
    false;
