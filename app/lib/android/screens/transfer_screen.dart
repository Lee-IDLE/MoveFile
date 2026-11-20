import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/error_text.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/info_banner.dart';
import '../../ui/widgets/transfer_progress_view.dart';
import '../client_controller.dart';
import 'result_screen.dart';

class TransferScreen extends StatefulWidget {
  const TransferScreen({
    super.key,
    required this.controller,
    this.send = false,
    this.startSend = false,
  });

  final ClientController controller;

  /// §17.7: phone → PC, using the offer that [ClientController.beginSend] made.
  final bool send;

  /// §17.7 retry: start a new offer from here instead of A4.
  final bool startSend;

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
      if (widget.send && widget.startSend) {
        final code = await widget.controller.beginSend();
        if (!mounted || _finished) return;
        if (code != null) {
          _finished = true;
          if (code == FdErrorCode.RECV_NO_RESPONSE) {
            _showResult(TransferResult(
              outcome: TransferOutcome.failed,
              ok: 0,
              skipped: 0,
              failed: 0,
              totalBytes: widget.controller.sender.shareInfo.bytes,
              duration: Duration.zero,
              failures: const [],
              code: code,
            ));
            return;
          }
          if (widget.controller.state == ConnState.connected) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(errorText(code))),
            );
            Navigator.of(context).pop();
          }
          return;
        }
      }

      final result = widget.send
          ? await (widget.controller.sendFuture ??
              Future<TransferResult>.error(
                const FdError(FdErrorCode.INTERNAL),
              ))
          : await widget.controller.transfer();
      if (!mounted || _finished) return;
      _finished = true;
      if (!widget.send && result.code == FdErrorCode.SHARE_NONE) {
        // §7.4.1: no folder on the PC yet, go back to A4 with the message.
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorText(FdErrorCode.SHARE_NONE))),
        );
        Navigator.of(context).pop();
        return;
      }
      _showResult(result);
    } on FdError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.code.name)),
      );
      Navigator.of(context).pop();
    }
  }

  void _showResult(TransferResult result) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ResultScreen(
          controller: widget.controller,
          result: result,
        ),
      ),
    );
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
    if (confirmed != true) return;
    if (widget.send) {
      await widget.controller.cancelSend();
    } else {
      widget.controller.cancelTransfer();
    }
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
          title: Text(widget.send ? '보내는 중' : '가져오는 중'),
          leading: IconButton(
            icon: const Icon(Icons.close),
            onPressed: _confirmCancel,
          ),
        ),
        body: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final progress = controller.progress;
            final waiting = widget.send && progress == null;
            return Padding(
              padding: const EdgeInsets.all(AppTokens.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (progress != null)
                    TransferProgressView(progress: progress)
                  else
                    const LinearProgressIndicator(minHeight: 8),
                  if (waiting) ...[
                    const SizedBox(height: AppTokens.s2),
                    const Text('PC가 받기를 기다리는 중…'),
                  ],
                  const SizedBox(height: AppTokens.s6),
                  const InfoBanner(
                    kind: BannerKind.warning,
                    message: '전송 중에는 앱을 닫거나 다른 앱으로 전환하지 마세요',
                  ),
                  const Spacer(),
                  SizedBox(
                    height: AppTokens.minTouchTarget,
                    child: OutlinedButton(
                      onPressed: controller.cancelling ? null : _confirmCancel,
                      child: controller.cancelling
                          ? const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                SizedBox(width: AppTokens.s2),
                                Text('취소 중…'),
                              ],
                            )
                          : const Text('취소'),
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
