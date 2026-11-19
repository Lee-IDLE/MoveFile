import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme.dart';
import '../../ui/widgets/info_banner.dart';
import '../../ui/widgets/section_card.dart';
import '../../ui/widgets/status_dot.dart';
import '../client_controller.dart';
import 'connecting_screen.dart';
import 'transfer_screen.dart';

class ReadyScreen extends StatefulWidget {
  const ReadyScreen({super.key, required this.controller});

  final ClientController controller;

  @override
  State<ReadyScreen> createState() => _ReadyScreenState();
}

class _ReadyScreenState extends State<ReadyScreen> {
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.refreshFreeSpace();
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted || _navigated) return;
    if (widget.controller.state == ConnState.failed) {
      // A5/A6 may be on top; pushReplacement replaces the top route, so leaving
      // from here would wipe the result screen (§4.1).
      if (ModalRoute.of(context)?.isCurrent != true) return;
      _navigated = true;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ConnectingScreen(
            controller: widget.controller,
            pair: widget.controller.lastPair,
            host: widget.controller.lastHost,
            autoStart: false,
          ),
        ),
      );
    }
  }

  Future<void> _leave() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('연결 끊기'),
        content: const Text('PC와 연결을 끊을까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('끊기'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await widget.controller.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(controller.hostName ?? 'PC'),
          actions: const [
            Padding(
              padding: EdgeInsets.only(right: AppTokens.s4),
              child: Center(
                child: StatusLabel(kind: StatusKind.connected, text: '연결됨'),
              ),
            ),
          ],
        ),
        body: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final info = controller.shareInfo;
            final free = controller.freeBytes;
            return Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(AppTokens.s4),
                    children: [
                      SectionCard(
                        title: 'PC 폴더',
                        icon: Icons.folder,
                        child: info == null || info.state != ShareState.ready
                            ? Text('PC에서 보낼 폴더를 선택하세요', style: secondary)
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    info.name ?? '',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: AppTokens.s1),
                                  Text(
                                    '파일 ${formatCount(info.files)}개 · ${formatBytes(info.bytes)}',
                                    style: secondary,
                                  ),
                                ],
                              ),
                      ),
                      const SizedBox(height: AppTokens.s4),
                      SectionCard(
                        title: '저장 위치',
                        icon: Icons.folder_open,
                        trailing: controller.treeUri == null
                            ? null
                            : TextButton(
                                onPressed: controller.pickStorage,
                                child: const Text('변경'),
                              ),
                        child: controller.treeUri == null
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('저장 위치를 선택하세요', style: secondary),
                                  const SizedBox(height: AppTokens.s2),
                                  OutlinedButton(
                                    onPressed: controller.pickStorage,
                                    child: const Text('저장 위치 선택'),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    controller.treeLabel ?? '',
                                    style: theme.textTheme.titleMedium,
                                  ),
                                  const SizedBox(height: AppTokens.s1),
                                  Text(
                                    '저장 경로: ${controller.treeLabel ?? ''}/${info?.name ?? ''}',
                                    style: secondary,
                                  ),
                                  Text(
                                    '여유 공간 ${free == null ? '알 수 없음' : formatBytes(free)}',
                                    style: secondary,
                                  ),
                                ],
                              ),
                      ),
                      if (info != null &&
                          free != null &&
                          info.bytes > 0 &&
                          free < info.bytes) ...[
                        const SizedBox(height: AppTokens.s4),
                        InfoBanner(
                          kind: BannerKind.warning,
                          message:
                              '여유 공간이 부족할 수 있습니다(전체 ${formatBytes(info.bytes)} / 남음 ${formatBytes(free)}). 이미 받은 파일은 건너뜁니다.',
                        ),
                      ],
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.s4),
                    child: SizedBox(
                      width: double.infinity,
                      height: AppTokens.minTouchTarget,
                      child: FilledButton(
                        onPressed: controller.canImport
                            ? () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      TransferScreen(controller: controller),
                                ),
                              )
                            : null,
                        child: const Text('가져오기'),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
