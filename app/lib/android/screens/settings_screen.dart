import 'dart:async';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme.dart';
import '../../ui/widgets/section_card.dart';
import '../client_controller.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key, required this.controller});

  final ClientController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('설정')),
      body: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(AppTokens.s4),
          children: [
            SectionCard(
              title: '같은 이름의 파일이 있을 때',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '내용이 같은 파일은 항상 건너뜁니다.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: AppTokens.s2),
                  RadioGroup<ConflictPolicy>(
                    groupValue: controller.conflictPolicy,
                    onChanged: (value) => _select(context, value),
                    child: const Column(
                      children: [
                        RadioListTile<ConflictPolicy>(
                          value: ConflictPolicy.copy,
                          title: Text('같은 이름 사본 저장'),
                          subtitle: Text("기존 파일을 유지하고 '이름 (1)'로 저장합니다"),
                        ),
                        RadioListTile<ConflictPolicy>(
                          value: ConflictPolicy.overwrite,
                          title: Text('같은 이름 덮어쓰기'),
                          subtitle: Text('기존 파일을 새 파일로 교체합니다. 되돌릴 수 없습니다'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (kDebugMode) ...[
              const SizedBox(height: AppTokens.s4),
              const SectionCard(
                title: '개발자',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OutlinedButton(
                      onPressed: _throwDartError,
                      child: Text('Dart 오류 발생'),
                    ),
                    SizedBox(height: AppTokens.s2),
                    OutlinedButton(
                      onPressed: _throwNativeCrash,
                      child: Text('네이티브 크래시 발생'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static void _throwDartError() {
    unawaited(Future<void>.error(StateError('FD test error')));
  }

  static Future<void> _throwNativeCrash() async {
    try {
      await const MethodChannel('fd/debug').invokeMethod<void>('crash');
    } catch (_) {
      // release 빌드에는 채널이 없다.
    }
  }

  Future<void> _select(BuildContext context, ConflictPolicy? value) async {
    if (value == null || value == controller.conflictPolicy) return;
    if (value == ConflictPolicy.overwrite) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('덮어쓰기 사용'),
          content: const Text('덮어쓰기를 사용할까요? 기존 파일은 복구할 수 없습니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('사용'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await controller.setConflictPolicy(value);
  }
}
