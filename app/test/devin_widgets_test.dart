// Self-check for the release-extension screens (§17.7). New file.
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/screens/ready_screen.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/windows/main_screen.dart';
import 'package:folder_download/windows/server_controller.dart';
import 'package:material_ui/material_ui.dart';

Future<Directory> _temp(WidgetTester tester, String prefix) async {
  final dir = (await tester.runAsync(
    () => Directory.systemTemp.createTemp(prefix),
  ))!;
  addTearDown(() async {
    await tester.runAsync(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
  });
  return dir;
}

Future<void> _pump(WidgetTester tester, Widget home) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(
    MaterialApp(theme: buildAppTheme(Brightness.light), home: home),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('§17.7 A4 has the 가져오기/보내기 toggle and the send tab',
      (tester) async {
    final dir = await _temp(tester, 'fd_dev_a4_');
    final controller = ClientController(
      identity: Identity.generate(),
      settings: AndroidSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
    );
    controller.state = ConnState.connected;
    controller.hostName = 'DESKTOP-PC';
    await _pump(tester, ReadyScreen(controller: controller));

    expect(find.text('가져오기'), findsOneWidget);
    final sendSegment = find.byWidgetPredicate(
      (widget) => widget is RichText && widget.text.toPlainText() == '보내기',
    );
    expect(sendSegment, findsOneWidget);
    await tester.tap(sendSegment);
    await tester.pump();

    expect(find.text('PC로 보낼 폴더나 파일을 선택하세요'), findsOneWidget);
    expect(find.text('보낼 항목'), findsOneWidget);
    expect(find.text('받는 곳'), findsOneWidget);

    final a = File('${dir.path}/one.txt')..writeAsStringSync('1');
    final b = File('${dir.path}/two.txt')..writeAsStringSync('22');
    await tester.runAsync(
      () => controller.sender.setSource(LocalFilesSource([a.path, b.path])),
    );
    await tester.pump();
    expect(find.text('선택한 파일 2개'), findsOneWidget);
    expect(find.textContaining('파일 2개'), findsWidgets);
  });

  testWidgets('§17.7 W1 shows picked files and the receive folder',
      (tester) async {
    final dir = await _temp(tester, 'fd_dev_w1_');
    final controller = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    );
    controller.settings.firewallBannerDismissed = true;
    controller.deviceId = 'a' * 32;
    controller.publicKey = Uint8List(32);
    controller.port = 47823;
    controller.hosts = const ['192.168.0.12'];
    controller.settings.receiveDir = '${dir.path}/received';
    final a = File('${dir.path}/one.txt')..writeAsStringSync('1');
    final b = File('${dir.path}/two.txt')..writeAsStringSync('22');
    await tester.runAsync(
      () => controller.sender.setSource(LocalFilesSource([a.path, b.path])),
    );

    await _pump(tester, WindowsMainScreen(controller: controller));
    expect(find.text('보낼 항목'), findsOneWidget);
    expect(find.text('선택한 파일 2개'), findsOneWidget);
    expect(find.text('받는 위치'), findsOneWidget);
    expect(find.text(controller.receiveDir), findsOneWidget);
    expect(find.text('열기'), findsOneWidget);
    expect(find.text('변경'), findsOneWidget);
  });
}
