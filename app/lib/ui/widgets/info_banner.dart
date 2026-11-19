import 'package:material_ui/material_ui.dart';

import '../theme.dart';

enum BannerKind { info, warning, error }

class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.message,
    this.kind = BannerKind.info,
    this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
  });

  final String message;
  final BannerKind kind;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = context.tokens;
    final (background, foreground, icon) = switch (kind) {
      BannerKind.info => (
          scheme.primaryContainer,
          scheme.primary,
          Icons.info_outline,
        ),
      BannerKind.warning => (
          tokens.warningMuted,
          tokens.warning,
          Icons.warning_amber_outlined,
        ),
      BannerKind.error => (
          scheme.errorContainer,
          scheme.error,
          Icons.error_outline,
        ),
    };

    return Container(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppTokens.radiusElement),
      ),
      padding: const EdgeInsets.all(AppTokens.s3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: foreground),
          const SizedBox(width: AppTokens.s2),
          Expanded(
            child: Text(message, style: theme.textTheme.bodySmall),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s2),
              ),
              child: Text(actionLabel!),
            ),
          if (secondaryLabel != null)
            TextButton(
              onPressed: onSecondary,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s2),
              ),
              child: Text(secondaryLabel!),
            ),
        ],
      ),
    );
  }
}
