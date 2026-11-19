import 'dart:async';

import 'package:fd_core/fd_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../common/screens/error_screen.dart';
import '../common/trusted_store.dart';
import '../ui/error_text.dart';
import '../ui/theme.dart';
import '../ui/widgets/empty_state.dart';
import '../ui/widgets/info_banner.dart';
import '../ui/widgets/section_card.dart';
import '../ui/widgets/status_dot.dart';
import '../ui/widgets/transfer_progress_view.dart';
import 'server_controller.dart';

const String kAppVersion = '0.1.0';

class WindowsMainScreen extends StatefulWidget {
  const WindowsMainScreen({super.key, required this.controller});

  final ServerController controller;

  @override
  State<WindowsMainScreen> createState() => _WindowsMainScreenState();
}

class _WindowsMainScreenState extends State<WindowsMainScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_keepFrames);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_keepFrames);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// §16.4: a minimized window puts the framework in `hidden`, which disables
  /// scheduled frames. The Dart isolate keeps running (timers, server), so W1
  /// froze on screen while the state moved on. Force a frame per change.
  void _keepFrames() {
    final binding = SchedulerBinding.instance;
    if (!binding.framesEnabled) {
      binding.scheduleForcedFrame();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    FdLog.info('ui', 'ui_lifecycle', {'state': state.name});
    if (state == AppLifecycleState.resumed) {
      SchedulerBinding.instance.scheduleForcedFrame();
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              _TopBar(controller: controller),
              if (controller.crashBannerVisible)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.s6,
                    vertical: AppTokens.s2,
                  ),
                  child: InfoBanner(
                    kind: BannerKind.warning,
                    message: '지난번에 앱이 비정상 종료되었습니다.',
                    actionLabel: '오류 보기',
                    onAction: () {
                      controller.dismissCrashBanner();
                      _openError(context);
                    },
                    secondaryLabel: '닫기',
                    onSecondary: controller.dismissCrashBanner,
                  ),
                ),
              if (controller.firewallBannerVisible)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.s6,
                    vertical: AppTokens.s2,
                  ),
                  child: InfoBanner(
                    message: "Windows 방화벽 창이 뜨면 '개인 네트워크'를 허용하세요. 휴대폰에서 연결되지 않으면 방화벽 설정을 확인하세요.",
                    actionLabel: '닫기',
                    onAction: controller.dismissFirewallBanner,
                  ),
                ),
              if (controller.bannerCode != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.s6,
                    vertical: AppTokens.s2,
                  ),
                  child: InfoBanner(
                    message: errorText(controller.bannerCode!),
                    kind: BannerKind.error,
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.s6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: AppTokens.windowLeftColumn,
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              _ConnectionCard(controller: controller),
                              const SizedBox(height: AppTokens.s4),
                              _TrustedCard(controller: controller),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: AppTokens.s6),
                      Expanded(
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              _FolderCard(controller: controller),
                              const SizedBox(height: AppTokens.s4),
                              _TransferCard(controller: controller),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openError(BuildContext context) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const ErrorScreen()));
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Design §3/§5: the top bar names the connection state (⑫: back to
    // "대기 중" within 2 s of a loss); the card shows the transfer result.
    final (kind, label) = switch (controller.state) {
      ServerState.starting => (StatusKind.idle, '대기 중'),
      ServerState.listening => (StatusKind.idle, '대기 중'),
      ServerState.connected => (
        StatusKind.connected,
        '연결됨: ${controller.connectedName ?? ''}',
      ),
      ServerState.transferring => (StatusKind.connected, '전송 중'),
      ServerState.error => (StatusKind.lost, '오류'),
    };

    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: AppTokens.s6),
      child: Row(
        children: [
          Text('FolderDownload', style: theme.textTheme.titleLarge),
          const Spacer(),
          StatusLabel(kind: kind, text: label),
          const SizedBox(width: AppTokens.s4),
          TextButton(
            onPressed: () {
              controller.dismissCrashBanner();
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ErrorScreen()),
              );
            },
            child: const Text('오류 보기'),
          ),
          TextButton.icon(
            onPressed: controller.openLogFolder,
            icon: const Icon(Icons.folder_open, size: 18),
            label: const Text('로그'),
          ),
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'debug_error') {
                unawaited(Future<void>.error(StateError('FD test error')));
                return;
              }
              if (value == 'info') {
                showAboutDialog(
                  context: context,
                  applicationName: 'FolderDownload',
                  applicationVersion: kAppVersion,
                  children: [
                    Text('이 기기 ID: ${controller.deviceId.substring(0, 8)}'),
                  ],
                );
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'info', child: Text('정보')),
              if (kDebugMode)
                const PopupMenuItem(
                  value: 'debug_error',
                  child: Text('Dart 오류 발생'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final Widget body;

    if (controller.bindError != null) {
      body = InfoBanner(
        message: errorText(controller.bindError!),
        kind: BannerKind.error,
      );
    } else if (controller.netNoLan) {
      body = Text(
        errorText(FdErrorCode.NET_NO_LAN),
        style: theme.textTheme.bodyMedium,
        textAlign: TextAlign.center,
      );
    } else if (controller.pairUri != null) {
      final remaining = controller.tokenRemaining;
      final countdown =
          '${remaining.inMinutes}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')} 후 새로고침';
      body = Column(
        children: [
          Container(
            color: Colors.white,
            padding: const EdgeInsets.all(AppTokens.s4),
            child: QrImageView(
              data: controller.pairUri!.encode(),
              version: QrVersions.auto,
              errorCorrectionLevel: QrErrorCorrectLevel.M,
              size: 240,
              backgroundColor: Colors.white,
            ),
          ),
          const SizedBox(height: AppTokens.s3),
          Text('Android 앱에서 스캔하세요', style: theme.textTheme.bodyMedium),
          const SizedBox(height: AppTokens.s1),
          Text(countdown, style: secondary),
          Text(
            '${controller.hosts.isEmpty ? '' : controller.hosts.first}:${controller.port}',
            style: secondary,
          ),
        ],
      );
    } else {
      body = Text('QR을 준비하는 중…', style: secondary);
    }

    return SectionCard(
      title: '휴대폰 연결',
      icon: Icons.qr_code_2,
      child: Center(child: body),
    );
  }
}

