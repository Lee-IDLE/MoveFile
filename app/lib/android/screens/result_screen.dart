import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../common/screens/error_screen.dart';
import '../../ui/error_text.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/key_value_row.dart';
import '../client_controller.dart';
import 'connecting_screen.dart';
import 'mobile_data_confirm.dart';
import 'transfer_screen.dart';

class ResultScreen extends StatelessWidget {
  const ResultScreen({
    super.key,
    required this.controller,
    required this.result,
  });

  final ClientController controller;
  final TransferResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final send = controller.direction == TransferDirection.phoneToPc;
    final (icon, color, title) = switch (result.outcome) {
      TransferOutcome.completed => (
          Icons.check_circle,
          tokens.success,
          send ? '보내기 완료' : '가져오기 완료',
        ),
      TransferOutcome.partial => (
          Icons.warning_amber_rounded,
          tokens.warning,
          '일부 파일 실패',
        ),
      TransferOutcome.cancelled => (
          Icons.cancel,
          tokens.warning,
          '전송을 취소했습니다',
        ),
      TransferOutcome.failed => (
          Icons.error,
          theme.colorScheme.error,
          '전송이 중단되었습니다',
        ),
    };

    // §4.1: A6 stays until [완료] or [다시 시도] is pressed; back must not pop it.
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('결과'),
          automaticallyImplyLeading: false,
        ),
        body: Padding(
          padding: const EdgeInsets.all(AppTokens.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppTokens.s6),
              Icon(icon, size: 64, color: color),
              const SizedBox(height: AppTokens.s3),
              Text(
                title,
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall?.copyWith(color: color),
              ),
              if (result.code != null) ...[
                const SizedBox(height: AppTokens.s2),
                Text(
                  errorText(
                    result.code!,
                    direction: controller.direction,
                  ),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              if (send &&
                  (result.outcome == TransferOutcome.completed ||
                      result.outcome == TransferOutcome.partial)) ...[
                const SizedBox(height: AppTokens.s1),
                Text(
                  'PC의 받는 위치에 저장했습니다',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: AppTokens.s6),
              KeyValueRow(label: '성공', value: formatCount(result.ok)),
              KeyValueRow(label: '건너뜀', value: formatCount(result.skipped)),
              KeyValueRow(label: '실패', value: formatCount(result.failed)),
              KeyValueRow(label: '총 용량', value: formatBytes(result.totalBytes)),
              KeyValueRow(
                label: '소요 시간',
                value: formatRemaining(result.duration),
              ),
              if (result.failures.isNotEmpty) ...[
                const SizedBox(height: AppTokens.s2),
                Expanded(
                  child: SingleChildScrollView(
                    child: ExpansionTile(
                      title: Text('실패 목록 (${result.failures.length})'),
                      children: [
                        for (final failure in result.failures)
                          ListTile(
                            dense: true,
                            title: Text(failure.path),
                            subtitle: Text(errorText(
                              failure.code,
                              direction: controller.direction,
                            )),
                          ),
                        if (result.failed > result.failures.length)
                          ListTile(
                            dense: true,
                            title: Text(
                              '외 ${formatCount(result.failed - result.failures.length)}개',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ] else
                const Spacer(),
              if (result.outcome == TransferOutcome.partial ||
                  result.outcome == TransferOutcome.failed)
                TextButton(
                  onPressed: () {
                    controller.dismissCrashBanner();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ErrorScreen(),
                      ),
                    );
                  },
                  child: const Text('오류 보기'),
                ),
              SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _retry(context),
                        child: const Text('다시 시도'),
                      ),
                    ),
                    const SizedBox(width: AppTokens.s2),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _done(context),
                        child: const Text('완료'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _done(BuildContext context) {
    if (controller.sessionAlive) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _retry(BuildContext context) async {
    final send = controller.direction == TransferDirection.phoneToPc;
    // §18.6.1: A6 asks the same mobile-data question as [가져오기]/[보내기].
    final bytes = send
        ? controller.sender.shareInfo.bytes
        : (controller.shareInfo?.bytes ?? 0);
    if (!await confirmMobileData(context, controller, bytes)) return;
    if (!context.mounted) return;
    if (send) {
      if (controller.sessionAlive) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => TransferScreen(
              controller: controller,
              send: true,
              startSend: true,
            ),
          ),
        );
      } else {
        // §4.1: A3 뒤로 → A1. Replacing A6 alone would leave the dead A4
        // underneath (it still shows 연결됨), so start over from A1.
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute<void>(
            builder: (_) => ConnectingScreen(
              controller: controller,
              pair: controller.lastPair,
              host: controller.lastHost,
            ),
          ),
          (route) => route.isFirst,
        );
      }
      return;
    }
    if (controller.sessionAlive) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => TransferScreen(controller: controller),
        ),
      );
      return;
    }
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(
        builder: (_) => ConnectingScreen(
          controller: controller,
          pair: controller.lastPair,
          host: controller.lastHost,
        ),
      ),
      (route) => route.isFirst,
    );
  }
}
