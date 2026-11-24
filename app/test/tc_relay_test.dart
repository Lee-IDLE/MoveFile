import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/connector.dart';
import 'package:folder_download/android/screens/connecting_screen.dart';
import 'package:folder_download/android/screens/ready_screen.dart';
import 'package:folder_download/android/screens/result_screen.dart';
import 'package:folder_download/common/error_report.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/relay_config.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/error_text.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/ui/widgets/info_banner.dart';
import 'package:folder_download/windows/main_screen.dart';
import 'package:folder_download/windows/pair_approval_dialog.dart';
import 'package:folder_download/windows/relay_hub.dart';
import 'package:folder_download/windows/server_controller.dart';
import 'package:material_ui/material_ui.dart';

import '../../packages/fd_core/test/support/fake_relay.dart';

/// Filled in main() before the test binding installs HttpOverrides.
final List<HttpClient> _realClients = <HttpClient>[];
var _realIndex = 0;

HttpClient _realClient() {
  if (_realIndex >= _realClients.length) {
    throw StateError('HttpClient pool exhausted');
  }
  return _realClients[_realIndex++];
}

Future<RelayTransport> _relay({
  required Uri baseUrl,
  required String roomId,
  required RelayRole role,
  Duration timeout = const Duration(seconds: 10),
}) {
  return connectRelay(
    baseUrl: baseUrl,
    roomId: roomId,
    role: role,
    timeout: timeout,
    httpClientFactory: _realClient,
  );
}

const _connLost =
    '연결이 끊어졌습니다. 네트워크 연결을 확인한 뒤 다시 연결하세요.';
const _protoVersion =
    '앱 버전이 맞지 않습니다. 상대 기기의 앱을 최신 버전으로 업데이트하세요.';
const _versionBanner =
    '앱 버전이 맞지 않는 휴대폰이 연결을 시도했습니다. 휴대폰의 앱을 최신 버전으로 업데이트하세요.';

Future<void> _until(bool Function() ready, {String reason = 'condition'}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 8));
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out waiting for $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<Directory> _temp(String prefix) async {
  final dir = await Directory.systemTemp.createTemp(prefix);
  addTearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });
  return dir;
}

Future<ServerController> _server(
  Directory dir, {
  required String relayUrl,
  PairApproval? askApproval,
  Duration pairApprovalTimeout = const Duration(seconds: 30),
  RelayHub? hub,
}) async {
  final trusted = TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json')));
  final server = ServerController(
    identity: Identity.generate(),
    settings: WindowsSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
    trusted: trusted,
    hostCandidates: () async => ['127.0.0.1'],
    relayBaseUrl: relayUrl,
    relayConnect: _relay,
    relayHub: hub,
    askApproval: askApproval,
    pairApprovalTimeout: pairApprovalTimeout,
  );
  server.settings.firewallBannerDismissed = true;
  await server.start();
  addTearDown(server.dispose);
  return server;
}

ClientController _client(
  Directory dir, {
  String relayUrl = 'ws://127.0.0.1:9',
  HostConnector? connector,
  Future<bool> Function()? isOnMobileData,
  Duration lanTimeout = const Duration(milliseconds: 200),
  Duration peerWait = const Duration(milliseconds: 200),
  Duration overallTimeout = const Duration(seconds: 5),
  Duration pairApprovalTimeout = const Duration(milliseconds: 400),
  Duration authTimeout = const Duration(milliseconds: 800),
}) {
  final client = ClientController(
    identity: Identity.generate(),
    settings: AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
    trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
    relayBaseUrl: relayUrl,
    connectRelayFn: _relay,
    connector: connector ?? connectToHost,
    isOnMobileData: isOnMobileData,
    lanTimeout: lanTimeout,
    peerWait: peerWait,
    overallTimeout: overallTimeout,
    pairApprovalTimeout: pairApprovalTimeout,
    authTimeout: authTimeout,
    relayTimeout: const Duration(seconds: 2),
  );
  addTearDown(client.dispose);
  return client;
}

Future<void> _pump(WidgetTester tester, Widget home) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(MaterialApp(theme: buildAppTheme(Brightness.light), home: home));
}

Future<TrustedHost> _remember(ClientController client, Identity pc, List<String> hosts, int port) async {
  final host = TrustedHost(
    deviceId: await pc.deviceId(),
    name: 'DESKTOP-ABC',
    publicKey: b64urlEncode(await pc.publicKey()),
    hosts: hosts,
    port: port,
    pairedAt: trustedNow(),
    lastSeenAt: trustedNow(),
  );
  await client.trusted.upsert(host);
  return host;
}

