import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../common/screens/error_screen.dart';
import '../../common/trusted_store.dart';
import '../../ui/theme.dart';
import '../../ui/widgets/empty_state.dart';
import '../../ui/widgets/info_banner.dart';
import '../client_controller.dart';
import 'connecting_screen.dart';
import 'scan_screen.dart';
import 'settings_screen.dart';

const String kAppVersion = '0.1.0';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.controller});

  final ClientController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller.trusted, controller]),
      builder: (context, _) {
        final hosts = controller.trusted.hosts;
        return Scaffold(
          appBar: AppBar(
            title: const Text('FolderDownload'),
            actions: [
              PopupMenuButton<String>(
                onSelected: (value) => switch (value) {
                  'settings' => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SettingsScreen(controller: controller),
                      ),
                    ),
                  'error' => _openError(context),
                  _ => _showInfo(context),
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'settings', child: Text('설정')),
                  PopupMenuItem(value: 'error', child: Text('오류 보기')),
                  PopupMenuItem(value: 'info', child: Text('정보')),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              if (controller.crashBannerVisible)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.s4,
                    AppTokens.s2,
                    AppTokens.s4,
                    0,
                  ),
                  child: InfoBanner(
                    kind: BannerKind.warning,
                    message: '지난번에 앱이 비정상 종료되었습니다.',
                    actionLabel: '오류 보기',
                    onAction: () => _openError(context),
                    secondaryLabel: '닫기',
                    onSecondary: controller.dismissCrashBanner,
                  ),
                ),
              Expanded(
                child: hosts.isEmpty
                    ? Center(
                        child: EmptyState(
                          icon: Icons.computer,
                          title: 'PC와 연결하세요',
                          description: 'PC에서 FolderDownload를 실행한 뒤 QR을 스캔하세요',
                          actionLabel: 'QR 스캔',
                          onAction: () => _scan(context),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(AppTokens.s4),
                        itemCount: hosts.length,
                        separatorBuilder: (_, _) =>
                            const SizedBox(height: AppTokens.s2),
                        itemBuilder: (context, index) {
                          final host = hosts[index];
                          return Card(
                            margin: EdgeInsets.zero,
                            child: ListTile(
                              leading: const Icon(Icons.computer),
                              title: Text(host.name),
                              subtitle:
                                  Text('마지막 연결 ${_lastSeen(host.lastSeenAt)}'),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => ConnectingScreen(
                                    controller: controller,
                                    host: host,
                                  ),
                                ),
                              ),
                              onLongPress: () => _confirmRevoke(context, host),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
          floatingActionButton: hosts.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _scan(context),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('QR 스캔'),
                ),
        );
      },
    );
  }

  void _openError(BuildContext context) {
    controller.dismissCrashBanner();
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ErrorScreen()),
    );
  }

  Future<void> _scan(BuildContext context) async {
    final pair = await Navigator.of(context).push<PairUri>(
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
    if (pair == null || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ConnectingScreen(controller: controller, pair: pair),
      ),
    );
  }

  Future<void> _confirmRevoke(BuildContext context, TrustedHost host) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('신뢰 해제'),
        content: Text('${host.name}의 연결 정보를 삭제할까요?'),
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
    if (confirmed == true) await controller.revokeHost(host.deviceId);
  }

  void _showInfo(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('정보'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('버전 $kAppVersion'),
            const SizedBox(height: AppTokens.s2),
            Text('이 기기 ID: ${controller.deviceId.padRight(8).substring(0, 8)}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('닫기'),
          ),
        ],
      ),
    );
  }

  String _lastSeen(String iso) {
    final time = DateTime.tryParse(iso)?.toLocal();
    if (time == null) return '-';
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '방금 전';
    if (diff.inHours < 1) return '${diff.inMinutes}분 전';
    if (diff.inDays < 1) return '${diff.inHours}시간 전';
    return '${time.month}월 ${time.day}일';
  }
}
