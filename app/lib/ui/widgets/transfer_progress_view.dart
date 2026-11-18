import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

class TransferProgressView extends StatelessWidget {
  const TransferProgressView({
    super.key,
    required this.progress,
    this.fillColor,
    this.showCurrent = true,
  });

  final TransferProgress progress;
  final Color? fillColor;
  final bool showCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final percent = (progress.fraction * 100).round();
    final color = fillColor ?? scheme.primary;
    final remaining = progress.remaining;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          value: '$percent%',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppTokens.progressHeight / 2),
            child: LinearProgressIndicator(
              value: progress.fraction,
              minHeight: AppTokens.progressHeight,
              backgroundColor: theme.extension<AppTokens>()!.neutral,
              valueColor: AlwaysStoppedAnimation<Color>(color),
            ),
          ),
        ),
        const SizedBox(height: AppTokens.s2),
        Row(
          children: [
            Expanded(
              child: Text(
                '${formatCount(progress.doneFiles)}/${formatCount(progress.totalFiles)} 파일'
                ' · ${formatBytes(progress.processedBytes)}/${formatBytes(progress.totalBytes)}',
                style: tabularFigures(theme.textTheme.bodySmall!),
              ),
            ),
            Text(
              '$percent%',
              style: tabularFigures(theme.textTheme.bodySmall!),
            ),
          ],
        ),
        if (showCurrent) ...[
          const SizedBox(height: AppTokens.s1),
          Text(
            [
              if (progress.currentPath != null) progress.currentPath!,
              if (progress.bps > 0) formatSpeed(progress.bps),
              if (remaining != null)
                '${formatRemaining(remaining)} 남음'
              else
                '계산 중…',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