void main() {
  for (var i = 0; i < 80; i++) {
    _realClients.add(HttpClient());
  }
  TestWidgetsFlutterBinding.ensureInitialized();

  test('TC-204 resume over the fake relay reaches auth_ok with route relay', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_204_');
    final phone = Identity.generate();
    final server = await _server(dir, relayUrl: relay.wsBase.toString());
    await server.trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    await server.relayHub!.syncTrusted();
    final room = await trustedRoomIdOf(phone, server.publicKey);
    await _until(
      () => server.relayHub!.trustedLinks.any((l) => l.state == RoomLinkState.waiting),
      reason: 'host waiting',
    );
    final guest = await _relay(
      baseUrl: relay.wsBase,
      roomId: room,
      role: RelayRole.guest,
    );
    addTearDown(guest.close);
    expect(guest.peerPresent, isTrue);
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    addTearDown(session.close);
    final messages = <Message>[];
    session.messages.listen(messages.add);
    await session.send(AuthMsg(mode: 'resume', deviceName: 'Phone'));
    await _until(
      () => messages.any((m) => m is AuthOk) && messages.any((m) => m is ShareInfoMsg),
      reason: 'auth_ok and share_info',
    );
    await _until(() => server.sessionRoute == ConnRoute.relay, reason: 'route');
    expect(server.state, ServerState.connected);
    final ok = messages.whereType<AuthOk>().single;
    expect(ok.hosts, server.hosts);
    expect(ok.port, server.port);
  });

  testWidgets('TC-205 LAN socket failure falls through to relay and A4 shows the route', (tester) async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_205_');
    final pc = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      try {
        await SecureSession.accept(transport: WsTransport(socket), identity: pc);
      } catch (_) {}
    });
    final server = await _server(dir, relayUrl: relay.wsBase.toString());
    final client = _client(
      dir,
      relayUrl: relay.wsBase.toString(),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    await server.trusted.upsert(TrustedDevice(
      deviceId: await client.identity.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await client.identity.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    await server.relayHub!.syncTrusted();
    await client.init();
    final host = await _remember(client, server.identity, ['192.0.2.1'], http.port);
    final stages = <ConnectStage>[];
    client.addListener(() => stages.add(client.stage));
    await tester.runAsync(() async {
      await client.connectHost(host).timeout(const Duration(seconds: 8));
    });
    expect(client.failure, isNull, reason: client.failure?.name);
    expect(client.route, ConnRoute.relay);
    expect(client.state, ConnState.connected);
    expect(stages.contains(ConnectStage.lan), isTrue);
    expect(stages.contains(ConnectStage.relay), isTrue);
    expect(client.trusted.find(server.deviceId)!.hosts, server.hosts);
    client.shareInfo = const ShareInfoMsg(state: ShareState.ready, name: 'Photos');
    client.treeUri = 'content://tree';
    client.storageOk = true;
    await _pump(tester, ReadyScreen(controller: client));
    expect(find.text('중계로 연결됨'), findsOneWidget);
    await _pump(tester, ConnectingScreen(controller: client, autoStart: false, host: host));
    // The recorded stage order is asserted above; the connecting copy is the
    // stage text the screen renders.
    expect(find.textContaining('중계 서버로 연결하는 중'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 20)));

  test('TC-206 only LAN path failures fall through to the relay', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_206_');
    var relayCalls = 0;
    Future<RelayTransport> counting({
      required Uri baseUrl,
      required String roomId,
      required RelayRole role,
      Duration timeout = const Duration(seconds: 10),
    }) async {
      relayCalls++;
      return _relay(baseUrl: baseUrl, roomId: roomId, role: role, timeout: timeout);
    }

    Future<ClientController> make(HostConnector connector) async {
      final client = ClientController(
        identity: Identity.generate(),
        settings: AndroidSettingsStore(JsonStore(File('${dir.path}/s$relayCalls.json'))),
        trusted: TrustedHostStore(JsonStore(File('${dir.path}/h$relayCalls.json'))),
        relayBaseUrl: relay.wsBase.toString(),
        connectRelayFn: counting,
        connector: connector,
        lanTimeout: const Duration(milliseconds: 150),
        authTimeout: const Duration(milliseconds: 150),
        peerWait: const Duration(milliseconds: 100),
        overallTimeout: const Duration(seconds: 3),
      );
      addTearDown(client.dispose);
      await client.init();
      return client;
    }

    final pc = Identity.generate();
    final refused = await make(({
      required identity,
      required hosts,
      required port,
      required serverPublicKey,
    }) =>
        Future<ConnectionResult>.error(const WebSocketException('upgrade')));
    await _remember(refused, pc, ['127.0.0.1'], 9);
    final before = relayCalls;
    await refused.connectHost(refused.trusted.hosts.single);
    expect(relayCalls, greaterThan(before), reason: 'upgrade failure');

    final slow = await make(({
      required identity,
      required hosts,
      required port,
      required serverPublicKey,
    }) =>
        Completer<ConnectionResult>().future);
    await _remember(slow, pc, ['127.0.0.1'], 9);
    final beforeSlow = relayCalls;
    await slow.connectHost(slow.trusted.hosts.single);
    expect(relayCalls, greaterThan(beforeSlow), reason: 'LAN auth timeout');

    final mismatch = await make(({
      required identity,
      required hosts,
      required port,
      required serverPublicKey,
    }) =>
        Future<ConnectionResult>.error(const FdError(FdErrorCode.AUTH_KEY_MISMATCH)));
    await _remember(mismatch, pc, ['127.0.0.1'], 9);
    final beforeMismatch = relayCalls;
    await mismatch.connectHost(mismatch.trusted.hosts.single);
    expect(relayCalls, greaterThan(beforeMismatch), reason: 'AUTH_KEY_MISMATCH');

    for (final code in [FdErrorCode.AUTH_UNKNOWN_DEVICE, FdErrorCode.SESSION_BUSY]) {
      final stuck = await make(({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(FdError(code)));
      await _remember(stuck, pc, ['127.0.0.1'], 9);
      final beforeCode = relayCalls;
      await stuck.connectHost(stuck.trusted.hosts.single);
      expect(stuck.failure, code);
      expect(relayCalls, beforeCode, reason: code.name);
    }
  });

  test('TC-207 RelayHub links, concurrency, backoff, and a disabled relay', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_207_');
    final windows = Identity.generate();
    final trusted = TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json')));
    final phones = List.generate(5, (_) => Identity.generate());
    for (final phone in phones) {
      await trusted.upsert(TrustedDevice(
        deviceId: await phone.deviceId(),
        name: 'P',
        publicKey: b64urlEncode(await phone.publicKey()),
        pairedAt: trustedNow(),
        lastSeenAt: trustedNow(),
      ));
    }
    var inFlight = 0;
    var maxInFlight = 0;
    final gates = <Completer<void>>[];
    final delays = <Duration>[];
    final connects = <String>[];
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final sessions = <Completer<void>>[];
    final hub = RelayHub(
      identity: windows,
      baseUrl: relay.wsBase,
      trusted: trusted,
      maxConcurrentConnects: 4,
      networkChanges: changes.stream,
      delay: (duration) async {
        delays.add(duration);
      },
      connect: ({
        required Uri baseUrl,
        required String roomId,
        required RelayRole role,
        Duration timeout = const Duration(seconds: 10),
      }) async {
        connects.add(roomId);
        inFlight++;
        if (inFlight > maxInFlight) maxInFlight = inFlight;
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        inFlight--;
        return _relay(baseUrl: baseUrl, roomId: roomId, role: role, timeout: timeout);
      },
      onSession: (link, transport, kind) {
        final done = Completer<void>();
        sessions.add(done);
        return done.future;
      },
    );
    addTearDown(hub.dispose);
    await hub.start();
    await hub.setPairToken(randomBytes(16));
    await _until(() => gates.length >= 4, reason: 'four connects');
    expect(hub.trustedLinks.length, 5);
    expect(hub.pairLink, isNotNull);
    expect(maxInFlight, lessThanOrEqualTo(4));
    expect(gates.length, lessThanOrEqualTo(4));
    while (gates.length < 6) {
      final pending = List<Completer<void>>.of(gates);
      for (final gate in pending) {
        if (!gate.isCompleted) gate.complete();
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    expect(maxInFlight, lessThanOrEqualTo(4));
    for (final gate in gates) {
      if (!gate.isCompleted) gate.complete();
    }
    await _until(
      () => hub.trustedLinks.every((l) => l.state == RoomLinkState.waiting),
      reason: 'waiting',
    );
    final link = hub.trustedLinks.first;
    final room = link.roomId;
    final guest = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    addTearDown(guest.close);
    await _until(() => link.state == RoomLinkState.inSession, reason: 'inSession');
    expect(sessions, isNotEmpty);
    final beforeSessionConnects = connects.length;
    changes.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(connects.length, greaterThan(beforeSessionConnects), reason: 'waiting links reconnect');
    expect(
      connects.skip(beforeSessionConnects).contains(room),
      isFalse,
      reason: 'inSession is kept',
    );
    sessions.single.complete();
    await _until(() => delays.any((d) => d.inSeconds >= 1) || link.state == RoomLinkState.connecting);
    final disabled = ServerController(
      identity: windows,
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/off.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/off-trusted.json'))),
      relayBaseUrl: '',
    );
    await disabled.start();
    addTearDown(disabled.dispose);
    expect(disabled.relayHub, isNull);
    expect(kRelayBaseUrl, isEmpty);
  });

  testWidgets('TC-211 mobile data confirmation follows route and radio', (tester) async {
    final dir = await _temp('fd_211_');
    final bytes = 12.4 * 1024 * 1024 * 1024;
    final client = _client(dir, isOnMobileData: () async => true);
    client.state = ConnState.connected;
    client.route = ConnRoute.relay;
    client.shareInfo = ShareInfoMsg(
      state: ShareState.ready,
      name: 'Photos',
      bytes: bytes.round(),
      files: 1,
    );
    client.treeUri = 'content://tree';
    client.storageOk = true;
    client.hostName = 'DESKTOP-ABC';
    await _pump(tester, ReadyScreen(controller: client));
    await tester.tap(find.text('가져오기'));
    await tester.pump();
    expect(find.text('모바일 데이터 사용'), findsOneWidget);
    expect(find.textContaining(formatBytes(bytes.round())), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pump();
    expect(client.state, isNot(ConnState.transferring));

    await tester.tap(find.text('가져오기'));
    await tester.pump();
    await tester.tap(find.text('계속'));
    await tester.pump();
    expect(find.text('모바일 데이터 사용'), findsNothing);

    client.route = ConnRoute.lan;
    client.notifyListeners();
    await tester.pump();
    await tester.tap(find.text('가져오기'));
    await tester.pump();
    expect(find.text('모바일 데이터 사용'), findsNothing);

    client.route = ConnRoute.relay;
    client.isOnMobileData; // field is final; wifi case uses a second controller
    final wifi = _client(dir, isOnMobileData: () async => false);
    wifi.state = ConnState.connected;
    wifi.route = ConnRoute.relay;
    wifi.shareInfo = client.shareInfo;
    wifi.treeUri = 'content://tree';
    wifi.storageOk = true;
    wifi.hostName = 'DESKTOP-ABC';
    await _pump(tester, ReadyScreen(controller: wifi));
    await tester.tap(find.text('가져오기'));
    await tester.pump();
    expect(find.text('모바일 데이터 사용'), findsNothing);

    final result = TransferResult(
      outcome: TransferOutcome.failed,
      ok: 0,
      skipped: 0,
      failed: 1,
      totalBytes: bytes.round(),
      duration: Duration.zero,
      failures: const [],
      code: FdErrorCode.CONN_LOST,
    );
    client.route = ConnRoute.relay;
    await _pump(tester, ResultScreen(controller: client, result: result));
    await tester.tap(find.text('다시 시도'));
    await tester.pump();
    expect(find.text('모바일 데이터 사용'), findsOneWidget);
  });

  test('TC-220 allow adds the device, replaces the token, and opens a trusted link', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_220_');
    PairRequest? seen;
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      askApproval: (request) async {
        seen = request;
        return PairDecision.allow;
      },
    );
    final token = Uint8List.fromList(server.token!);
    final phone = Identity.generate();
    final room = await pairRoomId(token);
    await _until(() => server.pairLink?.state == RoomLinkState.waiting, reason: 'pair waiting');
    final guest = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    addTearDown(guest.close);
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    addTearDown(session.close);
    final messages = <Message>[];
    session.messages.listen(messages.add);
    await session.send(AuthMsg(
      mode: 'pair',
      token: token,
      deviceName: 'Galaxy S24',
    ));
    await _until(() => messages.whereType<PairPending>().isNotEmpty, reason: 'pair_pending');
    expect(messages.whereType<PairPending>().single.timeoutSec, 30);
    await _until(() => messages.whereType<AuthOk>().isNotEmpty, reason: 'auth_ok');
    expect(seen?.deviceName, 'Galaxy S24');
    expect(server.trusted.find(await phone.deviceId()), isNotNull);
    expect(server.token, isNot(token));
    final phoneId = await phone.deviceId();
    expect(
      server.relayHub!.trustedLinks.any((l) => l.deviceId == phoneId),
      isTrue,
    );
  });

  test('TC-221 reject is PAIR_REJECTED, close 4001, and rotates the token', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_221_');
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      askApproval: (_) async => PairDecision.reject,
    );
    final token = Uint8List.fromList(server.token!);
    final phone = Identity.generate();
    final guest = await _relay(
      baseUrl: relay.wsBase,
      roomId: await pairRoomId(token),
      role: RelayRole.guest,
    );
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    final messages = <Message>[];
    session.messages.listen(messages.add);
    await session.send(AuthMsg(mode: 'pair', token: token, deviceName: 'Phone'));
    final error = await session.closed.timeout(const Duration(seconds: 5));
    expect(messages.whereType<ErrorMsg>().single.code, FdErrorCode.PAIR_REJECTED);
    expect(error?.code, FdErrorCode.PAIR_REJECTED);
    expect(guest.closeCode, 4001);
    expect(server.trusted.devices, isEmpty);
    expect(server.token, isNot(token));
  });

  test('TC-222 injected approval timeouts become PAIR_TIMEOUT', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_222_');
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      pairApprovalTimeout: const Duration(milliseconds: 300),
      askApproval: (_) => Completer<PairDecision>().future,
    );
    final token = Uint8List.fromList(server.token!);
    final phone = Identity.generate();
    final guest = await _relay(
      baseUrl: relay.wsBase,
      roomId: await pairRoomId(token),
      role: RelayRole.guest,
    );
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    final messages = <Message>[];
    session.messages.listen(messages.add);
    await session.send(AuthMsg(mode: 'pair', token: token, deviceName: 'Phone'));
    await session.closed.timeout(const Duration(seconds: 3));
    expect(messages.whereType<ErrorMsg>().single.code, FdErrorCode.PAIR_TIMEOUT);
    expect(guest.closeCode, 4001);
    expect(server.token, isNot(token));

    final client = _client(
      dir,
      relayUrl: relay.wsBase.toString(),
      pairApprovalTimeout: const Duration(milliseconds: 250),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    await client.init();
    final pair = PairUri(
      deviceId: server.deviceId,
      name: 'PC',
      publicKey: server.publicKey,
      token: server.token!,
      port: server.port,
      hosts: const ['192.0.2.1'],
    );
    await client.connectPair(pair);
    expect(client.failure, FdErrorCode.PAIR_TIMEOUT);
  });

  test('TC-223 a dropped guest cancels approval, rotates the token, and shows no banner', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_223_');
    final gate = Completer<PairDecision>();
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      askApproval: (_) => gate.future,
    );
    final token = Uint8List.fromList(server.token!);
    final phone = Identity.generate();
    final guest = await _relay(
      baseUrl: relay.wsBase,
      roomId: await pairRoomId(token),
      role: RelayRole.guest,
    );
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    session.messages.listen((_) {});
    await session.send(AuthMsg(mode: 'pair', token: token, deviceName: 'Phone'));
    await _until(() => server.pendingApproval != null, reason: 'approval open');
    await guest.close(1006);
    await _until(() => server.pendingApproval == null, reason: 'approval closed');
    expect(server.bannerCode, isNull);
    expect(server.token, isNot(token));
    if (!gate.isCompleted) gate.complete(PairDecision.cancelled);
  });

  test('TC-224 a second pair during approval is AUTH_TOKEN_INVALID and the 10s timer does not close', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_224_');
    final gate = Completer<PairDecision>();
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      pairApprovalTimeout: const Duration(seconds: 20),
      askApproval: (_) => gate.future,
    );
    final token = Uint8List.fromList(server.token!);
    final phone = Identity.generate();
    final room = await pairRoomId(token);
    final first = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final session = await SecureSession.connect(
      transport: first,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    session.messages.listen((_) {});
    await session.send(AuthMsg(mode: 'pair', token: token, deviceName: 'Phone'));
    await _until(() => server.pendingApproval != null);
    final second = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final other = await SecureSession.connect(
      transport: second,
      identity: Identity.generate(),
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    final messages = <Message>[];
    other.messages.listen(messages.add);
    await other.send(AuthMsg(mode: 'pair', token: token, deviceName: 'Other'));
    await other.closed.timeout(const Duration(seconds: 5));
    expect(messages.whereType<ErrorMsg>().single.code, FdErrorCode.AUTH_TOKEN_INVALID);
    await Future<void>.delayed(const Duration(seconds: 11));
    expect(session.isClosed, isFalse, reason: 'auth timer must be cancelled');
    gate.complete(PairDecision.reject);
    await session.closed.timeout(const Duration(seconds: 5));
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('TC-225 a busy PC rejects a remote pair without a dialog and without keeping the token', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_225_');
    var asked = 0;
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      askApproval: (_) async {
        asked++;
        return PairDecision.allow;
      },
    );
    final other = Identity.generate();
    final lan = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => lan.close(force: true));
    // Occupy the active session through the public LAN listener.
    final connected = Completer<void>();
    // Use the already-bound server port from ServerController.
    final phone = Identity.generate();
    final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
    addTearDown(() => socket.close());
    final active = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: other,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    addTearDown(active.close);
    final inbox = <Message>[];
    active.messages.listen(inbox.add);
    await active.send(AuthMsg(mode: 'pair', token: server.token, deviceName: 'Busy'));
    // LAN pair does not use the approval dialog and consumes the token.
    // Re-read the token after that pair, then open a relay pair while busy.
    await _until(() => server.state == ServerState.connected || inbox.any((m) => m is ErrorMsg));
    if (server.state != ServerState.connected) {
      fail('LAN pair did not become the active session: ${inbox.map((m) => m.type)}');
    }
    final token = Uint8List.fromList(server.token!);
    final guest = await _relay(
      baseUrl: relay.wsBase,
      roomId: await pairRoomId(token),
      role: RelayRole.guest,
    );
    final remote = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    final remoteInbox = <Message>[];
    remote.messages.listen(remoteInbox.add);
    final before = asked;
    final beforeToken = Uint8List.fromList(server.token!);
    await remote.send(AuthMsg(mode: 'pair', token: token, deviceName: 'Remote'));
    await remote.closed.timeout(const Duration(seconds: 5));
    expect(remoteInbox.whereType<ErrorMsg>().single.code, FdErrorCode.SESSION_BUSY);
    expect(guest.closeCode, 4003);
    expect(asked, before, reason: 'no dialog');
    expect(server.token, beforeToken);
    expect(connected.isCompleted, isFalse);
  });

  testWidgets('TC-227 W2 and A3 show the same code and the dialog cannot be dismissed', (tester) async {
    final dir = await _temp('fd_227_');
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/s.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/t.json'))),
      relayBaseUrl: 'ws://127.0.0.1:9',
    );
    server.settings.firewallBannerDismissed = true;
    server.state = ServerState.listening;
    server.deviceId = 'a' * 32;
    server.publicKey = Uint8List(32);
    server.port = 47823;
    server.hosts = const ['192.168.0.12'];
    server.token = randomBytes(16);
    server.tokenExpiry = DateTime.now().add(const Duration(minutes: 4));
    server.pairUri = PairUri(
      deviceId: server.deviceId,
      name: 'PC',
      publicKey: server.publicKey,
      token: server.token!,
      port: server.port,
      hosts: server.hosts,
    );
    server.pendingApproval = const PairRequest(
      deviceName: 'Galaxy S24',
      confirmCode: '4817',
      timeout: Duration(seconds: 30),
    );
    server.approvalSeconds = 27;
    addTearDown(server.dispose);
    await _pump(
      tester,
      Stack(
        children: [
          WindowsMainScreen(controller: server),
          PairApprovalDialog(controller: server, request: server.pendingApproval!),
        ],
      ),
    );
    expect(find.text('Galaxy S24이(가) 다른 네트워크에서 이 PC에 연결하려고 합니다.'), findsOneWidget);
    expect(find.text('4817'), findsWidgets);
    expect(find.text('27초 후 자동으로 거부됩니다'), findsOneWidget);
    expect(find.text('연결 요청을 확인하는 중입니다'), findsOneWidget);
    final opacity = tester.widget<Opacity>(find.byType(Opacity));
    expect(opacity.opacity, 0.3);
    expect(Focus.of(tester.element(find.text('거부'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.text('새 기기 연결 요청'), findsOneWidget);
    await tester.tapAt(const Offset(8, 8));
    await tester.pump();
    expect(find.text('새 기기 연결 요청'), findsOneWidget);
    server.approvalSeconds = 26;
    server.notifyListeners();
    await tester.pump();
    expect(find.text('26초 후 자동으로 거부됩니다'), findsOneWidget);
    server.approvalSeconds = 0;
    server.notifyListeners();
    await tester.pump();
    expect(find.text('0초 후 자동으로 거부됩니다'), findsOneWidget);

    final client = _client(dir);
    client.stage = ConnectStage.approval;
    client.approvalCode = '4817';
    client.approvalSeconds = 27;
    client.state = ConnState.connecting;
    await _pump(tester, ConnectingScreen(controller: client, autoStart: false));
    expect(find.text('PC 화면에서 [허용]을 눌러 주세요'), findsOneWidget);
    expect(find.text('4817'), findsOneWidget);
  });

  test('TC-228 pair-link lifetime and room-kind auth rules', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_228_');
    final gate = Completer<PairDecision>();
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      askApproval: (_) => gate.future,
    );
    final oldToken = Uint8List.fromList(server.token!);
    final oldRoom = await pairRoomId(oldToken);
    final phone = Identity.generate();
    final guest = await _relay(baseUrl: relay.wsBase, roomId: oldRoom, role: RelayRole.guest);
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    session.messages.listen((_) {});
    await session.send(AuthMsg(mode: 'pair', token: oldToken, deviceName: 'Phone'));
    await _until(() => server.pendingApproval != null);
    final inSession = server.pairLink!;
    expect(inSession.state, RoomLinkState.inSession);
    server.token = randomBytes(16);
    await server.relayHub!.setPairToken(server.token);
    expect(server.relayHub!.pairLink!.roomId, isNot(inSession.roomId));
    expect(inSession.removed, isFalse);
    gate.complete(PairDecision.reject);
    await session.closed.timeout(const Duration(seconds: 5));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(inSession.retireAfterSession || inSession.removed, isTrue);

    await server.trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    await server.relayHub!.syncTrusted();
    final trustedRoom = await trustedRoomIdOf(phone, server.publicKey);
    await _until(
      () => server.relayHub!.trustedLinks.any((l) => l.state == RoomLinkState.waiting),
    );
    Future<FdErrorCode> auth(String room, AuthMsg message, Identity who) async {
      final transport = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
      final peer = await SecureSession.connect(
        transport: transport,
        identity: who,
        serverStaticPub: server.publicKey,
        pingInterval: const Duration(hours: 1),
      );
      final inbox = <Message>[];
      peer.messages.listen(inbox.add);
      await peer.send(message);
      await peer.closed.timeout(const Duration(seconds: 5));
      return inbox.whereType<ErrorMsg>().single.code;
    }

    expect(
      await auth(
        trustedRoom,
        AuthMsg(mode: 'pair', token: server.token, deviceName: 'Phone'),
        phone,
      ),
      FdErrorCode.AUTH_TOKEN_INVALID,
    );
    expect(
      await auth(
        await pairRoomId(server.token!),
        AuthMsg(mode: 'resume', deviceName: 'Phone'),
        phone,
      ),
      FdErrorCode.AUTH_TOKEN_INVALID,
    );
    expect(
      await auth(
        trustedRoom,
        AuthMsg(mode: 'resume', deviceName: 'Other'),
        Identity.generate(),
      ),
      FdErrorCode.AUTH_UNKNOWN_DEVICE,
    );
  });

  test('TC-232 role replacement reconnects the host inside the guest wait', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_232_');
    final windows = Identity.generate();
    final phone = Identity.generate();
    final trusted = TrustedDeviceStore(JsonStore(File('${dir.path}/t.json')));
    await trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    final delays = <Duration>[];
    var connects = 0;
    final hub = RelayHub(
      identity: windows,
      baseUrl: relay.wsBase,
      trusted: trusted,
      delay: (duration) async => delays.add(duration),
      connect: ({
        required baseUrl,
        required roomId,
        required role,
        Duration timeout = const Duration(seconds: 10),
      }) {
        connects++;
        return _relay(baseUrl: baseUrl, roomId: roomId, role: role, timeout: timeout);
      },
      onSession: (link, transport, kind) => Completer<void>().future,
    );
    addTearDown(hub.dispose);
    await hub.start();
    final link = hub.trustedLinks.single;
    await _until(() => link.state == RoomLinkState.waiting);
    final room = link.roomId;
    final first = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final firstClosed = first.done;
    await _until(() => link.state == RoomLinkState.inSession);
    final before = connects;
    final started = DateTime.now();
    final second = _relay(
      baseUrl: relay.wsBase,
      roomId: room,
      role: RelayRole.guest,
      timeout: const Duration(seconds: 3),
    );
    await firstClosed.timeout(const Duration(seconds: 2));
    expect(first.closeCode, 4101);
    final guest = await second.timeout(const Duration(seconds: 3));
    addTearDown(guest.close);
    expect(guest.peerPresent, isTrue);
    expect(DateTime.now().difference(started).inMilliseconds, lessThan(3000));
    expect(connects, greaterThan(before));
    expect(delays.where((d) => d >= const Duration(seconds: 1)), isEmpty);
  });

  testWidgets('TC-233 post-auth close codes use the new CONN_LOST text', (tester) async {
    expect(errorText(FdErrorCode.CONN_LOST), _connLost);
    final dir = await _temp('fd_233_');
    final client = _client(dir);
    client.state = ConnState.failed;
    client.failure = FdErrorCode.CONN_LOST;
    await _pump(tester, ConnectingScreen(controller: client, autoStart: false));
    expect(find.text(_connLost), findsOneWidget);
    expect(find.text('CONN_LOST'), findsNothing);

    Future<FdError?> closeWith(int code) async {
      final pairHttp = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => pairHttp.close(force: true));
      final accepted = Completer<WebSocket>();
      pairHttp.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        if (!accepted.isCompleted) accepted.complete(socket);
      });
      final clientSocket = await WebSocket.connect('ws://127.0.0.1:${pairHttp.port}/fd');
      final serverSocket = await accepted.future;
      final identity = Identity.generate();
      final server = await SecureSession.accept(
        transport: WsTransport(serverSocket),
        identity: identity,
      );
      final peer = await SecureSession.connect(
        transport: WsTransport(clientSocket),
        identity: Identity.generate(),
        serverStaticPub: await identity.publicKey(),
      );
      server.markAuthenticated();
      peer.markAuthenticated();
      await server.close(code: code);
      return peer.closed.timeout(const Duration(seconds: 3));
    }

    expect((await closeWith(1000))?.code, anyOf(isNull, FdErrorCode.CONN_LOST));
    expect((await closeWith(4001))?.code, FdErrorCode.AUTH_KEY_MISMATCH);
    expect((await closeWith(4003))?.code, FdErrorCode.SESSION_BUSY);
    expect((await closeWith(4004))?.code, FdErrorCode.AUTH_REVOKED);
    expect(await closeWith(4005), isNull);
    for (final code in [4101, 4102, 4103, 4104, 1009]) {
      expect((await closeWith(code))?.code, FdErrorCode.CONN_LOST, reason: '$code');
    }
  });

  test('TC-241 no host within the injected peer wait is NET_PC_OFFLINE and close 1000', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_241_');
    final client = _client(
      dir,
      relayUrl: relay.wsBase.toString(),
      peerWait: const Duration(milliseconds: 200),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    await client.init();
    final pc = Identity.generate();
    await _remember(client, pc, const ['192.0.2.1'], 9);
    final room = await trustedRoomIdOf(client.identity, await pc.publicKey());
    await client.connectHost(client.trusted.hosts.single);
    expect(client.failure, FdErrorCode.NET_PC_OFFLINE);
    final again = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    addTearDown(again.close);
    expect(again.peerPresent, isFalse);
  });

  test('TC-242 pre-auth close codes follow the relay table', () async {
    final cases = <int, FdErrorCode>{
      4102: FdErrorCode.NET_PC_OFFLINE,
      4104: FdErrorCode.NET_PC_OFFLINE,
      1000: FdErrorCode.NET_PC_OFFLINE,
      1001: FdErrorCode.NET_PC_OFFLINE,
      4101: FdErrorCode.CONN_LOST,
      4103: FdErrorCode.PROTO_BAD_FRAME,
      1009: FdErrorCode.PROTO_BAD_FRAME,
      4003: FdErrorCode.SESSION_BUSY,
      4004: FdErrorCode.AUTH_REVOKED,
    };
    for (final entry in cases.entries) {
      final relay = await FakeRelay.start();
      addTearDown(relay.close);
      final dir = await _temp('fd_242_${entry.key}_');
      final pc = Identity.generate();
      final phone = Identity.generate();
      final room = await trustedRoomIdOf(phone, await pc.publicKey());
      final host = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.host);
      addTearDown(host.close);
      final client = ClientController(
        identity: phone,
        settings: AndroidSettingsStore(JsonStore(File('${dir.path}/s.json'))),
        trusted: TrustedHostStore(JsonStore(File('${dir.path}/h.json'))),
        relayBaseUrl: relay.wsBase.toString(),
        connectRelayFn: ({
          required baseUrl,
          required roomId,
          required role,
          Duration timeout = const Duration(seconds: 10),
        }) async {
          final transport = await _relay(
            baseUrl: baseUrl,
            roomId: roomId,
            role: role,
            timeout: timeout,
          );
          scheduleMicrotask(() => transport.close(entry.key));
          return transport;
        },
        connector: ({
          required identity,
          required hosts,
          required port,
          required serverPublicKey,
        }) =>
            Future<ConnectionResult>.error(const SocketException('refused')),
        lanTimeout: const Duration(milliseconds: 50),
        peerWait: const Duration(milliseconds: 50),
        overallTimeout: const Duration(seconds: 3),
      );
      addTearDown(client.dispose);
      await client.init();
      await _remember(client, pc, const ['192.0.2.1'], 1);
      await client.connectHost(client.trusted.hosts.single);
      expect(client.failure, entry.value, reason: '${entry.key}');
    }
  });

  test('TC-243 the overall timer ends in NET_PC_OFFLINE and pauses during approval', () async {
    final dir = await _temp('fd_243_');
    final hung = _client(
      dir,
      overallTimeout: const Duration(milliseconds: 200),
      lanTimeout: const Duration(seconds: 5),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Completer<ConnectionResult>().future,
    );
    await hung.init();
    final pc = Identity.generate();
    await _remember(hung, pc, const ['192.0.2.1'], 9);
    await hung.connectHost(hung.trusted.hosts.single);
    expect(hung.failure, FdErrorCode.NET_PC_OFFLINE);

    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final gate = Completer<PairDecision>();
    final server = await _server(
      dir,
      relayUrl: relay.wsBase.toString(),
      askApproval: (_) => gate.future,
      pairApprovalTimeout: const Duration(seconds: 5),
    );
    final client = _client(
      dir,
      relayUrl: relay.wsBase.toString(),
      overallTimeout: const Duration(milliseconds: 300),
      pairApprovalTimeout: const Duration(seconds: 2),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    await client.init();
    final pair = PairUri(
      deviceId: server.deviceId,
      name: 'PC',
      publicKey: server.publicKey,
      token: server.token!,
      port: server.port,
      hosts: const ['192.0.2.1'],
    );
    final connecting = client.connectPair(pair);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(client.failure, isNull, reason: 'overall timer pauses while approval is pending');
    expect(client.state, ConnState.connecting);
    gate.complete(PairDecision.reject);
    await connecting;
  });

  testWidgets('TC-244 A3 shows the design strings and not the phase-1 network codes', (tester) async {
    final texts = {
      FdErrorCode.NET_NO_INTERNET:
          '인터넷에 연결되어 있지 않습니다. WiFi나 모바일 데이터를 켠 뒤 다시 시도하세요.',
      FdErrorCode.NET_PC_OFFLINE:
          'PC에 연결할 수 없습니다. PC에서 앱이 실행 중인지 확인하세요.',
      FdErrorCode.RELAY_UNAVAILABLE: '중계 서버에 연결할 수 없습니다. 잠시 후 다시 시도하세요.',
      FdErrorCode.RELAY_QUOTA:
          '오늘 중계 사용량을 모두 썼습니다. PC와 같은 WiFi에서 연결하거나 오전 9시 이후에 다시 시도하세요.',
      FdErrorCode.PAIR_REJECTED: 'PC에서 연결을 거부했습니다.',
      FdErrorCode.PAIR_TIMEOUT: 'PC에서 30초 안에 허용하지 않았습니다. QR을 다시 스캔하세요.',
    };
    final dir = await _temp('fd_244_');
    final client = _client(dir, relayUrl: 'ws://127.0.0.1:9');
    client.state = ConnState.failed;
    await _pump(tester, ConnectingScreen(controller: client, autoStart: false));
    for (final entry in texts.entries) {
      expect(errorText(entry.key), entry.value);
      client.failure = entry.key;
      client.notifyListeners();
      await tester.pump();
      expect(find.text(entry.value), findsOneWidget);
      expect(find.text(entry.key.name), findsNothing);
    }
    expect(find.text(errorText(FdErrorCode.NET_DIFFERENT_NETWORK)), findsNothing);
    expect(find.text(errorText(FdErrorCode.NET_NO_WIFI)), findsNothing);
  });

  testWidgets('TC-245 a LAN success does not call the relay and shows 직접', (tester) async {
    final dir = await _temp('fd_245_');
    final pc = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      if (request.uri.path != '/fd') {
        request.response.statusCode = 404;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      try {
        await SecureSession.accept(transport: WsTransport(socket), identity: pc);
      } catch (_) {}
    });
    var relayCalls = 0;
    final client = ClientController(
      identity: Identity.generate(),
      settings: AndroidSettingsStore(JsonStore(File('${dir.path}/s.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/h.json'))),
      relayBaseUrl: 'ws://127.0.0.1:9',
      connectRelayFn: ({
        required baseUrl,
        required roomId,
        required role,
        Duration timeout = const Duration(seconds: 10),
      }) {
        relayCalls++;
        return _relay(baseUrl: baseUrl, roomId: roomId, role: role, timeout: timeout);
      },
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          connectToHost(
            identity: identity,
            hosts: hosts,
            port: port,
            serverPublicKey: serverPublicKey,
            hostTimeout: const Duration(seconds: 2),
          ),
    );
    addTearDown(client.dispose);
    await client.init();
    await _remember(client, pc, ['127.0.0.1'], http.port);
    await tester.runAsync(() => client.connectHost(client.trusted.hosts.single));
    expect(relayCalls, 0);
    expect(client.route, ConnRoute.lan);
    expect(client.failure, isNull, reason: client.failure?.name);
    client.shareInfo = const ShareInfoMsg(state: ShareState.ready, name: 'Photos');
    client.treeUri = 'content://tree';
    client.storageOk = true;
    await _pump(tester, ReadyScreen(controller: client));
    expect(find.text('중계로 연결됨'), findsNothing);

    final server = ServerController(
      identity: pc,
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/ws.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/wt.json'))),
      relayBaseUrl: 'ws://127.0.0.1:9',
    );
    server.state = ServerState.connected;
    server.connectedName = 'Phone';
    server.sessionRoute = ConnRoute.lan;
    server.settings.firewallBannerDismissed = true;
    addTearDown(server.dispose);
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('직접'), findsOneWidget);
  });

  testWidgets('TC-246 the route badge exists only while connected', (tester) async {
    final dir = await _temp('fd_246_');
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/s.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/t.json'))),
    );
    server.settings.firewallBannerDismissed = true;
    server.state = ServerState.listening;
    addTearDown(server.dispose);
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('직접'), findsNothing);
    expect(find.text('중계'), findsNothing);
    server.state = ServerState.connected;
    server.connectedName = 'Phone';
    server.sessionRoute = ConnRoute.relay;
    server.notifyListeners();
    await tester.pump();
    expect(find.text('중계'), findsOneWidget);
    server.state = ServerState.listening;
    server.sessionRoute = null;
    server.bannerCode = FdErrorCode.CONN_LOST;
    server.notifyListeners();
    await tester.pump();
    expect(find.text('중계'), findsNothing);
    expect(find.text('직접'), findsNothing);
  });

  testWidgets('TC-247 revoke closes the link with 1000 and removes the card', (tester) async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_247_');
    final phone = Identity.generate();
    final server = await _server(dir, relayUrl: relay.wsBase.toString());
    await server.trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Galaxy S24',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    await server.relayHub!.syncTrusted();
    final room = await trustedRoomIdOf(phone, server.publicKey);
    await _until(() => server.relayHub!.trustedLinks.any((l) => l.state == RoomLinkState.waiting));
    final guest = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    final inbox = <Message>[];
    session.messages.listen(inbox.add);
    await session.send(AuthMsg(mode: 'resume', deviceName: 'Galaxy S24'));
    await _until(() => server.state == ServerState.connected);
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('Galaxy S24'), findsWidgets);
    await tester.tap(find.text('해제'));
    await tester.pump();
    await tester.tap(find.text('해제').last);
    await tester.pump();
    final phoneId = await phone.deviceId();
    await tester.runAsync(() async {
      await _until(() => server.trusted.find(phoneId) == null);
    });
    expect(find.text('Galaxy S24'), findsNothing);
    await session.closed.timeout(const Duration(seconds: 5));
    expect(inbox.whereType<ErrorMsg>().map((m) => m.code), contains(FdErrorCode.AUTH_REVOKED));
    expect(guest.closeCode, 4004);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(server.relayHub!.trustedLinks, isEmpty);
  });

  test('TC-248 a revoked guest finds no host and a LAN resume is AUTH_UNKNOWN_DEVICE', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_248_');
    final phone = Identity.generate();
    final server = await _server(dir, relayUrl: relay.wsBase.toString());
    await server.trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    await server.relayHub!.syncTrusted();
    await server.revokeDevice(await phone.deviceId());
    final client = _client(
      dir,
      relayUrl: relay.wsBase.toString(),
      peerWait: const Duration(milliseconds: 200),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    await client.init();
    await _remember(client, server.identity, const ['192.0.2.1'], server.port);
    await client.connectHost(client.trusted.hosts.single);
    expect(client.failure, FdErrorCode.NET_PC_OFFLINE);

    final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
    addTearDown(() => socket.close());
    final session = await SecureSession.connect(
      transport: WsTransport(socket),
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    final inbox = <Message>[];
    session.messages.listen(inbox.add);
    await session.send(AuthMsg(mode: 'resume', deviceName: 'Phone'));
    await session.closed.timeout(const Duration(seconds: 5));
    expect(inbox.whereType<ErrorMsg>().single.code, FdErrorCode.AUTH_UNKNOWN_DEVICE);
  });

  testWidgets('TC-250 hello v=1 raises the version banner on LAN and relay', (tester) async {
    final dir = await _temp('fd_250_');
    final server = await _server(dir, relayUrl: '');
    Future<void> hello(int port) async {
      final socket = await WebSocket.connect('ws://127.0.0.1:$port/fd');
      addTearDown(() => socket.close());
      final text = <String>[];
      socket.listen((event) {
        if (event is String) text.add(event);
      });
      socket.add(jsonEncode({
        'type': 'hello',
        'v': 1,
        'e': b64urlEncode(randomBytes(32)),
        's': b64urlEncode(randomBytes(32)),
      }));
      await socket.done.timeout(const Duration(seconds: 5));
      expect(socket.closeCode, 4002);
      expect(text.join(), contains('PROTO_VERSION'));
    }

    await hello(server.port);
    expect(server.versionBannerVisible, isTrue);
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text(_versionBanner), findsOneWidget);
    expect(find.byType(InfoBanner), findsWidgets);
    await hello(server.port);
    expect(server.versionBannerVisible, isTrue);

    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final relayed = await _server(dir, relayUrl: relay.wsBase.toString());
    final room = await pairRoomId(relayed.token!);
    await _until(() => relayed.pairLink?.state == RoomLinkState.waiting);
    final guest = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    guest.sendText(jsonEncode({
      'type': 'hello',
      'v': 1,
      'e': b64urlEncode(randomBytes(32)),
      's': b64urlEncode(randomBytes(32)),
    }));
    await guest.done.timeout(const Duration(seconds: 5));
    expect(guest.closeCode, 4002);
    expect(relayed.versionBannerVisible, isTrue);
  });

  testWidgets('TC-251 hello_ack v=1 and hello_err are PROTO_VERSION', (tester) async {
    expect(errorText(FdErrorCode.PROTO_VERSION), _protoVersion);
    Future<void> script(Future<void> Function(WebSocket socket) respond) async {
      final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => http.close(force: true));
      http.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((event) {
          if (event is String && event.contains('hello')) unawaited(respond(socket));
        });
      });
      final dir = await _temp('fd_251_');
      final client = _client(
        dir,
        relayUrl: '',
        connector: ({
          required identity,
          required hosts,
          required port,
          required serverPublicKey,
        }) =>
            connectToHost(
              identity: identity,
              hosts: hosts,
              port: port,
              serverPublicKey: serverPublicKey,
            ),
      );
      await client.init();
      final pc = Identity.generate();
      await _remember(client, pc, ['127.0.0.1'], http.port);
      await client.connectHost(client.trusted.hosts.single);
      expect(client.failure, FdErrorCode.PROTO_VERSION);
      await _pump(tester, ConnectingScreen(controller: client, autoStart: false));
      expect(find.text(_protoVersion), findsOneWidget);
    }

    await script((socket) async {
      socket.add(jsonEncode({
        'type': 'hello_ack',
        'v': 1,
        'e': b64urlEncode(randomBytes(32)),
      }));
    });
    await script((socket) async {
      socket.add(jsonEncode({'type': 'hello_err', 'code': 'PROTO_VERSION'}));
      await socket.close(4002);
    });
  });

  testWidgets('TC-252 v=1 is PROTO_VERSION, v=3 is QR_INVALID, generated QR is v=2', (tester) async {
    final pc = Identity.generate();
    final token = randomBytes(16);
    final uri = PairUri(
      deviceId: await pc.deviceId(),
      name: 'PC',
      publicKey: await pc.publicKey(),
      token: token,
      port: 47823,
      hosts: const ['192.168.0.12'],
    );
    expect(uri.encode(), startsWith('fd1://pair?v=2&'));
    expect(() => PairUri.parse(uri.encode().replaceFirst('v=2', 'v=3')), throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.QR_INVALID)));
    expect(() => PairUri.parse(uri.encode().replaceFirst('v=2&', '')), throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.QR_INVALID)));
    final v1 = PairUri.parse(uri.encode().replaceFirst('v=2', 'v=1'));
    expect(v1.token, token);
    final dir = await _temp('fd_252_');
    final client = _client(dir, relayUrl: 'ws://127.0.0.1:9');
    await client.init();
    await client.connectPair(v1);
    expect(client.failure, FdErrorCode.PROTO_VERSION);
    expect(client.failure, isNot(FdErrorCode.QR_INVALID));
    await _pump(tester, ConnectingScreen(controller: client, autoStart: false));
    expect(find.text(_protoVersion), findsOneWidget);
  });

  testWidgets('TC-255 quota is shown on A3 and on the trusted card', (tester) async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    relay.forcedStatus = 503;
    relay.forcedError = 'quota';
    final dir = await _temp('fd_255_');
    final client = _client(
      dir,
      relayUrl: relay.wsBase.toString(),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    await client.init();
    final pc = Identity.generate();
    await _remember(client, pc, const ['192.0.2.1'], 9);
    await client.connectHost(client.trusted.hosts.single);
    expect(client.failure, FdErrorCode.RELAY_QUOTA);
    await _pump(tester, ConnectingScreen(controller: client, autoStart: false));
    expect(find.text(errorText(FdErrorCode.RELAY_QUOTA)), findsOneWidget);

    final windows = Identity.generate();
    final phone = Identity.generate();
    final trusted = TrustedDeviceStore(JsonStore(File('${dir.path}/t.json')));
    await trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Galaxy S24',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    final hub = RelayHub(
      identity: windows,
      baseUrl: relay.wsBase,
      trusted: trusted,
      connect: ({
        required baseUrl,
        required roomId,
        required role,
        Duration timeout = const Duration(seconds: 10),
      }) =>
          _relay(baseUrl: baseUrl, roomId: roomId, role: role, timeout: timeout),
      delay: (duration) async {},
      onSession: (link, transport, kind) async {},
    );
    addTearDown(hub.dispose);
    await hub.start();
    await _until(() => hub.trustedLinks.single.state == RoomLinkState.quota);
    final server = ServerController(
      identity: windows,
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/ws.json'))),
      trusted: trusted,
      relayBaseUrl: relay.wsBase.toString(),
      relayHub: hub,
    );
    server.settings.firewallBannerDismissed = true;
    server.state = ServerState.listening;
    addTearDown(server.dispose);
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('원격 대기 안 됨 · 오늘 중계 사용량을 모두 썼습니다'), findsOneWidget);
  });

  test('TC-256 quota retry is the earlier of next 00:00 UTC+1m and one hour', () async {
    final dir = await _temp('fd_256_');
    final windows = Identity.generate();
    final phone = Identity.generate();
    final trusted = TrustedDeviceStore(JsonStore(File('${dir.path}/t.json')));
    await trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    final delays = <Duration>[];
    final hub = RelayHub(
      identity: windows,
      baseUrl: Uri.parse('ws://127.0.0.1:9'),
      trusted: trusted,
      delay: (duration) async {
        delays.add(duration);
      },
      connect: ({
        required baseUrl,
        required roomId,
        required role,
        Duration timeout = const Duration(seconds: 10),
      }) async =>
          throw const FdError(FdErrorCode.RELAY_QUOTA),
      onSession: (link, transport, kind) async {},
    );
    addTearDown(hub.dispose);
    final before = DateTime.now().toUtc();
    await hub.start();
    await _until(() => delays.isNotEmpty, reason: 'quota delay');
    final midnight = DateTime.utc(before.year, before.month, before.day + 1).add(const Duration(minutes: 1));
    final hour = before.add(const Duration(hours: 1));
    final expected = midnight.isBefore(hour) ? midnight.difference(before) : hour.difference(before);
    final actual = delays.first;
    expect((actual - expected).inSeconds.abs(), lessThan(3));
    expect(hub.trustedLinks.single.state, RoomLinkState.quota);
  });

  testWidgets('TC-281 watchdog expiry paints the transfer failure in the same pump', (tester) async {
    final dir = await _temp('fd_281_');
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/s.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/t.json'))),
    );
    server.settings.firewallBannerDismissed = true;
    server.state = ServerState.transferring;
    server.direction = TransferDirection.pcToPhone;
    server.progress = const TransferProgress(
      doneFiles: 0,
      processedBytes: 1,
      currentReceived: 1,
      skippedFiles: 0,
      failedFiles: 0,
      totalFiles: 1,
      totalBytes: 10,
      bps: 0,
    );
    addTearDown(server.dispose);
    await _pump(tester, WindowsMainScreen(controller: server));
    server.state = ServerState.listening;
    server.bannerCode = FdErrorCode.CONN_LOST;
    server.lastResult = const TransferResult(
      outcome: TransferOutcome.failed,
      ok: 0,
      skipped: 0,
      failed: 1,
      totalBytes: 10,
      duration: Duration.zero,
      failures: [],
      code: FdErrorCode.CONN_LOST,
    );
    server.notifyListeners();
    await tester.pump();
    expect(find.text('대기 중'), findsWidgets);
    expect(find.text('전송 실패'), findsOneWidget);
    expect(find.text(_connLost), findsWidgets);
  });

  test('TC-282 LAN disconnect uses the 13s watchdog and the new CONN_LOST text', () async {
    expect(errorText(FdErrorCode.CONN_LOST), _connLost);
    const scale = 10;
    final timeout = Duration(milliseconds: 13000 ~/ scale);
    final tick = Duration(milliseconds: 500 ~/ scale);
    final identity = Identity.generate();
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final room = await pairRoomId(randomBytes(16));
    final host = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.host);
    final guest = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final watched = await SecureSession.accept(
      transport: host,
      identity: identity,
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: timeout,
      watchdogTick: tick,
    );
    final other = await SecureSession.connect(
      transport: guest,
      identity: Identity.generate(),
      serverStaticPub: await identity.publicKey(),
      pingInterval: const Duration(hours: 1),
      watchdogTimeout: const Duration(seconds: 30),
    );
    watched.markAuthenticated();
    other.markAuthenticated();
    relay.dropFrom.add('guest');
    final started = DateTime.now();
    final error = await watched.closed.timeout(timeout + tick + const Duration(seconds: 2));
    expect(error?.code, FdErrorCode.CONN_LOST);
    expect(DateTime.now().difference(started).inMilliseconds, lessThanOrEqualTo(1500));
  });

  test('TC-283 relay-on resume uses LAN when it works and relay when it does not', () async {
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_283_');
    final pc = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => http.close(force: true));
    http.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      try {
        await SecureSession.accept(transport: WsTransport(socket), identity: pc);
      } catch (_) {}
    });
    var calls = 0;
    final client = ClientController(
      identity: Identity.generate(),
      settings: AndroidSettingsStore(JsonStore(File('${dir.path}/s.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/h.json'))),
      relayBaseUrl: relay.wsBase.toString(),
      connectRelayFn: ({
        required baseUrl,
        required roomId,
        required role,
        Duration timeout = const Duration(seconds: 10),
      }) {
        calls++;
        return _relay(baseUrl: baseUrl, roomId: roomId, role: role, timeout: timeout);
      },
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          connectToHost(
            identity: identity,
            hosts: hosts,
            port: port,
            serverPublicKey: serverPublicKey,
          ),
      overallTimeout: const Duration(seconds: 8),
    );
    addTearDown(client.dispose);
    await client.init();
    await _remember(client, pc, ['127.0.0.1'], http.port);
    final started = DateTime.now();
    await client.connectHost(client.trusted.hosts.single);
    expect(client.route, ConnRoute.lan);
    expect(calls, 0);
    expect(DateTime.now().difference(started).inSeconds, lessThan(10));

    final offline = _client(
      dir,
      relayUrl: relay.wsBase.toString(),
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    await offline.init();
    final windows = Identity.generate();
    await windows.publicKey();
    final server = await _server(dir, relayUrl: relay.wsBase.toString());
    await server.trusted.upsert(TrustedDevice(
      deviceId: await offline.identity.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await offline.identity.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    await server.relayHub!.syncTrusted();
    await _remember(offline, server.identity, const ['192.0.2.1'], 9);
    await offline.connectHost(offline.trusted.hosts.single);
    expect(offline.route, ConnRoute.relay, reason: offline.failure?.name);
  });

  test('TC-290 logs and the E1 report do not keep a 43-character room id', () async {
    final logDir = await _temp('fd_290_');
    await FdLog.init(logDir, minLevel: FdLevel.debug);
    final room = 'A' * 43;
    final url = 'https://relay.example/v1/room/$room?role=guest';
    expect(maskRoomPaths(url), 'https://relay.example/v1/room/***');
    final error = SocketException('Failed host lookup: $url');
    FdLog.error('net', 'error', {
      'msg': error.toString(),
      'stack': '${StackTrace.current}$url',
      'room': room,
    });
    final raw = FdLog.logFile!.readAsStringSync();
    expect(raw.contains(room), isFalse);
    expect(raw.contains('/v1/room/***'), isTrue);
    expect(raw.contains('"room":"***"'), isTrue);
    final report = buildErrorReport(
      env: ReportEnv(
        appVersion: '0.1.0',
        buildMode: 'debug',
        os: 'test',
        generatedAt: DateTime.utc(2026, 11, 24),
      ),
      logLines: raw.split('\n'),
    );
    expect(report.contains(room), isFalse);
  });

  test('TC-291 relay log events use the specified fields and omit secrets', () async {
    final logDir = await _temp('fd_291_');
    await FdLog.init(logDir, minLevel: FdLevel.debug);
    final relay = await FakeRelay.start();
    addTearDown(relay.close);
    final dir = await _temp('fd_291b_');
    final phone = Identity.generate();
    final server = await _server(dir, relayUrl: relay.wsBase.toString());
    await server.trusted.upsert(TrustedDevice(
      deviceId: await phone.deviceId(),
      name: 'Phone',
      publicKey: b64urlEncode(await phone.publicKey()),
      pairedAt: trustedNow(),
      lastSeenAt: trustedNow(),
    ));
    await server.relayHub!.syncTrusted();
    final room = await trustedRoomIdOf(phone, server.publicKey);
    await _until(() => server.relayHub!.trustedLinks.any((l) => l.state == RoomLinkState.waiting));
    final guest = await _relay(baseUrl: relay.wsBase, roomId: room, role: RelayRole.guest);
    final session = await SecureSession.connect(
      transport: guest,
      identity: phone,
      serverStaticPub: server.publicKey,
      pingInterval: const Duration(hours: 1),
    );
    session.messages.listen((_) {});
    await session.send(AuthMsg(mode: 'resume', deviceName: 'Phone'));
    await _until(() => server.state == ServerState.connected);
    final raw = FdLog.logFile!.readAsStringSync();
    expect(raw.contains(room), isFalse);
    expect(raw.contains(b64urlEncode(server.token!)), isFalse);
    final events = raw
        .split('\n')
        .where((line) => line.trim().isNotEmpty)
        .map((line) => jsonDecode(line) as Map<String, dynamic>)
        .toList();
    Map<String, dynamic> dataOf(String ev) {
      final hit = events.lastWhere((e) => e['ev'] == ev, orElse: () => {});
      expect(hit, isNotEmpty, reason: ev);
      return Map<String, dynamic>.from(hit['data'] as Map? ?? {});
    }

    expect(dataOf('relay_connect').keys, containsAll(['role', 'kind']));
    expect(dataOf('relay_ready').keys, contains('peer'));
    expect(events.any((e) => e['ev'] == 'relay_peer_joined'), isTrue);
    expect(dataOf('relay_link').keys, contains('state'));
    expect(dataOf('route').keys, contains('route'));
  });

  testWidgets('TC-292 a disabled relay hides remote copy and never connects', (tester) async {
    expect(kRelayBaseUrl, isEmpty);
    final dir = await _temp('fd_292_');
    var calls = 0;
    final client = ClientController(
      identity: Identity.generate(),
      settings: AndroidSettingsStore(JsonStore(File('${dir.path}/s.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/h.json'))),
      relayBaseUrl: '',
      connectRelayFn: ({
        required baseUrl,
        required roomId,
        required role,
        Duration timeout = const Duration(seconds: 10),
      }) async {
        calls++;
        throw StateError('relay');
      },
      connector: ({
        required identity,
        required hosts,
        required port,
        required serverPublicKey,
      }) =>
          Future<ConnectionResult>.error(const SocketException('refused')),
    );
    addTearDown(client.dispose);
    await client.init();
    final pc = Identity.generate();
    await _remember(client, pc, const ['192.168.0.12'], 9);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/network_info'), (call) async {
      if (call.method == 'wifiIPAddress') return '10.0.0.2';
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('dev.fluttercommunity.plus/network_info'), null);
    });
    await client.connectHost(client.trusted.hosts.single);
    expect(calls, 0);
    expect(client.failure, FdErrorCode.NET_DIFFERENT_NETWORK);
    final server = ServerController(
      identity: pc,
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/ws.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/wt.json'))),
      relayBaseUrl: '',
    );
    server.settings.firewallBannerDismissed = true;
    server.state = ServerState.listening;
    server.pairUri = PairUri(
      deviceId: 'a' * 32,
      name: 'PC',
      publicKey: Uint8List(32),
      token: randomBytes(16),
      port: 47823,
      hosts: const ['192.168.0.12'],
    );
    server.tokenExpiry = DateTime.now().add(const Duration(minutes: 4));
    addTearDown(server.dispose);
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('다른 네트워크에서도 스캔할 수 있습니다'), findsNothing);
    expect(find.textContaining('원격 대기'), findsNothing);
    expect(server.relayHub, isNull);
  });

  test('TC-293 a phase-1 trusted file still produces a room id', () async {
    final phone = Identity.generate();
    final pc = Identity.generate();
    final dir = await _temp('fd_293_');
    final devices = File('${dir.path}/trusted_devices.json');
    final hosts = File('${dir.path}/trusted_hosts.json');
    await devices.writeAsString(jsonEncode({
      'version': 1,
      'devices': [
        {
          'deviceId': await phone.deviceId(),
          'name': 'SM-S921N',
          'publicKey': b64urlEncode(await phone.publicKey()),
          'pairedAt': '2026-11-16T14:40:00.000Z',
          'lastSeenAt': '2026-11-16T14:41:05.000Z',
        },
      ],
    }));
    await hosts.writeAsString(jsonEncode({
      'version': 1,
      'hosts': [
        {
          'deviceId': await pc.deviceId(),
          'name': 'DESKTOP-ABC',
          'publicKey': b64urlEncode(await pc.publicKey()),
          'hosts': ['192.168.0.12'],
          'port': 47823,
          'pairedAt': '2026-11-16T14:40:00.000Z',
          'lastSeenAt': '2026-11-16T14:41:05.000Z',
        },
      ],
    }));
    final deviceStore = TrustedDeviceStore(JsonStore(devices));
    final hostStore = TrustedHostStore(JsonStore(hosts));
    await deviceStore.load();
    await hostStore.load();
    expect(deviceStore.devices.single.publicKey, b64urlEncode(await phone.publicKey()));
    expect(hostStore.hosts.single.hosts, ['192.168.0.12']);
    expect(hostStore.hosts.single.port, 47823);
    final fromFile = await trustedRoomIdOf(pc, b64urlDecode(deviceStore.devices.single.publicKey));
    final direct = await trustedRoomIdOf(pc, await phone.publicKey());
    expect(fromFile, direct);
    expect(fromFile.length, 43);
    final restored = Identity(b64urlDecode(b64urlEncode(pc.privateSeed)));
    expect(await restored.deviceId(), await pc.deviceId());
  });
}
