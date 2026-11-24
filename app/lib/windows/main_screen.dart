import 'dart:async';

import 'package:fd_core/fd_core.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../common/screens/error_screen.dart';
import '../common/trusted_store.dart';
import '../ui/error_text.dart';
import '../ui/theme.dart';
import '../ui/widgets/empty_state.dart';
import '../ui/widgets/info_banner.dart';
import '../ui/widgets/route_badge.dart';
import '../ui/widgets/section_card.dart';
import '../ui/widgets/status_dot.dart';
import '../ui/widgets/transfer_progress_view.dart';
import 'pair_approval_dialog.dart';
import 'relay_hub.dart';
import 'server_controller.dart';

const String kAppVersion = '0.1.0';

/// §18.5.4-2: bring W2 forward and flash the taskbar (Win32 in the runner).
Future<void> _alertWindow() async {
  try {
    await const MethodChannel('fd/window').invokeMethod<void>('alert');
  } catch (_) {}
}

class WindowsMainScreen extends StatefulWidget {
  const WindowsMainScreen({super.key, required this.controller});

  final ServerController controller;

  @override
  State<WindowsMainScreen> createState() => _WindowsMainScreenState();
}

class _WindowsMainScreenState extends State<WindowsMainScreen>
    with WidgetsBindingObserver {
  bool _approvalOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_keepFrames);
    widget.controller.addListener(_onApprovalChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onApprovalChanged);
    widget.controller.removeListener(_keepFrames);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// §18.5.4: W2 is driven by the controller so tests can inject a decision.
  void _onApprovalChanged() {
    final request = widget.controller.pendingApproval;
    if (request == null || _approvalOpen) return;
    _approvalOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) {
        _approvalOpen = false;
        return;
      }
      unawaited(_alertWindow());
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PairApprovalDialog(
          controller: widget.controller,
          request: request,
        ),
      );
      _approvalOpen = false;
    });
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
              if (controller.versionBannerVisible)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppTokens.s6,
                    vertical: AppTokens.s2,
                  ),
                  child: InfoBanner(
                    kind: BannerKind.warning,
                    message:
                        '앱 버전이 맞지 않는 휴대폰이 연결을 시도했습니다. 휴대폰의 앱을 최신 버전으로 업데이트하세요.',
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
                              _SendItemsCard(controller: controller),
                              const SizedBox(height: AppTokens.s4),
                              _ReceiveCard(controller: controller),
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
          if ((controller.state == ServerState.connected ||
                  controller.state == ServerState.transferring) &&
              controller.sessionRoute != null) ...[
            const SizedBox(width: AppTokens.s2),
            RouteBadge(route: controller.sessionRoute!),
          ],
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
      final approving = controller.pendingApproval != null;
      final pair = controller.pairLink;
      final pairUnavailable = pair != null &&
          (pair.state == RoomLinkState.quota ||
              (pair.state == RoomLinkState.offline &&
                  DateTime.now().difference(pair.stateSince) >
                      const Duration(seconds: 10)));
      body = Column(
        children: [
          Opacity(
            opacity: approving ? 0.3 : 1,
            child: Container(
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
          ),
          const SizedBox(height: AppTokens.s3),
          Text('Android 앱에서 스캔하세요', style: theme.textTheme.bodyMedium),
          const SizedBox(height: AppTokens.s1),
          Text(
            approving ? '연결 요청을 확인하는 중입니다' : countdown,
            style: secondary,
          ),
          if (controller.relayOn)
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.s1),
              child: pairUnavailable
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.cloud_off,
                          size: 14,
                          color: context.tokens.warning,
                        ),
                        const SizedBox(width: AppTokens.s1),
                        Text('같은 WiFi에서만 스캔할 수 있습니다', style: secondary),
                      ],
                    )
                  : Text('다른 네트워크에서도 스캔할 수 있습니다', style: secondary),
            ),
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
                for (final device in devices) _deviceRow(context, device),
              ],
            ),
    );
  }

  /// §18.16-2: first matching line from the top wins.
  Widget _deviceRow(BuildContext context, TrustedDevice device) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final connected =
        controller.connectedDeviceId == device.deviceId &&
        controller.sessionRoute != null;
    final link = controller.roomLinkFor(device.deviceId);
    var kind = StatusKind.idle;
    String? subtitle;

    if (connected) {
      kind = StatusKind.connected;
      subtitle = controller.sessionRoute == ConnRoute.relay
          ? '연결됨 · 중계'
          : '연결됨 · 직접';
    } else if (link != null) {
      final age = DateTime.now().difference(link.stateSince);
      switch (link.state) {
        case RoomLinkState.quota:
          kind = StatusKind.lost;
          subtitle = '원격 대기 안 됨 · 오늘 중계 사용량을 모두 썼습니다';
        case RoomLinkState.offline:
          if (link.rateLimited) {
            kind = StatusKind.connecting;
            subtitle = '원격 대기 준비 중…';
          } else if (age > const Duration(seconds: 10)) {
            kind = StatusKind.lost;
            subtitle = '원격 대기 안 됨 · 인터넷 연결을 확인하세요';
          } else {
            kind = StatusKind.connecting;
            subtitle = '원격 대기 준비 중…';
          }
        case RoomLinkState.waiting:
        case RoomLinkState.inSession:
          subtitle = '원격 대기 중';
        case RoomLinkState.connecting:
          kind = StatusKind.connecting;
          subtitle = '원격 대기 준비 중…';
      }
    } else if (controller.connectedDeviceId == device.deviceId) {
      kind = StatusKind.connected;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppTokens.s1),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: AppTokens.s2),
            child: StatusDot(kind: kind),
          ),
          const SizedBox(width: AppTokens.s2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(device.name, overflow: TextOverflow.ellipsis),
                if (subtitle != null) Text(subtitle, style: secondary),
              ],
            ),
          ),
          TextButton(
            onPressed: () => _confirmRevoke(context, device),
            child: const Text('해제'),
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

class _SendItemsCard extends StatelessWidget {
  const _SendItemsCard({required this.controller});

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
    final selected = controller.sender.state != ShareState.none;
    final files = controller.sender.kind == ShareKind.files;

    final pickers = Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        selected
            ? TextButton(
                onPressed: controller.canChangeFolder
                    ? () => _pickFolder(context)
                    : null,
                child: const Text('폴더 선택'),
              )
            : FilledButton(
                onPressed: controller.canChangeFolder
                    ? () => _pickFolder(context)
                    : null,
                child: const Text('폴더 선택'),
              ),
        const SizedBox(width: AppTokens.s2),
        selected
            ? TextButton(
                onPressed: controller.canChangeFolder
                    ? () => _pickFiles(context)
                    : null,
                child: const Text('파일 선택'),
              )
            : OutlinedButton(
                onPressed: controller.canChangeFolder
                    ? () => _pickFiles(context)
                    : null,
                child: const Text('파일 선택'),
              ),
      ],
    );

    final Widget body;
    if (!selected) {
      body = Column(
        children: [
          EmptyState(
            icon: Icons.folder_outlined,
            title: '보낼 폴더나 파일을 선택하세요',
          ),
          pickers,
        ],
      );
    } else {
      final names = scan == null
          ? const <String>[]
          : [for (final entry in scan.entries.take(3)) entry.p];
      final excluded = scan?.excluded ?? 0;
      body = Column(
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
                  files ? '선택한 파일 ${formatCount(scan?.files ?? 0)}개' : path ?? '',
                  style: theme.textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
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
              files
                  ? '파일 ${formatCount(scan.files)}개 · ${formatBytes(scan.bytes)}'
                      '${excluded > 0 ? ' · 제외 ${formatCount(excluded)}개' : ''}'
                  : '파일 ${formatCount(scan.files)}개 · ${formatBytes(scan.bytes)} · '
                      '폴더 ${formatCount(scan.dirs)}개'
                      '${excluded > 0 ? ' · 제외 ${formatCount(excluded)}개' : ''}',
              style: secondary,
            ),
          if (files && names.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s1),
            Text(
              names.join(', ') +
                  ((scan?.files ?? 0) > names.length
                      ? ' 외 ${formatCount((scan?.files ?? 0) - names.length)}개'
                      : ''),
              style: secondary,
            ),
          ],
          if (controller.sender.state == ShareState.error) ...[
            const SizedBox(height: AppTokens.s2),
            const InfoBanner(
              kind: BannerKind.error,
              message: '보낼 파일을 읽을 수 없습니다. 다시 선택하세요.',
            ),
          ],
          const SizedBox(height: AppTokens.s2),
          pickers,
        ],
      );
    }

    return SectionCard(
      title: '보낼 항목',
      icon: Icons.upload_file,
      child: body,
    );
  }

  Future<void> _pickFolder(BuildContext context) async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: '보낼 폴더 선택',
      windowsOptions: const WindowsOptions(lockParentWindow: true),
    );
    if (uri == null) return;
    await controller.selectFolder(uri.toFilePath());
  }

  Future<void> _pickFiles(BuildContext context) async {
    final picked = await FilePicker.pickFiles(
      dialogTitle: '보낼 파일 선택',
      windowsOptions: const WindowsOptions(lockParentWindow: true),
    );
    final paths = [
      for (final file in picked)
        if (file.path != null) file.path!,
    ];
    await controller.selectFiles(paths);
  }
}

