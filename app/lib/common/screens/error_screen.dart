import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:fd_core/fd_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/theme.dart';
import '../../ui/widgets/info_banner.dart';
import '../../ui/widgets/section_card.dart';
import '../error_report.dart';
import '../support_config.dart';

/// E1 오류 보기(§16.1). 보고서 입력은 테스트에서 생성자로 주입한다.
class ErrorScreen extends StatefulWidget {
  const ErrorScreen({
    super.key,
    this.logLines,
    this.env,
    this.redactContext,
    this.email,
  });

  /// null이면 `FdLog.recentLines()`(마지막 50줄)를 읽는다.
  final List<String>? logLines;

  /// null이면 이 기기의 실제 버전·OS·기기 모델을 읽는다.
  final ReportEnv? env;

  /// null이면 PC 이름만 가리는 기본 컨텍스트를 쓴다.
  final RedactContext? redactContext;

  /// null이면 `supportEmail`을 쓴다.
  final String? email;

  @override
  State<ErrorScreen> createState() => _ErrorScreenState();
}

class _ErrorScreenState extends State<ErrorScreen> {
  String? _report;
  bool _failed = false;

  String get _email => widget.email ?? supportEmail;

  @override
  void initState() {
    super.initState();
    _build();
  }

  Future<void> _build() async {
    try {
      final env = widget.env ?? await currentReportEnv();
      final report = buildErrorReport(
        env: env,
        logLines: widget.logLines ?? FdLog.recentLines(),
        ctx: widget.redactContext ?? defaultRedactContext(),
      );
      if (!mounted) return;
      setState(() => _report = report);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  Future<void> _copy() async {
    final report = _report;
    if (report == null) return;
    await Clipboard.setData(ClipboardData(text: report));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('복사했습니다')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final report = _report;

    return Scaffold(
      appBar: AppBar(
        title: const Text('오류 보기'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: AppTokens.s2),
            child: TextButton.icon(
              onPressed: report == null ? null : _copy,
              icon: const Icon(Icons.content_copy, size: 18),
              label: const Text('복사'),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: ListView(
            padding: const EdgeInsets.all(AppTokens.s4),
            children: [
              SectionCard(
                title: '오류 신고',
                icon: Icons.mail_outline,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '문제가 생겼다면 [복사]를 눌러 아래 내용을 이메일로 보내 주세요. '
                      '자동으로 전송되지 않습니다. IP 주소, PC 이름, 파일 경로는 가려져 있습니다.',
                      style: theme.textTheme.bodySmall,
                    ),
                    if (_email.isNotEmpty) ...[
                      const SizedBox(height: AppTokens.s2),
                      SelectableText('받는 곳: $_email', style: secondary),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.s4),
              if (_failed)
                const InfoBanner(
                  message: '보고서를 만들 수 없습니다.',
                  kind: BannerKind.error,
                )
              else if (report == null)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppTokens.s8),
                  child: Center(
                    child: Column(
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: AppTokens.s3),
                        Text('보고서를 만드는 중…'),
                      ],
                    ),
                  ),
                )
              else
                SectionCard(
                  title: '보고서',
                  child: Container(
                    width: double.infinity,
                    color: theme.colorScheme.surfaceContainer,
                    padding: const EdgeInsets.all(AppTokens.s3),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SelectableText(
                        report,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 보고서 머리에 넣을 이 기기의 실행 환경(§16.1).
Future<ReportEnv> currentReportEnv() async {
  final buildMode = kReleaseMode
      ? 'release'
      : kProfileMode
          ? 'profile'
          : 'debug';
  var os = Platform.operatingSystemVersion;
  String? model;
  try {
    if (Platform.isAndroid) {
      final info = await DeviceInfoPlugin().androidInfo;
      os = 'Android ${info.version.release}';
      model = info.model;
    } else if (Platform.isWindows) {
      final info = await DeviceInfoPlugin().windowsInfo;
      os = 'Windows ${info.majorVersion}.${info.minorVersion}.${info.buildNumber}';
    }
  } catch (_) {
    // 기기 정보를 못 읽어도 보고서는 만든다.
  }
  return ReportEnv(
    appVersion: appVersion,
    buildMode: buildMode,
    os: os,
    deviceModel: model,
    generatedAt: DateTime.now().toUtc(),
  );
}

/// 호출부가 신뢰 목록을 넘기지 않을 때 쓰는 최소 컨텍스트.
RedactContext defaultRedactContext() => RedactContext(
      pcNames: Platform.isWindows ? [Platform.localHostname] : const [],
    );
