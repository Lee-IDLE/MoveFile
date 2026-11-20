// Self-check for the release-extension work (§17). New file, not part of the
// existing test suite.
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/windows/server_controller.dart';

Future<void> _wait(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§17.10 the default receive folder is injectable', () {
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(
        JsonStore(File('${Directory.systemTemp.path}/fd_dev_inj_settings.json')),
      ),
      trusted: TrustedDeviceStore(
        JsonStore(File('${Directory.systemTemp.path}/fd_dev_inj_trusted.json')),
      ),
      defaultReceiveDir: () => '${Directory.systemTemp.path}/injected',
    );
    addTearDown(server.dispose);
    expect(server.receiveDir, '${Directory.systemTemp.path}/injected');
  });

  test('§17.6 phone → PC offer is received into the receive folder', () async {
    final dir = await Directory.systemTemp.createTemp('fd_dev_win_');
    final receive = Directory('${dir.path}/received');
    final source = Directory('${dir.path}/source')..createSync();
    final file = File('${source.path}/hello.txt')..writeAsStringSync('hello');
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: TrustedDeviceStore(
        JsonStore(File('${dir.path}/trusted.json')),
      ),
    );
    addTearDown(() async {
      server.dispose();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });
    await server.start();
    expect(server.state, ServerState.listening, reason: '${server.bindError}');
    await server.setReceiveDir(receive.path);
    expect(server.settings.receiveDir, receive.path);

    final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
    final session = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: Identity.generate(),
      serverStaticPub: server.publicKey,
    );
    addTearDown(session.close);
    await session.send(AuthMsg(
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
      deviceName: 'Pixel',
    ));
    await _wait(() => server.state == ServerState.connected);

    final sender = Sender(announceShareInfo: false, requireOffer: true);
    await sender.setSource(LocalFilesSource([file.path]));
    sender.bind(session);
    sender.openOffer();

    final end = session.messages
        .firstWhere((message) => message is TransferEnd)
        .timeout(const Duration(seconds: 15));
    final info = sender.shareInfo;
    await session.send(SendOffer(
      shareId: info.shareId ?? '',
      kind: info.kind,
      name: info.name,
      files: info.files,
      dirs: info.dirs,
      bytes: info.bytes,
      excluded: info.excluded,
    ));

    final result = await end as TransferEnd;
    expect(result.result, TransferOutcome.completed, reason: '${result.code}');
    expect(result.ok, 1);
    expect(result.failures, isEmpty);
    expect(File('${receive.path}/hello.txt').readAsStringSync(), 'hello');
    expect(server.direction, TransferDirection.phoneToPc);
    await _wait(() => server.state == ServerState.connected);
    expect(server.lastResult?.ok, 1);
  });

  test('§17.6 an offer without a source ends with SHARE_NONE', () async {
    final dir = await Directory.systemTemp.createTemp('fd_dev_busy_');
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(
        JsonStore(File('${dir.path}/settings.json')),
      ),
      trusted: TrustedDeviceStore(
        JsonStore(File('${dir.path}/trusted.json')),
      ),
    );
    addTearDown(() async {
      server.dispose();
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    });
    await server.start();
    await server.setReceiveDir('${dir.path}/received');

    final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
    final session = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: Identity.generate(),
      serverStaticPub: server.publicKey,
    );
    addTearDown(session.close);
    await session.send(AuthMsg(
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
      deviceName: 'Pixel',
    ));
    await _wait(() => server.state == ServerState.connected);

    final sender = Sender(announceShareInfo: false, requireOffer: true);
    sender.bind(session);
    sender.openOffer();
    final firstEnd = session.messages
        .firstWhere((message) => message is TransferEnd)
        .timeout(const Duration(seconds: 5));
    // No source: the receiver answers SHARE_NONE, so the session stays up.
    await session.send(const SendOffer(
      shareId: 'x',
      kind: ShareKind.folder,
      name: 'Folder',
      files: 0,
      dirs: 0,
      bytes: 0,
      excluded: 0,
    ));
    final end = await firstEnd as TransferEnd;
    expect(end.result, TransferOutcome.failed);
    expect(end.code, FdErrorCode.SHARE_NONE);
    expect(server.state, ServerState.connected);
  });
}