class _ReceiveCard extends StatelessWidget {
  const _ReceiveCard({required this.controller});

  final ServerController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return SectionCard(
      title: '받는 위치',
      icon: Icons.download,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            controller.receiveDir,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: AppTokens.s1),
          Text('휴대폰에서 보낸 항목이 여기에 저장됩니다', style: secondary),
          if (controller.receiveDirError != null) ...[
            const SizedBox(height: AppTokens.s2),
            InfoBanner(
              kind: BannerKind.error,
              message: controller.receiveDirError!,
            ),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: controller.openReceiveDir,
                child: const Text('열기'),
              ),
              TextButton(
                onPressed: controller.canChangeReceiveDir
                    ? () => _pickReceiveDir(context)
                    : null,
                child: const Text('변경'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _pickReceiveDir(BuildContext context) async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: '받는 위치 선택',
      windowsOptions: const WindowsOptions(lockParentWindow: true),
    );
    if (uri == null) return;
    await controller.setReceiveDir(uri.toFilePath());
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
      final direction = controller.direction;
      final color = result.outcome == TransferOutcome.completed
          ? tokens.success
          : result.outcome == TransferOutcome.partial
          ? tokens.warning
          : theme.colorScheme.error;
      final shown = result.failures.take(50).toList();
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
              message: errorText(result.code!, direction: direction),
              kind: BannerKind.error,
            ),
          ],
          if (shown.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s2),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('실패 목록 (${result.failures.length})'),
              children: [
                for (final failure in shown)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(failure.path),
                    subtitle: Text(
                      errorText(failure.code, direction: direction),
                    ),
                  ),
                if (result.failed > shown.length)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '외 ${formatCount(result.failed - shown.length)}개',
                    ),
                  ),
              ],
            ),
          ],
          if (direction == TransferDirection.phoneToPc)
            TextButton(
              onPressed: controller.openReceiveDir,
              child: const Text('받는 위치 열기'),
            ),
        ],
      );
    } else {
      body = Text(
        "휴대폰에서 '가져오기'나 '보내기'를 누르면 전송이 시작됩니다",
        style: secondary,
      );
    }

    return SectionCard(
      title: '전송',
      icon: Icons.swap_vert,
      trailing: controller.state == ServerState.transferring &&
              controller.direction != null
          ? _DirectionBadge(direction: controller.direction!)
          : null,
      child: body,
    );
  }
}

class _DirectionBadge extends StatelessWidget {
  const _DirectionBadge({required this.direction});

  final TransferDirection direction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.s2,
        vertical: AppTokens.s1,
      ),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(AppTokens.radiusInner),
      ),
      child: Text(
        direction == TransferDirection.pcToPhone ? 'PC → 휴대폰' : '휴대폰 → PC',
        style: theme.textTheme.bodySmall?.copyWith(fontSize: 12),
      ),
    );
  }
}
