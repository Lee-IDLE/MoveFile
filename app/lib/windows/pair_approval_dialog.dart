import 'package:material_ui/material_ui.dart';

import '../ui/theme.dart';
import 'server_controller.dart';

/// §18.5.4 / 디자인 §8.1 W2: a remote pairing needs an explicit approval.
class PairApprovalDialog extends StatefulWidget {
  const PairApprovalDialog({
    super.key,
    required this.controller,
    required this.request,
  });

  final ServerController controller;
  final PairRequest request;

  @override
  State<PairApprovalDialog> createState() => _PairApprovalDialogState();
}

class _PairApprovalDialogState extends State<PairApprovalDialog> {
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_closeWhenDone);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_closeWhenDone);
    super.dispose();
  }

  void _closeWhenDone() {
    if (_closed || widget.controller.pendingApproval != null || !mounted) return;
    _closed = true;
    // `maybePop` honours PopScope(canPop: false) and does nothing; the dialog
    // must go once the approval ends. Esc/barrier stay blocked.
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final request = widget.request;
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('새 기기 연결 요청'),
        content: SizedBox(
          width: 420,
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${request.deviceName}이(가) 다른 네트워크에서 이 PC에 연결하려고 합니다.',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: AppTokens.s1),
                Text('방금 직접 QR을 스캔한 기기가 맞을 때만 허용하세요.', style: secondary),
                const SizedBox(height: AppTokens.s3),
                Text('확인 코드', style: secondary),
                const SizedBox(height: AppTokens.s1),
                Text(
                  request.confirmCode,
                  style: tabularFigures(theme.textTheme.headlineSmall!),
                ),
                const SizedBox(height: AppTokens.s1),
                Text('휴대폰 화면의 확인 코드와 같은지 확인하세요', style: secondary),
                const SizedBox(height: AppTokens.s1),
                Text(
                  '${widget.controller.approvalSeconds}초 후 자동으로 거부됩니다',
                  style: tabularFigures(secondary!),
                ),
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton(
            autofocus: true,
            // The controller clears `pendingApproval`; the listener pops once.
            onPressed: widget.controller.rejectPairing,
            child: const Text('거부'),
          ),
          FilledButton(
            onPressed: widget.controller.approvePairing,
            child: const Text('허용'),
          ),
        ],
      ),
    );
  }
}
