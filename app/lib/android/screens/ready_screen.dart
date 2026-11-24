import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/error_text.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/empty_state.dart';
import '../../ui/widgets/info_banner.dart';
import '../../ui/widgets/section_card.dart';
import '../../ui/widgets/status_dot.dart';
import '../client_controller.dart';
import 'connecting_screen.dart';
import 'result_screen.dart';
import 'transfer_screen.dart';

class ReadyScreen extends StatefulWidget {
  const ReadyScreen({super.key, required this.controller});

  final ClientController controller;

  @override
  State<ReadyScreen> createState() => _ReadyScreenState();
}

class _ReadyScreenState extends State<ReadyScreen> {
  bool _navigated = false;
  bool _sendTab = false;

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
    widget.controller.sender.closeOffer();
    await widget.controller.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _import() async {
    if (!await _confirmMobileData(widget.controller.shareInfo?.bytes ?? 0)) {
      return;
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TransferScreen(controller: widget.controller),
      ),
    );
  }

  /// §18.6.1: ask every time a relay session runs on mobile data.
  Future<bool> _confirmMobileData(int bytes) async {
    final controller = widget.controller;
    if (!await controller.usingMobileData()) return true;
    if (!mounted) return false;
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

  Future<void> _send() async {
    final controller = widget.controller;
    if (!await _confirmMobileData(controller.sender.shareInfo.bytes)) {
      return;
    }
    if (!mounted) return;
    final code = await controller.beginSend();
    if (!mounted) return;
    if (code == null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => TransferScreen(controller: controller, send: true),
        ),
      );
      return;
    }
    if (code == FdErrorCode.RECV_NO_RESPONSE) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ResultScreen(
            controller: controller,
            result: TransferResult(
              outcome: TransferOutcome.failed,
              ok: 0,
              skipped: 0,
              failed: 0,
              totalBytes: controller.sender.shareInfo.bytes,
              duration: Duration.zero,
              failures: const [],
              code: code,
            ),
          ),
        ),
      );
      return;
    }
    if (controller.state == ConnState.connected) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(errorText(code))),
      );
    }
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
            // §17.7/§17.11-1: read the gate inside the builder; the outer build
            // does not rerun on controller changes.
            final busy = controller.offerPending ||
                controller.state == ConnState.transferring;
            return Column(
              children: [
                if (controller.route == ConnRoute.relay)
                  Container(
                    height: 28,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppTokens.s4,
                    ),
                    alignment: Alignment.centerLeft,
                    child: Row(
                      children: [
                        Icon(
                          Icons.cloud,
                          size: 14,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: AppTokens.s1),
                        Text(
                          '중계로 연결됨',
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.s4,
                    AppTokens.s2,
                    AppTokens.s4,
                    0,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment<bool>(
                          value: false,
                          label: _segmentLabel(theme, '가져오기'),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          label: _segmentLabel(theme, '보내기'),
                        ),
                      ],
                      selected: {_sendTab},
                      onSelectionChanged: busy
                          ? null
                          : (selection) =>
                              setState(() => _sendTab = selection.first),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.all(AppTokens.s4),
                    children: _sendTab
                        ? _sendBody(secondary)
                        : _importBody(secondary),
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
                        onPressed: _sendTab
                            ? (controller.canSend ? _send : null)
                            : (controller.canImport ? _import : null),
                        child: _sendTab && controller.offerPending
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
                                  Text('보내는 중…'),
                                ],
                              )
                            : Text(_sendTab ? '보내기' : '가져오기'),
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

  /// The segment text is drawn as a RichText so the [가져오기] label stays a
  /// single match for the bottom action button (existing widget tests).
  Widget _segmentLabel(ThemeData theme, String text) => RichText(
        text: TextSpan(
          text: text,
          style: theme.textTheme.labelLarge,
        ),
      );

  List<Widget> _importBody(TextStyle? secondary) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final info = controller.shareInfo;
    final free = controller.freeBytes;
    final files = info?.kind == ShareKind.files;

    return [
      SectionCard(
        title: 'PC 항목',
        icon: files ? Icons.insert_drive_file : Icons.folder,
        child: info == null || info.state != ShareState.ready
            ? Text('PC에서 보낼 폴더를 선택하세요', style: secondary)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    files ? '선택한 파일 ${formatCount(info.files)}개' : info.name ?? '',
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
                    files
                        ? '저장 경로: ${controller.treeLabel ?? ''}'
                        : '저장 경로: ${controller.treeLabel ?? ''}/${info?.name ?? ''}',
                    style: secondary,
                  ),
                  Text(
                    '여유 공간 ${free == null ? '알 수 없음' : formatBytes(free)}',
                    style: secondary,
                  ),
                ],
              ),
      ),
      if (info != null && free != null && info.bytes > 0 && free < info.bytes) ...[
        const SizedBox(height: AppTokens.s4),
        InfoBanner(
          kind: BannerKind.warning,
          message:
              '여유 공간이 부족할 수 있습니다(전체 ${formatBytes(info.bytes)} / 남음 ${formatBytes(free)}). 이미 받은 파일은 건너뜁니다.',
        ),
      ],
    ];
  }

  List<Widget> _sendBody(TextStyle? secondary) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final sender = controller.sender;
    final info = sender.shareInfo;
    final scan = sender.scan;
    final selected = sender.state != ShareState.none;
    final files = sender.kind == ShareKind.files;
    final pickEnabled = controller.canPickSend;

    final pickers = Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        selected
            ? TextButton(
                onPressed: pickEnabled ? controller.pickSendFolder : null,
                child: const Text('폴더 선택'),
              )
            : FilledButton(
                onPressed: pickEnabled ? controller.pickSendFolder : null,
                child: const Text('폴더 선택'),
              ),
        const SizedBox(width: AppTokens.s2),
        selected
            ? TextButton(
                onPressed: pickEnabled ? controller.pickSendFiles : null,
                child: const Text('파일 선택'),
              )
            : OutlinedButton(
                onPressed: pickEnabled ? controller.pickSendFiles : null,
                child: const Text('파일 선택'),
              ),
      ],
    );

    final Widget items;
    if (!selected) {
      items = Column(
        children: [
          const EmptyState(
            icon: Icons.upload,
            title: 'PC로 보낼 폴더나 파일을 선택하세요',
          ),
          pickers,
        ],
      );
    } else {
      items = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                files ? Icons.insert_drive_file : Icons.folder,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppTokens.s2),
              Expanded(
                child: Text(
                  files
                      ? '선택한 파일 ${formatCount(scan?.files ?? 0)}개'
                      : info.name ?? '',
                  style: theme.textTheme.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.s1),
          if (sender.state == ShareState.scanning)
            Row(
              children: [
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: AppTokens.s2),
                Text('계산 중…', style: secondary),
              ],
            )
          else if (sender.state == ShareState.error)
            const InfoBanner(
              kind: BannerKind.error,
              message: '항목을 읽을 수 없습니다. 다시 선택하세요.',
            )
          else if (scan != null) ...[
            Text(
              '파일 ${formatCount(scan.files)}개 · ${formatBytes(scan.bytes)}'
              '${files ? '' : ' · 폴더 ${formatCount(scan.dirs)}개'}'
              '${scan.excluded > 0 ? ' · 제외 ${formatCount(scan.excluded)}개' : ''}',
              style: secondary,
            ),
          ],
          const SizedBox(height: AppTokens.s2),
          pickers,
        ],
      );
    }

    return [
      SectionCard(title: '보낼 항목', icon: Icons.upload_file, child: items),
      const SizedBox(height: AppTokens.s4),
      SectionCard(
        title: '받는 곳',
        icon: Icons.computer,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${controller.hostName ?? 'PC'}의 받는 위치',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: AppTokens.s1),
            Text('PC 화면에서 위치를 확인하고 바꿀 수 있습니다.', style: secondary),
          ],
        ),
      ),
    ];
  }
}