class _TrustedCard extends StatelessWidget {
  const _TrustedCard({required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final devices = controller.trusted.devices;

    return SectionCard(
      title: '신뢰 기기',
      icon: Icons.devices,
      child: devices.isEmpty
          ? Text(
              '연결한 기기가 없습니다',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          : Column(
              children: [
                for (final device in devices)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppTokens.s1),
                    child: Row(
                      children: [
                        StatusDot(
                          kind: controller.connectedDeviceId == device.deviceId
                              ? StatusKind.connected
                              : StatusKind.idle,
                        ),
                        const SizedBox(width: AppTokens.s2),
                        Expanded(
                          child: Text(
                            controller.connectedDeviceId == device.deviceId
                                ? '${device.name} 연결됨'
                                : device.name,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        TextButton(
                          onPressed: () => _confirmRevoke(context, device),
                          child: const Text('해제'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Future<void> _confirmRevoke(
    BuildContext context,
    TrustedDevice device,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('신뢰 해제'),
        content: Text('${device.name}의 연결을 해제할까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('해제'),
          ),
        ],
      ),
    );
    if (confirmed == true) await controller.revokeDevice(device.deviceId);
  }
}

class _FolderCard extends StatelessWidget {
  const _FolderCard({required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final path = controller.settings.lastSharePath;
    final scan = controller.sender.scan;
    final scanning = controller.sender.state == ShareState.scanning;

    final Widget body;
    if (path == null) {
      body = EmptyState(
        icon: Icons.folder_outlined,
        title: '보낼 폴더를 선택하세요',
        actionLabel: '폴더 선택',
        onAction: () => _pickFolder(context),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(path, style: theme.textTheme.bodyMedium),
          const SizedBox(height: AppTokens.s1),
          if (scanning)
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
          else if (scan != null)
            Text(
              '파일 ${formatCount(scan.files)}개 · ${formatBytes(scan.bytes)} · 폴더 ${formatCount(scan.dirs)}개',
              style: secondary,
            ),
        ],
      );
    }

    return SectionCard(
      title: '보낼 폴더',
      icon: Icons.folder,
      trailing: path == null
          ? null
          : TextButton(
              onPressed: controller.canChangeFolder
                  ? () => _pickFolder(context)
                  : null,
              child: const Text('변경'),
            ),
      child: body,
    );
  }

  Future<void> _pickFolder(BuildContext context) async {
    final uri = await FilePicker.pickDirectory(dialogTitle: '보낼 폴더 선택');
    if (uri == null) return;
    await controller.selectFolder(uri.toFilePath());
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final tokens = context.tokens;

    Widget body;
    if (controller.state == ServerState.transferring) {
      final progress = controller.progress;
      body = progress == null
          ? Text('전송 준비 중…', style: secondary)
          : TransferProgressView(progress: progress);
    } else if (controller.lastResult != null) {
      final result = controller.lastResult!;
      final color = result.outcome == TransferOutcome.completed
          ? tokens.success
          : result.outcome == TransferOutcome.partial
          ? tokens.warning
          : theme.colorScheme.error;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            controller.lastResultNote ??
                switch (result.outcome) {
                  TransferOutcome.completed => '전송 완료',
                  TransferOutcome.partial => '일부 파일 실패',
                  TransferOutcome.cancelled => '전송 취소됨',
                  TransferOutcome.failed => '전송 실패',
                },
            style: theme.textTheme.titleMedium?.copyWith(color: color),
          ),
          const SizedBox(height: AppTokens.s1),
          Text(
            '성공 ${formatCount(result.ok)} · 건너뜀 ${formatCount(result.skipped)} · 실패 ${formatCount(result.failed)}',
            style: secondary,
          ),
          if (result.code != null) ...[
            const SizedBox(height: AppTokens.s2),
            InfoBanner(
              message: errorText(result.code!),
              kind: BannerKind.error,
            ),
          ],
        ],
      );
    } else {
      body = Text("휴대폰에서 '가져오기'를 누르면 전송이 시작됩니다", style: secondary);
    }

    return SectionCard(title: '전송', icon: Icons.swap_vert, child: body);
  }
}
