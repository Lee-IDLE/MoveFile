import 'package:material_ui/material_ui.dart';

import '../theme.dart';

enum StatusKind { idle, connecting, connected, lost }

Color statusColor(BuildContext context, StatusKind kind) {
  final tokens = context.tokens;
  final scheme = Theme.of(context).colorScheme;
  switch (kind) {
    case StatusKind.idle:
      return scheme.onSurfaceVariant;
    case StatusKind.connecting:
      return tokens.warning;
    case StatusKind.connected:
      return tokens.success;
    case StatusKind.lost:
      return scheme.error;
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.kind});

  final StatusKind kind;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: AppTokens.statusDotSize,
      height: AppTokens.statusDotSize,
      decoration: BoxDecoration(
        color: statusColor(context, kind),
        shape: BoxShape.circle,
      ),
    );
  }
}

class StatusLabel extends StatelessWidget {
  const StatusLabel({super.key, required this.kind, required this.text});

  final StatusKind kind;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusDot(kind: kind),
        const SizedBox(width: AppTokens.s2),
        Text(text, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}
