import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../client_controller.dart';

/// §18.6.1: ask every time a relay session runs on mobile data.
Future<bool> confirmMobileData(
  BuildContext context,
  ClientController controller,
  int bytes,
) async {
  if (!await controller.usingMobileData()) return true;
  if (!context.mounted) return false;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('모바일 데이터 사용'),
      content: Text(
        '모바일 데이터로 약 ${formatBytes(bytes)}를 주고받습니다. '
        '통신 요금이 발생할 수 있습니다. 계속할까요?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('취소'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('계속'),
        ),
      ],
    ),
  );
  FdLog.info('ui', 'mobile_data_confirm', {
    'result': confirmed == true ? 'continue' : 'cancel',
  });
  return confirmed == true;
}
