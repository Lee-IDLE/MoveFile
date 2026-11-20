import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/connector.dart';
import 'package:folder_download/android/screens/ready_screen.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/error_text.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/windows/server_controller.dart';
import 'package:material_ui/material_ui.dart';

/// TC-155 with the real loopback round-trip allowed to finish. `testWidgets`
/// runs in fake async, so a `pump`-only loop never lets socket I/O complete.
void main() {
  testWidgets('devin TC-155 refused offer shows the RECV_BUSY snackbar',
      (tester) async {
    final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('fd_devin155_')))!;
    addTearDown(() => tester.runAsync(() => dir.delete(recursive: true)));
    final server = (await tester.runAsync(() async {
      final controller = ServerController(
        identity: Identity.generate(),
        settings: WindowsSettingsStore(
            JsonStore(File('${dir.path}/win-settings.json'))),
        trusted:
            TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
        hostCandidates: () async => const ['127.0.0.1'],
      );
      controller.settings.firewallBannerDismissed = true;
      await controller.start();
      return controller;
    }))!;
    final client = ClientController(
      identity: Identity.generate(),
      settings:
          AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
      connector: connectToHost,
    );
    await tester.runAsync(() => client.connectPair(server.pairUri!));
    final file = (await tester.runAsync(
        () => File('${dir.path}/a.txt').writeAsBytes([97])))!;
    await tester
        .runAsync(() => client.sender.setSource(LocalFilesSource([file.path])));

    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: ReadyScreen(controller: client),
    ));

    server.state = ServerState.transferring;
    await tester.tap(find.byWidgetPredicate(
        (widget) => widget is RichText && widget.text.toPlainText() == '보내기'));
    await tester.pump();
    await tester.tap(find.text('보내기').last);
    await tester.pump();

    final expected = find.text(errorText(FdErrorCode.RECV_BUSY));
    for (var i = 0; i < 50 && expected.evaluate().isEmpty; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }

    expect(expected, findsWidgets);
    expect(find.text('연결됨'), findsWidgets);
    expect(client.state, ConnState.connected);
    expect(client.offerPending, isFalse);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
