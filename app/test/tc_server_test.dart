import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/windows/server_controller.dart';

/// 신뢰 목록 저장은 tmp에 쓴 뒤 rename 한다. 페어링 직후 테스트가 끝나면
/// _handleAuth의 저장이 아직 진행 중일 수 있어, 임시 디렉터리를 지우기 전에
/// 진행 중인 write가 끝나기를 기다린다(CI의 PathNotFoundException 방지).
class _TrackingJsonStore extends JsonStore {
  _TrackingJsonStore(super.file);

  int _pending = 0;
  bool get idle => _pending == 0;

  @override
  Future<void> write(Map<String, Object?> data) async {
    _pending++;
    try {
      await super.write(data);
    } finally {
      _pending--;
    }
  }
}

class _Link {
  _Link(this.socket, this.session, this.identity);

  final WebSocket socket;
  final SecureSession session;
  final Identity identity;
  final List<Message> inbox = <Message>[];
}

Future<void> _wait(bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('timed out waiting for condition');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late Directory dir;
  late ServerController server;
  late _TrackingJsonStore trustedJson;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('fd_srv_');
    trustedJson = _TrackingJsonStore(File('${dir.path}/trusted.json'));
    server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
      trusted: TrustedDeviceStore(trustedJson),
    );
    await server.start();
    expect(server.state, ServerState.listening, reason: '${server.bindError}');
  });

  tearDown(() async {
    server.dispose();
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!trustedJson.idle && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    if (await dir.exists()) await dir.delete(recursive: true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  Future<_Link> connect({
    Identity? identity,
    String mode = 'pair',
    Uint8List? token,
    Uint8List? serverKey,
  }) async {
    final id = identity ?? Identity.generate();
    final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
    final session = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: id,
      serverStaticPub: serverKey ?? server.publicKey,
    );
    final link = _Link(socket, session, id);
    session.messages.listen(link.inbox.add);
    await session.send(AuthMsg(
      mode: mode,
      token: token,
      deviceName: 'Pixel',
    ));
    return link;
  }

  test('TC-04 a host change keeps the token and only refreshes the QR', () async {
    final home = await Directory.systemTemp.createTemp('fd_tc04_');
    addTearDown(() => home.delete(recursive: true));
    var candidates = <String>['192.168.0.12'];
    final raw = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${home.path}/settings.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${home.path}/trusted.json'))),
      hostCandidates: () async => candidates,
    );
    await raw.start();
    addTearDown(raw.dispose);
    expect(raw.state, ServerState.listening, reason: '${raw.bindError}');
    final token = Uint8List.fromList(raw.token!);
    final expiry = raw.tokenExpiry;
    final qrBefore = raw.pairUri!.encode();
    expect(raw.pairUri?.hosts, ['192.168.0.12']);

    candidates = ['192.168.0.12', '192.168.0.13'];
    await raw.refreshHosts();
    expect(raw.hosts, ['192.168.0.12', '192.168.0.13']);
    expect(constantTimeEquals(raw.token!, token), isTrue);
    expect(constantTimeEquals(raw.pairUri!.token, token), isTrue);
    expect(raw.tokenExpiry, expiry);
    expect(raw.pairUri?.hosts, raw.hosts);
    final qrAfter = raw.pairUri!.encode();
    expect(qrAfter, isNot(qrBefore));
    expect(constantTimeEquals(PairUri.parse(qrAfter).token, token), isTrue);
  });

  test('TC-04 expired token is rotated and the previous token is rejected', () async {
    final previous = Uint8List.fromList(server.token!);
    server.tokenExpiry = DateTime.now().subtract(const Duration(seconds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(constantTimeEquals(server.token!, previous), isFalse);

    final rejected = await connect(token: previous);
    addTearDown(rejected.session.close);
    final error = await rejected.session.closed.timeout(const Duration(seconds: 5));
    expect(
      rejected.inbox.whereType<ErrorMsg>().map((m) => m.code),
      contains(FdErrorCode.AUTH_TOKEN_INVALID),
    );
    expect(error?.code, FdErrorCode.AUTH_TOKEN_INVALID);

    final accepted = await connect(token: Uint8List.fromList(server.token!));
    addTearDown(accepted.session.close);
    await _wait(() => accepted.inbox.any((m) => m is AuthOk));
  });

  test('TC-12 pair adds the device, rotates the token, and sends share_info', () async {
    final previous = Uint8List.fromList(server.token!);
    final link = await connect(token: previous);
    addTearDown(link.session.close);
    await _wait(() => link.inbox.any((m) => m is AuthOk));
    await _wait(() => link.inbox.any((m) => m is ShareInfoMsg));
    final ack = link.inbox.whereType<AuthOk>().single;
    expect(ack.deviceId, server.deviceId);
    expect(ack.port, server.port);
    expect(ack.hosts, server.hosts);
    final deviceId = await link.identity.deviceId();
    expect(server.trusted.find(deviceId), isNotNull);
    expect(server.connectedName, 'Pixel');
    expect(server.state, ServerState.connected);
    expect(constantTimeEquals(server.token!, previous), isFalse);
  });

  test('TC-13 the same token cannot pair twice', () async {
    final previous = Uint8List.fromList(server.token!);
    final first = await connect(token: previous);
    addTearDown(first.session.close);
    await _wait(() => server.state == ServerState.connected);

    final second = await connect(token: previous);
    addTearDown(second.session.close);
    final error = await second.session.closed.timeout(const Duration(seconds: 5));
    expect(error?.code, FdErrorCode.AUTH_TOKEN_INVALID);
    expect(
      second.inbox.whereType<ErrorMsg>().map((m) => m.code),
      contains(FdErrorCode.AUTH_TOKEN_INVALID),
    );
    expect(first.session.isClosed, isFalse);
  });

  test('TC-14 an expired token is AUTH_TOKEN_INVALID', () async {
    final current = Uint8List.fromList(server.token!);
    server.tokenExpiry = DateTime.now().subtract(const Duration(seconds: 2));
    final link = await connect(token: current);
    addTearDown(link.session.close);
    final error = await link.session.closed.timeout(const Duration(seconds: 5));
    expect(error?.code, FdErrorCode.AUTH_TOKEN_INVALID);
  });

  test('TC-15 resume accepts a trusted device and rejects a stranger', () async {
    final id = Identity.generate();
    final first = await connect(identity: id, token: Uint8List.fromList(server.token!));
    addTearDown(() => first.socket.close());
    await _wait(() => server.state == ServerState.connected);
    await first.session.close();
    await _wait(() => server.state == ServerState.listening);

    final resumed = await connect(identity: id, mode: 'resume');
    addTearDown(resumed.session.close);
    await _wait(() => resumed.inbox.any((m) => m is AuthOk));
    expect(server.state, ServerState.connected);

    final stranger = await connect(mode: 'resume');
    addTearDown(stranger.session.close);
    final error = await stranger.session.closed.timeout(const Duration(seconds: 5));
    expect(error?.code, FdErrorCode.AUTH_UNKNOWN_DEVICE);
  });

  test('TC-15 a peer that leaves during auth does not leak CONN_LOST', () async {
    final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
    final session = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: Identity.generate(),
      serverStaticPub: server.publicKey,
    );
    await session.send(AuthMsg(
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
      deviceName: 'Pixel',
    ));
    await socket.close();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(server.state, ServerState.listening);
  });

  test('TC-16 a wrong server static key closes with AUTH_KEY_MISMATCH', () async {
    final wrong = Uint8List.fromList(server.publicKey);
    wrong[0] ^= 0xff;
    final link = await connect(
      token: Uint8List.fromList(server.token!),
      serverKey: wrong,
    );
    addTearDown(link.session.close);
    final error = await link.session.closed.timeout(const Duration(seconds: 5));
    expect(error?.code, FdErrorCode.AUTH_KEY_MISMATCH);
  });

  test('TC-17 a second device is busy; the same device replaces the session', () async {
    final phone = Identity.generate();
    final first = await connect(
      identity: phone,
      token: Uint8List.fromList(server.token!),
    );
    await _wait(() => server.state == ServerState.connected);
    final deviceId = await phone.deviceId();

    final other = await connect(token: Uint8List.fromList(server.token!));
    addTearDown(other.session.close);
    final busy = await other.session.closed.timeout(const Duration(seconds: 5));
    expect(busy?.code, FdErrorCode.SESSION_BUSY);
    expect(server.connectedDeviceId, deviceId);
    expect(first.session.isClosed, isFalse);

    final again = await connect(
      identity: phone,
      token: Uint8List.fromList(server.token!),
    );
    addTearDown(again.session.close);
    final replaced = await first.session.closed.timeout(const Duration(seconds: 5));
    expect(replaced, isNull);
    await _wait(() => again.inbox.any((m) => m is AuthOk));
    expect(server.state, ServerState.connected);
    expect(server.connectedDeviceId, deviceId);
  });

  test('TC-18 revoke closes the live session with AUTH_REVOKED', () async {
    final link = await connect(token: Uint8List.fromList(server.token!));
    await _wait(() => server.state == ServerState.connected);
    final deviceId = await link.identity.deviceId();
    await server.revokeDevice(deviceId);
    final error = await link.session.closed.timeout(const Duration(seconds: 5));
    expect(
      link.inbox.whereType<ErrorMsg>().map((m) => m.code),
      contains(FdErrorCode.AUTH_REVOKED),
    );
    expect(error?.code, FdErrorCode.AUTH_REVOKED);
    expect(server.state, ServerState.listening);
    expect(server.trusted.find(deviceId), isNull);
  });

  test('TC-23 selecting a folder emits scanning then ready', () async {
    final link = await connect(token: Uint8List.fromList(server.token!));
    addTearDown(link.session.close);
    await _wait(() => server.state == ServerState.connected);
    final folder = Directory('${dir.path}/photos');
    await folder.create();
    await File('${folder.path}/a.txt').writeAsString('a');
    await Directory('${folder.path}/empty').create();

    await server.selectFolder(folder.path);
    await _wait(() => link.inbox.whereType<ShareInfoMsg>().any(
          (info) => info.state == ShareState.ready && info.files == 1,
        ));
    final states = link.inbox.whereType<ShareInfoMsg>().map((info) => info.state);
    expect(states, contains(ShareState.scanning));
    final ready = link.inbox.whereType<ShareInfoMsg>().last;
    expect(ready.dirs, 1);
    expect(ready.bytes, 1);
  });

  test('TC-24 manifest_req rescans, old shareId is rejected, transfer locks the folder', () async {
    final link = await connect(token: Uint8List.fromList(server.token!));
    addTearDown(link.session.close);
    await _wait(() => server.state == ServerState.connected);
    final folder = Directory('${dir.path}/photos');
    await folder.create();
    await File('${folder.path}/a.txt').writeAsString('a');
    await server.selectFolder(folder.path);
    await _wait(() => server.sender.shareId != null);
    final oldShare = server.sender.shareId!;

    await File('${folder.path}/b.txt').writeAsString('bb');
    await link.session.send(const ManifestReq());
    await _wait(() => link.inbox.whereType<ManifestPage>().any((page) => page.last));
    final pages = link.inbox.whereType<ManifestPage>().toList();
    final shareId = pages.last.shareId;
    expect(shareId, isNot(oldShare));
    expect(
      pages.expand((page) => page.entries).map((e) => e.p),
      contains('b.txt'),
    );

    await link.session.send(FileReq(shareId: oldShare, i: 1));
    await _wait(() => link.inbox.whereType<ErrorMsg>().any(
          (m) => m.code == FdErrorCode.SHARE_CHANGED,
        ));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(link.session.isClosed, isFalse);
    expect(server.state, ServerState.connected);

    await link.session.send(TransferBegin(shareId: shareId, files: 2, bytes: 3));
    await _wait(() => server.state == ServerState.transferring);
    final other = '${dir.path}/other';
    await Directory(other).create();
    final before = server.settings.lastSharePath;
    await server.selectFolder(other);
    expect(server.settings.lastSharePath, before);
    expect(server.sender.shareId, shareId);
  });

  test('TC-53 dropping the socket returns the server to listening', () async {
    final link = await connect(token: Uint8List.fromList(server.token!));
    await _wait(() => server.state == ServerState.connected);
    await link.session.send(const TransferBegin(
      shareId: 'none',
      files: 1,
      bytes: 1,
    ));
    await _wait(() => server.state == ServerState.transferring);
    await link.socket.close();
    await _wait(() => server.state == ServerState.listening);
    expect(server.bannerCode, FdErrorCode.CONN_LOST);
  });

  test('TC-54 cancel returns the server to connected', () async {
    final link = await connect(token: Uint8List.fromList(server.token!));
    addTearDown(link.session.close);
    await _wait(() => server.state == ServerState.connected);
    final folder = Directory('${dir.path}/photos');
    await folder.create();
    await File('${folder.path}/a.txt').writeAsString('a');
    await server.selectFolder(folder.path);
    await _wait(() => server.sender.shareId != null);
    await link.session.send(TransferBegin(
      shareId: server.sender.shareId!,
      files: 1,
      bytes: 1,
    ));
    await _wait(() => server.state == ServerState.transferring);
    await link.session.send(const TransferCancel());
    await _wait(() => server.state == ServerState.connected);
    expect(server.sender.transferring, isFalse);
  });

  test('dispose while a session is live must not touch the controller', () async {
    final home = await Directory.systemTemp.createTemp('fd_dispose_');
    addTearDown(() => home.delete(recursive: true));
    final raw = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${home.path}/settings.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${home.path}/trusted.json'))),
    );
    final errors = <Object>[];
    await runZonedGuarded(() async {
      await raw.start();
      final id = Identity.generate();
      final socket = await WebSocket.connect('ws://127.0.0.1:${raw.port}/fd');
      final session = await SecureSession.connect(
        transport: WsTransport(socket),
        identity: id,
        serverStaticPub: raw.publicKey,
      );
      await session.send(AuthMsg(
        mode: 'pair',
        token: Uint8List.fromList(raw.token!),
        deviceName: 'Pixel',
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      raw.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }, (error, _) => errors.add(error));
    expect(errors, isEmpty, reason: '$errors');
  });
}
