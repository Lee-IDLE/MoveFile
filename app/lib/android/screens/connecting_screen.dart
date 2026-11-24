import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/error_text.dart';
import '../../ui/theme.dart';
import '../../common/screens/error_screen.dart';
import '../../common/trusted_store.dart';
import '../../ui/widgets/info_banner.dart';
import '../client_controller.dart';
import 'ready_screen.dart';
import 'scan_screen.dart';

class ConnectingScreen extends StatefulWidget {
  const ConnectingScreen({
    super.key,
    required this.controller,
    this.pair,
    this.host,
    this.autoStart = true,
  });

  final ClientController controller;
  final PairUri? pair;
  final TrustedHost? host;
  final bool autoStart;

  @override
  State<ConnectingScreen> createState() => _ConnectingScreenState();
}

class _ConnectingScreenState extends State<ConnectingScreen> {
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChanged);
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (!mounted || _navigated) return;
    if (widget.controller.state == ConnState.connected) {
      _navigated = true;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => ReadyScreen(controller: widget.controller),
        ),
      );
    }
  }

  Future<void> _connect() async {
    final controller = widget.controller;
    if (widget.pair != null) {
      await controller.connectPair(widget.pair!);
    } else if (widget.host != null) {
      await controller.connectHost(widget.host!);
    }
  }

  Future<void> _rescan() async {
    final pair = await Navigator.of(context).push<PairUri>(
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
    if (pair == null || !mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ConnectingScreen(controller: widget.controller, pair: pair),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && controller.state == ConnState.connecting) {
          controller.disconnect();
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('연결')),
        body: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            if (controller.state == ConnState.failed) {
              return Padding(
                padding: const EdgeInsets.all(AppTokens.s4),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    InfoBanner(
                      message: errorText(controller.failure ?? FdErrorCode.INTERNAL),
                      kind: BannerKind.error,
                    ),
                    const SizedBox(height: AppTokens.s6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _rescan,
                            child: const Text('QR 다시 스캔'),
                          ),
                        ),
                        const SizedBox(width: AppTokens.s2),
                        Expanded(
                          child: FilledButton(
                            onPressed: _connect,
                            child: const Text('다시 시도'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.s2),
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
                  ],
                ),
              );
            }

            final target = controller.lastPair?.hosts.firstOrNull ??
                (controller.lastHost?.hosts.firstOrNull) ??
                '';
            final theme = Theme.of(context);
            final secondary = theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            );
            final approval = controller.stage == ConnectStage.approval;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppTokens.s4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!approval) ...[
                      const CircularProgressIndicator(),
                      const SizedBox(height: AppTokens.s4),
                    ],
                    Text(
                      approval
                          ? 'PC 화면에서 [허용]을 눌러 주세요'
                          : controller.stage == ConnectStage.relay
                              ? '중계 서버로 연결하는 중…'
                              : 'PC에 연결하는 중…${target.isEmpty ? '' : ' ($target)'}',
                    ),
                    if (approval) ...[
                      const SizedBox(height: AppTokens.s4),
                      Text('확인 코드', style: secondary),
                      const SizedBox(height: AppTokens.s1),
                      Text(
                        controller.approvalCode ?? '----',
                        style: tabularFigures(theme.textTheme.headlineSmall!),
                      ),
                      const SizedBox(height: AppTokens.s1),
                      Text('PC 화면의 확인 코드와 같은지 확인하세요', style: secondary),
                      const SizedBox(height: AppTokens.s1),
                      Text(
                        '${controller.approvalSeconds}초 남음',
                        style: tabularFigures(secondary!),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
