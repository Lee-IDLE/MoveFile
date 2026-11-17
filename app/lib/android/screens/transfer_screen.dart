import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/error_text.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/info_banner.dart';
import '../../ui/widgets/transfer_progress_view.dart';
import '../client_controller.dart';
import 'result_screen.dart';

class TransferScreen extends StatefulWidget {
  const TransferScreen({super.key, required this.controller});

  final ClientController controller;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    try {
      final result = await widget.controller.transfer();
      if (!mounted || _finished) return;
      _finished = true;
      if (result.code == FdErrorCode.SHARE_NONE) {
        // §7.4.1: no folder on the PC yet, go back to A4 with the message.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorText(FdErrorCode.SHARE_NONE))),
        );
        Navigator.of(context).pop();
        return;
      }
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ResultScreen(
            controller: widget.controller,
            result: result,
          ),
        ),
      );
    } on FdError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.code.name)),
      );
      Navigator.of(context).pop();
    }
  }

  Future<void> _confirmCancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('전송 취소'),
        content: const Text('전송을 취소할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('계속'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('취소'),
          ),
        ],
      ),
    );
    if (confirmed == true) widget.controller.cancelTransfer();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmCancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('전송 중'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _confirmCancel,
          ),
        ),
        body: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final progress = controller.progress;
            return Padding(
              padding: const EdgeInsets.all(AppTokens.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (progress != null)
                    TransferProgressView(progress: progress)
                  else
                    const LinearProgressIndicator(minHeight: 8),
                  const SizedBox(height: AppTokens.s6),
                  const InfoBanner(
                    kind: BannerKind.warning,
                    message: '전송 중에는 앱을 닫거나 다른 앱으로 전환하지 마세요',
                  ),
                  const Spacer(),
                  SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton(
                      onPressed: _confirmCancel,
                      child: const Text('취소'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
