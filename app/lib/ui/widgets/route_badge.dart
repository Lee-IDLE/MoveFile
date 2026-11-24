import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// §18.10 / 디자인 §8: `직접` / `중계` next to the connection status.
class RouteBadge extends StatelessWidget {
  const RouteBadge({super.key, required this.route});

  final ConnRoute route;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final relay = route == ConnRoute.relay;
    return Container(
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.s2),
      decoration: BoxDecoration(
        color: relay ? scheme.primaryContainer : scheme.outlineVariant,
        borderRadius: BorderRadius.circular(AppTokens.radiusInner),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (relay) ...[
            Icon(Icons.cloud, size: 14, color: scheme.primary),
            const SizedBox(width: AppTokens.s1),
          ],
          Text(
            relay ? '중계' : '직접',
            style: theme.textTheme.bodySmall?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: relay ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
