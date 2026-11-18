import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Card with header (icon + title + trailing action), body and footer (§2).
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    this.icon,
    this.trailing,
    this.child,
    this.footer,
  });

  final String title;
  final IconData? icon;
  final Widget? trailing;
  final Widget? child;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.radiusContainer),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
                  const SizedBox(width: AppTokens.s2),
                ],
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
                ?trailing,
              ],
            ),
            if (child != null) ...[
              const SizedBox(height: AppTokens.s3),
              child!,
            ],
            if (footer != null) ...[
              const SizedBox(height: AppTokens.s3),
              footer!,
            ],
          ],
        ),
      ),
    );
  }
}
