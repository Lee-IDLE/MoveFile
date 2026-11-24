import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/ui/error_text.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/ui/widgets/status_dot.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('every error code maps to a Korean message', () {
    for (final code in FdErrorCode.values) {
      expect(errorText(code).trim(), isNotEmpty, reason: code.name);
    }
    expect(
      errorText(FdErrorCode.CONN_LOST),
      '연결이 끊어졌습니다. 네트워크 연결을 확인한 뒤 다시 연결하세요.',
    );
    expect(
      errorText(FdErrorCode.PROTO_VERSION),
      '앱 버전이 맞지 않습니다. 상대 기기의 앱을 최신 버전으로 업데이트하세요.',
    );
    expect(errorText(FdErrorCode.AUTH_TOKEN_INVALID), contains('QR'));
    expect(errorText(FdErrorCode.NET_DIFFERENT_NETWORK), contains('같은 WiFi'));
  });

  testWidgets('StatusLabel renders the dot and its text', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: const Scaffold(
          body: StatusLabel(kind: StatusKind.connected, text: '연결됨'),
        ),
      ),
    );
    expect(find.text('연결됨'), findsOneWidget);
    expect(find.byType(StatusDot), findsOneWidget);
  });

  testWidgets('status colors follow the theme tokens', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        home: Builder(
          builder: (context) {
            expect(
              statusColor(context, StatusKind.connected),
              AppTokens.light.success,
            );
            expect(
              statusColor(context, StatusKind.lost),
              Theme.of(context).colorScheme.error,
            );
            expect(
              statusColor(context, StatusKind.connecting),
              AppTokens.light.warning,
            );
            return const SizedBox();
          },
        ),
      ),
    );
  });

  test('AppTokens are registered in light and dark themes', () {
    expect(buildAppTheme(Brightness.light).extension<AppTokens>(), isNotNull);
    expect(buildAppTheme(Brightness.dark).extension<AppTokens>(), isNotNull);
  });
}
