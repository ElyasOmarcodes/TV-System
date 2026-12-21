import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.state});

  final AppState state;

  static const _accents = <(String, Color)>[
    ('هندواڼه', Color(0xFFA70D67)),
    ('شنه', Color(0xFF009458)),
    ('آبي', Color(0xFF2563EB)),
    ('نارنجي', Color(0xFFEA7A28)),
    ('بنفش', Color(0xFF7C4DBD)),
  ];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final theme = Theme.of(context);
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            return ListView(
              padding: EdgeInsets.fromLTRB(
                wide ? 28 : 18,
                22,
                wide ? 28 : 18,
                110,
              ),
              children: [
                Text('تنظیمات', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 20),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 8,
                    ),
                    child: Column(
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: _iconTile(
                            context,
                            Icons.dark_mode_rounded,
                            4,
                          ),
                          title: const Text('تیاره حالت'),
                          subtitle: const Text('Dark mode'),
                          value: state.darkMode,
                          onChanged: state.setDarkMode,
                        ),
                        Divider(height: 1, color: theme.colorScheme.outline),
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: _iconTile(
                            context,
                            Icons.language_rounded,
                            3,
                          ),
                          title: const Text('ژبه'),
                          subtitle: const Text('پښتو'),
                          trailing: const Icon(Icons.chevron_left_rounded),
                          onTap: () => _showLanguages(context),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                const SectionHeader(title: 'د رنګ ټاکنه'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: [
                        for (final (label, color) in _accents)
                          _accentSwatch(context, label, color),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 26),
                const SectionHeader(title: 'د اپ په اړه'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            LetterTile(
                              letter: 'ټ',
                              colorIndex: 0,
                              size: 54,
                              radius: 18,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'ټي وي سیستم',
                                    style: theme.textTheme.titleLarge,
                                  ),
                                  Text(
                                    'نسخه 0.1.0 — UI نمونه',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          'دا لومړی پړاو دی: یوازې UI/UX او نمونه‌یي معلومات دي. '
                          'تر اوسه رښتینی خپرېدل (streaming) نشته؛ چینلونه او '
                          'راډیوګانې یوازې د ډیزاین ښودلو لپاره دي.',
                          style: theme.textTheme.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _iconTile(BuildContext context, IconData icon, int colorIndex) {
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: AppColors.pastel(colorIndex, isDark(context)),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(
        icon,
        size: 21,
        color: AppColors.pastelInk(colorIndex, isDark(context)),
      ),
    );
  }

  Widget _accentSwatch(BuildContext context, String label, Color color) {
    final selected = state.accent == color;
    return InkWell(
      onTap: () => state.setAccent(color),
      borderRadius: BorderRadius.circular(18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.onSurface
                    : Colors.transparent,
                width: 2.5,
              ),
            ),
            child: selected
                ? const Icon(Icons.check_rounded, color: Colors.white)
                : null,
          ),
          const SizedBox(height: 6),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }

  void _showLanguages(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'ژبه وټاکئ',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                  tileColor: AppColors.pastel(0, isDark(sheetContext)),
                  title: const Text('پښتو'),
                  trailing: Icon(
                    Icons.check_circle_rounded,
                    color: state.accent,
                  ),
                  onTap: () => Navigator.pop(sheetContext),
                ),
                for (final lang in ['دري', 'English'])
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    title: Text(lang),
                    subtitle: const Text('ژر راځي'),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('دا ژبه ژر راځي'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
