// 출시 확장 테스트 (설계서 §0.2 ⑭~㉒, §17 / 테스트설계서 §9) - 앱 계층.
// L3 위젯, SAF 가짜 채널, 컨트롤러 루프백. 제품 코드는 공개 API만 사용.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/client_controller.dart';
import 'package:folder_download/android/connector.dart';
import 'package:folder_download/android/saf_dest_store.dart';
import 'package:folder_download/android/saf_file_source.dart';
import 'package:folder_download/android/screens/ready_screen.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';
import 'package:folder_download/common/trusted_store.dart';
import 'package:folder_download/ui/error_text.dart';
import 'package:folder_download/ui/theme.dart';
import 'package:folder_download/windows/main_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:folder_download/windows/server_controller.dart';

Future<Directory> _temp(String prefix) =>
    Directory.systemTemp.createTemp(prefix);

/// flutter_tester에서는 실제 파일/소켓 I/O를 runAsync로 감싸야 한다.
Future<Directory> _tempW(WidgetTester tester, String prefix) async =>
    (await tester.runAsync(() => Directory.systemTemp.createTemp(prefix)))!;

Future<File> _writeW(
        WidgetTester tester, String path, List<int> bytes) async =>
    (await tester.runAsync(() => File(path).writeAsBytes(bytes)))!;

Future<void> _rmW(WidgetTester tester, Directory dir) =>
    tester.runAsync(() => _rm(dir));

Future<void> _rm(Directory dir) async {
  for (var i = 0; i < 8; i++) {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
      return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }
}

Future<void> _wait(bool Function() ready, String reason,
        {Duration timeout = const Duration(seconds: 10)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) fail('timeout: $reason');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

Future<ServerController> _server(Directory dir,
        {String? Function()? defaultReceiveDir}) async {
  final controller = ServerController(
    identity: Identity.generate(),
    settings:
        WindowsSettingsStore(JsonStore(File('${dir.path}/win-settings.json'))),
    trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    hostCandidates: () async => const ['127.0.0.1'],
    defaultReceiveDir: defaultReceiveDir,
  );
  controller.settings.firewallBannerDismissed = true;
  await controller.start();
  expect(controller.state, ServerState.listening,
      reason: '${controller.bindError}');
  return controller;
}

ClientController _client(Directory dir, {HostConnector? connector}) =>
    ClientController(
      identity: Identity.generate(),
      settings: AndroidSettingsStore(JsonStore(File('${dir.path}/settings.json'))),
      trusted: TrustedHostStore(JsonStore(File('${dir.path}/hosts.json'))),
      connector: connector ?? connectToHost,
    );

Future<void> _connected(ClientController client, ServerController server) async {
  final pair = server.pairUri;
  expect(pair, isNotNull, reason: '루프백 QR');
  await client.connectPair(pair!);
  expect(client.state, ConnState.connected, reason: '${client.failure}');
  expect(server.state, ServerState.connected);
}

Future<void> _pump(WidgetTester tester, Widget home) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  return tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(Brightness.light),
      home: home,
    ),
  );
}

bool _hasOnPressed(Object? widget) {
  if (widget == null) return false;
  try {
    // ignore: avoid_dynamic_calls
    (widget as dynamic).onPressed;
    return true;
  } catch (_) {
    return false;
  }
}

bool? _buttonEnabled(WidgetTester tester, String label) {
  final finder = find.ancestor(
    of: find.text(label),
    matching: find.byWidgetPredicate(_hasOnPressed),
  );
  if (finder.evaluate().isEmpty) return null;
  try {
    // material_ui / material 버튼 모두 onPressed를 노출한다(타입 충돌 회피).
    // ignore: avoid_dynamic_calls
    return (tester.widget(finder.first) as dynamic).onPressed != null;
  } catch (_) {
    return null;
  }
}

Future<void> _tapSegment(WidgetTester tester, String label) async {
  final finder = find.byWidgetPredicate(
    (widget) => widget is RichText && widget.text.toPlainText() == label,
  );
  expect(finder, findsOneWidget, reason: '세그먼트 $label');
  await tester.tap(finder);
  await tester.pump();
}

Future<File> _write(String path, List<int> bytes) =>
    File(path).writeAsBytes(bytes);

List<String> _filesUnder(Directory dir) => dir
    .listSync(recursive: true)
    .whereType<File>()
    .map((f) => f.path.substring(dir.path.length + 1))
    .toList();

class _RawLink {
  _RawLink(this.socket, this.session);

  final WebSocket socket;
  final SecureSession session;
  final List<Message> inbox = <Message>[];

  bool has(bool Function(Message) matches) => inbox.any(matches);
}

Future<_RawLink> _rawToServer(ServerController server,
        {Identity? identity, required String mode, Uint8List? token}) async {
  final socket = await WebSocket.connect('ws://127.0.0.1:${server.port}/fd');
  final session = await SecureSession.connect(
    transport: WsTransport(socket),
    identity: identity ?? Identity.generate(),
    serverStaticPub: server.publicKey,
  );
  final link = _RawLink(socket, session);
  session.messages.listen(link.inbox.add);
  await session.send(
      AuthMsg(mode: mode, token: token, deviceName: 'Pixel 8'));
  return link;
}

/// SAF 읽기/쓰기를 흉내 내는 주입용 API(§17.10).
class _FakeSafApi implements SafSourceApi {
  _FakeSafApi({
    Map<String, List<Map<String, dynamic>>>? children,
    Map<String, Map<String, dynamic>>? docs,
    this.pendingRead,
    List<List<int>>? readChunks,
  })  : children = children ?? const {},
        docs = docs ?? const {},
        readChunks = readChunks ?? const [];

  final Map<String, List<Map<String, dynamic>>> children;
  final Map<String, Map<String, dynamic>> docs;
  final Completer<Uint8List>? pendingRead;
  final List<List<int>> readChunks;
  final List<int> closedHandles = <int>[];
  int _readIndex = 0;

  @override
  Future<List<Map<String, dynamic>>> childDocs(String parentDocUri) async =>
      children[parentDocUri] ?? const [];

  @override
  Future<Map<String, dynamic>?> queryDoc(String docUri) async => docs[docUri];

  @override
  Future<String> sha256(String docUri) async => 'hash';

  @override
  Future<int> openRead(String docUri) async => 1;

  @override
  Future<Uint8List> read(int handle, int max) async {
    if (pendingRead != null) return pendingRead!.future;
    if (_readIndex < readChunks.length) {
      return Uint8List.fromList(readChunks[_readIndex++]);
    }
    return Uint8List(0);
  }

  @override
  Future<void> closeRead(int handle) async => closedHandles.add(handle);
}

Map<String, dynamic> _doc(String name, String uri,
        {bool isDir = false, int size = 0, bool virtual = false}) =>
    {
      'name': name,
      'uri': uri,
      'isDir': isDir,
      'size': size,
      'virtual': virtual,
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // flutter_tester에는 WakelockPlus 플랫폼 구현이 없다(전송 시작 시 호출됨).
  // Pigeon BasicMessageChannel 응답은 StandardMessageCodec로 인코딩한다.
  const wakelockToggle =
      'dev.flutter.pigeon.wakelock_plus_platform_interface.WakelockPlusApi.toggle';
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(
      wakelockToggle,
      (message) async =>
          const StandardMessageCodec().encodeMessage(<Object?>[null]),
    );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler(wakelockToggle, null);
  });

  testWidgets('TC-113 W1 send-items card shows files, stats and picker buttons',
      (tester) async {
    final dir = await _tempW(tester, 'fd_tc113_');
    addTearDown(() => _rmW(tester, dir));
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    );
    addTearDown(server.dispose);
    final files = <String>[];
    for (var i = 0; i < 4; i++) {
      files.add((await _writeW(tester, '${dir.path}/f$i.txt', utf8.encode('x'))).path);
    }
    await tester.runAsync(
        () => server.sender.setSource(LocalFilesSource(files)));
    expect(server.sender.shareInfo.kind, ShareKind.files);
    expect(server.sender.shareInfo.name, isNull);
    expect(server.sender.shareInfo.dirs, 0);

    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('보낼 항목'), findsOneWidget);
    expect(find.text('선택한 파일 4개'), findsOneWidget);
    expect(find.textContaining('파일 4개'), findsWidgets);
    expect(find.textContaining('외 1개'), findsOneWidget);
    expect(find.text('폴더 선택'), findsOneWidget);
    expect(find.text('파일 선택'), findsOneWidget);
  });

  testWidgets('TC-113 a share_info without kind is read as folder',
      (tester) async {
    final json = {
      'type': 'share_info',
      'shareId': 's',
      'name': 'Folder',
      'state': 'ready',
      'files': 2,
      'dirs': 1,
      'bytes': 10,
      'excluded': 0,
    };
    final decoded = decodeControlJson(json) as ShareInfoMsg;
    expect(decoded.kind, ShareKind.folder);
    final filesDecoded = decodeControlJson(<String, dynamic>{
      ...json,
      'kind': 'files',
      'name': null,
      'dirs': 0,
    }) as ShareInfoMsg;
    expect(filesDecoded.kind, ShareKind.files);
    expect(filesDecoded.name, isNull);
  });

  testWidgets('TC-117 A4 import card labels a files share as PC 항목',
      (tester) async {
    final dir = await _tempW(tester, 'fd_tc117_');
    addTearDown(() => _rmW(tester, dir));
    final client = _client(dir);
    addTearDown(client.dispose);
    client.state = ConnState.connected;
    client.hostName = 'DESKTOP-PC';
    client.hostDeviceId = 'a' * 32;
    client.shareInfo = ShareInfoMsg(
      shareId: 's',
      state: ShareState.ready,
      files: 3,
      bytes: 4096,
      kind: ShareKind.files,
    );
    client.treeUri = 'content://tree/Pictures';
    client.treeLabel = '내장 저장공간/Pictures';
    client.storageOk = true;
    client.freeBytes = 48 * 1024 * 1024 * 1024;

    await _pump(tester, ReadyScreen(controller: client));
    expect(find.text('PC 항목'), findsOneWidget);
    expect(find.text('선택한 파일 3개'), findsOneWidget);
    expect(find.textContaining('파일 3개'), findsWidgets);
    expect(find.text('내장 저장공간/Pictures'), findsWidgets);
  });

  test('TC-120 receiveDir defaults, injection and persistence', () async {
    final dir = await _temp('fd_tc120_');
    addTearDown(() => _rm(dir));
    final store = JsonStore(File('${dir.path}/settings.json'));
    final settings = WindowsSettingsStore(store);
    await settings.load();
    expect(settings.receiveDir, isNull);
    settings.receiveDir = '${dir.path}/received';
    await settings.save();
    final reloaded = WindowsSettingsStore(store);
    await reloaded.load();
    expect(reloaded.receiveDir, '${dir.path}/received');

    final injected = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
      defaultReceiveDir: () => '${dir.path}/injected',
    );
    addTearDown(injected.dispose);
    expect(injected.receiveDir, '${dir.path}/injected');

    final fallback = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win2.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted2.json'))),
    );
    addTearDown(fallback.dispose);
    final home = Platform.environment['USERPROFILE'];
    if (home != null && home.isNotEmpty) {
      expect(
        fallback.receiveDir,
        '$home${Platform.pathSeparator}Downloads'
        '${Platform.pathSeparator}FolderDownload',
      );
    } else {
      // ubuntu CI에는 USERPROFILE이 없다(§17.4). 대체 경로가 비어 있지 않아야 한다.
      expect(fallback.receiveDir, isNotEmpty);
    }
  });

  testWidgets('TC-120/TC-121 W1 receive card is shown while idle',
      (tester) async {
    final dir = await _tempW(tester, 'fd_tc121_');
    addTearDown(() => _rmW(tester, dir));
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    );
    addTearDown(server.dispose);
    server.settings.firewallBannerDismissed = true;
    server.settings.receiveDir = '${dir.path}/received';

    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('받는 위치'), findsOneWidget);
    expect(find.text(server.receiveDir), findsOneWidget);
    expect(find.text('휴대폰에서 보낸 항목이 여기에 저장됩니다'), findsOneWidget);
    expect(find.text('열기'), findsOneWidget);
    expect(find.text('변경'), findsOneWidget);
    expect(_buttonEnabled(tester, '변경'), isTrue);

    for (final direction in [
      TransferDirection.pcToPhone,
      TransferDirection.phoneToPc,
    ]) {
      server.state = ServerState.transferring;
      server.direction = direction;
      server.notifyListeners();
      await tester.pump();
      expect(_buttonEnabled(tester, '변경'), isFalse,
          reason: '전송 중에는 방향 무관하게 변경 잠금: ${direction.name}');
      expect(_buttonEnabled(tester, '열기'), isTrue);
    }
    server.state = ServerState.connected;
    server.notifyListeners();
    await tester.pump();
    expect(_buttonEnabled(tester, '변경'), isTrue);
  });

  test('TC-122 an unusable receive folder is rejected, not saved', () async {
    final dir = await _temp('fd_tc122_');
    addTearDown(() => _rm(dir));
    final blocker = await _write('${dir.path}/not-a-dir', const [1]);
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    );
    addTearDown(server.dispose);
    await server.setReceiveDir('${blocker.path}/child');
    expect(server.settings.receiveDir, isNull);
    expect(server.receiveDirError, isNotNull);
  });

  test('TC-134 SafTreeSource scan order, exclusions and NFC duplicates',
      () async {
    final api = _FakeSafApi(children: {
      'tree:root': [
        _doc('b.txt', 'doc:b', size: 1),
        _doc('a', 'doc:a', isDir: true),
        _doc('X.txt', 'doc:x1', size: 2),
        _doc('x.txt', 'doc:x2', size: 0),
        _doc('Thumbs.db', 'doc:thumb', size: 3),
        _doc('desktop.ini', 'doc:desk', size: 3),
        _doc('bad:name.txt', 'doc:bad', size: 4),
        _doc('cloud.doc', 'doc:cloud', size: -1),
        _doc('virt.doc', 'doc:virt', size: 5, virtual: true),
        _doc('\u00e9.txt', 'doc:nfc', size: 1),
        _doc('e\u0301.txt', 'doc:nfd', size: 1),
      ],
      'doc:a': [_doc('child', 'doc:child', size: 1)],
    });
    final source = SafTreeSource(
      treeUri: 'tree:root',
      label: '내장 저장공간/DCIM/Camera',
      api: api,
    );
    final scan = await source.scan();
    expect(source.rootName, 'Camera');
    expect(source.kind, ShareKind.folder);
    expect(scan.dirs, 1);
    // NFC 겹침은 번호 처리(제외 아님). 제외는 Thumbs/desktop/금지문자/unknown/virtual.
    expect(scan.excluded, 5);
    expect(scan.entries.map((e) => e.p).toList(), [
      'b.txt',
      'X.txt',
      'x (1).txt',
      '\u00e9.txt',
      '\u00e9 (1).txt',
      'a',
      'a/child',
    ]);
    expect(scan.entries.map((e) => e.i).toList(), [1, 2, 3, 4, 5, 6, 7]);
  });

  test('TC-135 SafTreeSource.openRead streams chunks then closes the handle',
      () async {
    final api = _FakeSafApi(
      children: {
        'tree:root': [_doc('a.txt', 'doc:a', size: 5)],
      },
      readChunks: [utf8.encode('hel'), utf8.encode('lo')],
    );
    final source = SafTreeSource(
        treeUri: 'tree:root', label: 'Camera', api: api);
    final scan = await source.scan();
    final bytes = <int>[];
    await for (final chunk in source.openRead(scan.entries.first.i)) {
      bytes.addAll(chunk);
    }
    expect(bytes, utf8.encode('hello'));
    expect(api.closedHandles, [1]);
  });

  test('TC-135 a stalled cloud read is reported as FILE_READ_FAILED', () async {
    final api = _FakeSafApi(
      children: {'tree:root': [_doc('cloud.txt', 'doc:cloud', size: 5)]},
      pendingRead: Completer<Uint8List>(),
    );
    final source = SafTreeSource(
        treeUri: 'tree:root', label: 'Camera', api: api);

    // Sender 계층에서 30초 제한이 file_error로 바뀌는지 확인한다(§17.11-4).
    final identity = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final accepted = Completer<SecureSession>();
    http.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      final session = await SecureSession.accept(
          transport: WsTransport(ws), identity: identity);
      session.messages.listen((message) async {
        if (message is AuthMsg) {
          session.markAuthenticated();
          await session.send(AuthOk(
            deviceId: await identity.deviceId(),
            deviceName: 'PC',
            hosts: const ['127.0.0.1'],
            port: http.port,
          ));
        }
      });
      if (!accepted.isCompleted) accepted.complete(session);
    });
    addTearDown(() => http.close(force: true));
    final peer = await SecureSession.connect(
      transport:
          WsTransport(await WebSocket.connect('ws://127.0.0.1:${http.port}/fd')),
      identity: Identity.generate(),
      serverStaticPub: await identity.publicKey(),
    );
    addTearDown(peer.close);
    final auth = peer.messages.firstWhere((m) => m is AuthOk).timeout(
          const Duration(seconds: 5),
        );
    await peer.send(AuthMsg(
        mode: 'pair', token: randomBytes(16), deviceName: 'Phone'));
    await auth;
    peer.markAuthenticated();
    final phoneSession = await accepted.future;

    final sender = Sender(announceShareInfo: false, requireOffer: true);
    // SAF 소스의 매니페스트에는 로컬 경로가 없다(§17.5). absPath를 붙여
    // Sender의 조기 실패를 우회하면 이 테스트는 제품 버그를 놓친다.
    await sender.setSource(source);
    sender.bind(phoneSession);
    sender.openOffer();
    final info = sender.shareInfo;
    final inbox = <Message>[];
    peer.messages.listen(inbox.add);

    await phoneSession.send(SendOffer(
      shareId: info.shareId ?? '',
      kind: info.kind,
      files: info.files,
      bytes: info.bytes,
    ));
    await _wait(() => inbox.any((m) => m is SendOffer), 'send_offer');
    await peer.send(const ManifestReq());
    await _wait(() => inbox.any((m) => m is ManifestPage), 'manifest_page');
    final at = DateTime.now();
    // 수신侧는 offer가 아니라 매니페스트의 shareId를 쓴다(§17.11-9).
    final page = inbox.whereType<ManifestPage>().first;
    await peer.send(TransferBegin(
        shareId: page.shareId, files: info.files, bytes: info.bytes));
    await peer.send(FileReq(shareId: page.shareId, i: page.entries.first.i));
    try {
      await _wait(
        () => inbox.any((m) => m is FileErrorMsg),
        'file_error',
        timeout: const Duration(seconds: 35),
      );
    } catch (_) {
      // §17.11-4: 30초가 지나면 file_error FILE_READ_FAILED가 와야 한다.
      rethrow;
    }
    expect(inbox.whereType<FileErrorMsg>().last.code,
        FdErrorCode.FILE_READ_FAILED);
    expect(DateTime.now().difference(at).inMilliseconds,
        greaterThanOrEqualTo(29000));
    expect(api.closedHandles, [1]);
  }, timeout: const Timeout(Duration(seconds: 55)));

  test('TC-138 SafFilesSource re-queries, excludes and numbers duplicates',
      () async {
    final api = _FakeSafApi(docs: {
      'doc:1': _doc('note.txt', 'doc:1', size: 3),
      'doc:2': _doc('Note.txt', 'doc:2', size: 4),
      'doc:3': _doc('gone.txt', 'doc:3', size: 5, virtual: true),
      'doc:4': _doc('unknown.txt', 'doc:4', size: -1),
    });
    final source = SafFilesSource(
      const [
        PickedDoc(uri: 'doc:1', name: 'note.txt', size: 3),
        PickedDoc(uri: 'doc:2', name: 'Note.txt', size: 4),
        PickedDoc(uri: 'doc:3', name: 'gone.txt', size: 5),
        PickedDoc(uri: 'doc:4', name: 'unknown.txt', size: 5),
        PickedDoc(uri: 'doc:missing', name: 'missing.txt', size: 1),
      ],
      api: api,
    );
    final scan = await source.scan();
    expect(source.kind, ShareKind.files);
    expect(source.rootName, '');
    expect(scan.dirs, 0);
    expect(scan.excluded, 3);
    expect(scan.entries.map((e) => e.p).toList(), ['Note.txt', 'note (1).txt']);

    final empty = Sender();
    await empty.setSource(SafFilesSource(
      const [PickedDoc(uri: 'doc:missing', name: 'x', size: 1)],
      api: api,
    ));
    expect(empty.state, ShareState.error, reason: '§17.11-8');
  });

  testWidgets('TC-139 A4 send tab gates the send button while waiting',
      (tester) async {
    final dir = await _tempW(tester, 'fd_tc139_');
    addTearDown(() => _rmW(tester, dir));
    final client = _client(dir);
    addTearDown(client.dispose);
    client.state = ConnState.connected;
    client.hostName = 'DESKTOP-PC';
    await _pump(tester, ReadyScreen(controller: client));
    await _tapSegment(tester, '보내기');
    expect(find.text('PC로 보낼 폴더나 파일을 선택하세요'), findsOneWidget);
    expect(find.text('폴더 선택'), findsOneWidget);
    expect(find.text('파일 선택'), findsOneWidget);

    // 수락 대기 중에는 버튼 안 스피너와 탭 전환 비활성.
    client.offerPending = true;
    client.notifyListeners();
    await tester.pump();
    expect(find.text('보내는 중…'), findsOneWidget);
    await _tapSegment(tester, '가져오기');
    expect(find.text('보내는 중…'), findsOneWidget,
        reason: '§17.7 수락 대기 중에는 탭 전환 비활성');
    client.offerPending = false;
    client.notifyListeners();
    await tester.pump();

    final a = await _writeW(tester, '${dir.path}/a.txt', utf8.encode('a'));
    final b = await _writeW(tester, '${dir.path}/b.txt', utf8.encode('bb'));
    await tester.runAsync(() => client.sender
        .setSource(LocalFilesSource([a.path, b.path, '${dir.path}/gone'])));
    await tester.pump();
    expect(find.text('선택한 파일 2개'), findsOneWidget);
    expect(find.textContaining('제외 1개'), findsOneWidget);
    expect(find.text('보내기'), findsWidgets);

    // 스캔 중: 통계 대신 계산 중…
    final gate = Completer<ScanResult>();
    final scanning = _HangingSource(gate.future);
    unawaited(client.sender.setSource(scanning));
    await tester.pump();
    expect(find.text('계산 중…'), findsOneWidget);
    gate.complete(const ScanResult(
      rootName: '',
      entries: [],
      files: 0,
      dirs: 0,
      bytes: 0,
      excluded: 0,
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  });

  test('TC-140 ClientController updates progress during a phone→PC transfer',
      () async {
    final dir = await _temp('fd_tc140_');
    addTearDown(() => _rm(dir));
    final server = await _server(dir);
    addTearDown(server.dispose);
    final receive = '${dir.path}/received';
    await server.setReceiveDir(receive);
    final client = _client(dir);
    addTearDown(client.disconnect);
    await _connected(client, server);

    // 500 ms progress 주기가 최소 2회 돌도록 충분히 큰 파일.
    final chunk = Uint8List(512 * 1024);
    final out = await File('${dir.path}/big.bin').open(mode: FileMode.write);
    for (var i = 0; i < 16; i++) {
      await out.writeFrom(chunk);
    }
    await out.close();
    await client.sender.setSource(LocalFilesSource(['${dir.path}/big.bin']));
    expect(client.sender.state, ShareState.ready);
    final observed = <TransferProgress>[];
    client.addListener(() {
      if (client.progress != null) observed.add(client.progress!);
    });

    final error = await client.beginSend().timeout(const Duration(seconds: 10));
    expect(error, isNull, reason: 'offer 수락');
    final result = await client.sendFuture!.timeout(const Duration(seconds: 30));
    expect(result.outcome, TransferOutcome.completed, reason: '${result.code}');
    expect(observed, isNotEmpty, reason: 'Android progress 갱신');
    expect(observed.last.totalBytes, greaterThan(0));
    expect(client.result?.outcome, TransferOutcome.completed);
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('TC-141 W1 shows direction badges and the reverse open action',
      (tester) async {
    final dir = await _tempW(tester, 'fd_tc141_');
    addTearDown(() => _rmW(tester, dir));
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    );
    addTearDown(server.dispose);
    server.settings.firewallBannerDismissed = true;
    server.settings.receiveDir = '${dir.path}/received';

    server.state = ServerState.transferring;
    server.direction = TransferDirection.pcToPhone;
    server.progress = const TransferProgress(
      totalFiles: 2,
      totalBytes: 100,
      doneFiles: 1,
      skippedFiles: 0,
      failedFiles: 0,
      processedBytes: 50,
      currentReceived: 0,
      bps: 10,
    );
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('PC → 휴대폰'), findsOneWidget);

    server.direction = TransferDirection.phoneToPc;
    server.notifyListeners();
    await tester.pump();
    expect(find.text('휴대폰 → PC'), findsOneWidget);

    server.state = ServerState.connected;
    server.direction = TransferDirection.phoneToPc;
    server.lastResult = const TransferResult(
      outcome: TransferOutcome.completed,
      ok: 1,
      skipped: 0,
      failed: 0,
      totalBytes: 100,
      duration: Duration(seconds: 1),
      failures: [],
    );
    server.notifyListeners();
    await tester.pump();
    expect(find.text('받는 위치 열기'), findsOneWidget);
  });

  test('TC-142 a dropped phone socket leaves CONN_LOST and no temp file',
      () async {
    final dir = await _temp('fd_tc142_');
    addTearDown(() => _rm(dir));
    final receive = Directory('${dir.path}/received')..createSync();
    final server = await _server(
        dir, defaultReceiveDir: () => receive.path);
    addTearDown(server.dispose);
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
    await _wait(() => server.state == ServerState.connected, 'connected');

    final sourceFile = await _write('${dir.path}/big.bin', Uint8List(2 * 1024 * 1024));
    final sender = Sender(announceShareInfo: false, requireOffer: true);
    // 느린 소스로 2 MiB가 끊김보다 먼저 끝나지 않게 해 '전송 중 끊김'을 고정한다.
    await sender.setSource(_SlowReadSource(LocalFilesSource([sourceFile.path])));
    sender.bind(session);
    sender.openOffer();
    final offer = sender.shareInfo;
    await session.send(SendOffer(
      shareId: offer.shareId ?? '',
      kind: offer.kind,
      files: offer.files,
      dirs: offer.dirs,
      bytes: offer.bytes,
    ));
    await _wait(() => server.state == ServerState.transferring, 'transferring');

    // §17.6-4/§17.7: listening으로 전이되는 순간 전송 카드에 이미
    // "전송 실패" + CONN_LOST가 보여야 한다(결과가 먼저 기록되어야 함).
    TransferResult? resultAtListening;
    var listeningSeen = false;
    server.addListener(() {
      if (!listeningSeen && server.state == ServerState.listening) {
        listeningSeen = true;
        resultAtListening = server.lastResult;
      }
    });
    await socket.close();
    await _wait(() => listeningSeen, 'listening',
        timeout: const Duration(seconds: 20));
    // §0.2 ⑲의 15초 안에 결과가 기록되는지도 함께 확인한다(결과 누락 방지).
    await _wait(() => server.lastResult != null, 'lastResult',
        timeout: const Duration(seconds: 15));
    expect(server.lastResult?.code, FdErrorCode.CONN_LOST);
    expect(_filesUnder(receive).where((p) => p.contains('.fdtmp-')), isEmpty);
    expect(resultAtListening?.code, FdErrorCode.CONN_LOST,
        reason: 'listening 전이 시점에 lastResult가 null이면 전송 카드가 '
            '"전송 실패"+CONN_LOST를 표시할 수 없다(§17.6-4, §17.7)');
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('TC-142 W1 shows CONN_LOST after a reverse disconnect',
      (tester) async {
    final dir = await _tempW(tester, 'fd_tc142w_');
    addTearDown(() => _rmW(tester, dir));
    final server = ServerController(
      identity: Identity.generate(),
      settings: WindowsSettingsStore(JsonStore(File('${dir.path}/win.json'))),
      trusted: TrustedDeviceStore(JsonStore(File('${dir.path}/trusted.json'))),
    );
    addTearDown(server.dispose);
    server.settings.firewallBannerDismissed = true;
    server.state = ServerState.listening;
    server.bannerCode = FdErrorCode.CONN_LOST;
    server.lastResult = const TransferResult(
      outcome: TransferOutcome.failed,
      ok: 0,
      skipped: 0,
      failed: 1,
      totalBytes: 0,
      duration: Duration(seconds: 1),
      failures: [],
      code: FdErrorCode.CONN_LOST,
    );
    await _pump(tester, WindowsMainScreen(controller: server));
    expect(find.text('전송 실패'), findsOneWidget);
    expect(find.text(errorText(FdErrorCode.CONN_LOST)), findsWidgets);
  });

  test('TC-143 closing the server during the offer fails the phone', () async {
    final dir = await _temp('fd_tc143_');
    addTearDown(() => _rm(dir));
    final server = await _server(dir);
    final client = _client(dir);
    addTearDown(client.disconnect);
    await _connected(client, server);
    final file = await _write('${dir.path}/a.txt', utf8.encode('a'));
    await client.sender.setSource(LocalFilesSource([file.path]));
    final sending = client.beginSend();
    await _wait(() => client.offerPending, 'offerPending');
    server.dispose();
    await sending.timeout(const Duration(seconds: 15));
    await _wait(() => client.state == ConnState.failed, 'failed',
        timeout: const Duration(seconds: 15));
    expect(client.failure, FdErrorCode.CONN_LOST);
  }, timeout: const Timeout(Duration(seconds: 45)));

  test('TC-147 cancel_req leaves the received files and reports cancelled',
      () async {
    final dir = await _temp('fd_tc147_');
    addTearDown(() => _rm(dir));
    final receive = Directory('${dir.path}/received')..createSync();
    final server = await _server(
        dir, defaultReceiveDir: () => receive.path);
    addTearDown(server.dispose);
    final client = _client(dir);
    addTearDown(client.disconnect);
    await _connected(client, server);
    final chunk = Uint8List(256 * 1024);
    final out = await File('${dir.path}/big.bin').open(mode: FileMode.write);
    for (var i = 0; i < 8; i++) {
      await out.writeFrom(chunk);
    }
    await out.close();
    await client.sender.setSource(LocalFilesSource(['${dir.path}/big.bin']));
    await client.beginSend().timeout(const Duration(seconds: 10));
    await _wait(() => server.state == ServerState.transferring, 'transferring');
    await client.cancelSend();
    await _wait(() => server.lastResult?.outcome == TransferOutcome.cancelled,
        'server cancelled', timeout: const Duration(seconds: 15));
    expect(server.lastResultNote, contains('휴대폰에서 전송을 취소했습니다'));
    expect(_filesUnder(receive).where((p) => p.contains('.fdtmp-')), isEmpty);
    final result = await client.sendFuture!.timeout(const Duration(seconds: 15));
    expect(result.outcome, TransferOutcome.cancelled);
  }, timeout: const Timeout(Duration(seconds: 60)));

  testWidgets('TC-151 SAF temp cleanup removes only the exact pattern',
      (tester) async {
    const channel = MethodChannel('fd/saf');
    final deleted = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'childDocs') {
        return [
          _doc('.fdtmp-12-a1b2c3', 'content://tmp-own'),
          _doc('.fdtmp-note.txt', 'content://tmp-user'),
          _doc('.fdtmp-3-abcdef', 'content://tmp-dir', isDir: true),
        ];
      }
      if (call.method == 'delete') {
        deleted.add('${call.arguments}');
        return null;
      }
      return null;
    });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
    final store = SafDestStore('content://tree');
    await store.useBaseAsRoot();
    await store.stat('probe.txt');
    expect(deleted, unorderedEquals(['content://tmp-own']));
  });

  test('TC-152 send_offer refusals keep the session alive', () async {
    final dir = await _temp('fd_tc152_');
    addTearDown(() => _rm(dir));
    final server = await _server(dir);
    addTearDown(server.dispose);
    final link = await _rawToServer(
      server,
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
    );
    addTearDown(link.session.close);
    await _wait(() => server.state == ServerState.connected, 'connected');

    server.state = ServerState.transferring;
    await link.session.send(const SendOffer(
      shareId: 'x',
      kind: ShareKind.folder,
      name: 'Phone',
      files: 1,
    ));
    await _wait(() => link.has((m) => m is ErrorMsg), 'RECV_BUSY');
    expect(link.inbox.whereType<ErrorMsg>().last.code, FdErrorCode.RECV_BUSY);
    expect(server.state, ServerState.transferring, reason: '세션 유지');
  });

  test('TC-152 an unwritable receive dir refuses the offer', () async {
    final dir = await _temp('fd_tc152b_');
    addTearDown(() => _rm(dir));
    final blocker = await _write('${dir.path}/blocker', const [1]);
    final server = await _server(
        dir, defaultReceiveDir: () => '${blocker.path}/child');
    addTearDown(server.dispose);
    final link = await _rawToServer(
      server,
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
    );
    addTearDown(link.session.close);
    await _wait(() => server.state == ServerState.connected, 'connected');
    await link.session.send(const SendOffer(
      shareId: 'x',
      kind: ShareKind.files,
      files: 1,
    ));
    await _wait(() => link.has((m) => m is ErrorMsg), 'RECV_DIR_UNAVAILABLE');
    expect(link.inbox.whereType<ErrorMsg>().last.code,
        FdErrorCode.RECV_DIR_UNAVAILABLE);
    expect(server.state, ServerState.connected, reason: '세션 유지');
  });

  test('TC-152 unknown offer kind closes with PROTO_BAD_FRAME',
      skip: '테스트 불가: 주입 지점 없음 (Message가 sealed라 알 수 없는 kind 문자열을 담은 send_offer 프레임을 보낼 공개 API가 없음)',
      () async {});

  test('TC-153 no offer response ends with RECV_NO_RESPONSE after 10 s',
      () async {
    final dir = await _temp('fd_tc153_');
    addTearDown(() => _rm(dir));
    final identity = Identity.generate();
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final token = randomBytes(16);
    final accepted = Completer<SecureSession>();
    http.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      final session = await SecureSession.accept(
        transport: WsTransport(ws),
        identity: identity,
      );
      session.messages.listen((message) async {
        if (message is AuthMsg) {
          session.markAuthenticated();
          await session.send(AuthOk(
            deviceId: await identity.deviceId(),
            deviceName: 'PC',
            hosts: const ['127.0.0.1'],
            port: http.port,
          ));
        }
        // send_offer를 일부러 무시한다.
      });
      if (!accepted.isCompleted) accepted.complete(session);
    });
    addTearDown(() async {
      await (await accepted.future).close();
      await http.close(force: true);
    });
    final pair = PairUri(
      deviceId: await identity.deviceId(),
      name: 'PC',
      publicKey: await identity.publicKey(),
      token: token,
      port: http.port,
      hosts: const ['127.0.0.1'],
    );
    final client = _client(dir, connector: ({
      required Identity identity,
      required List<String> hosts,
      required int port,
      required Uint8List serverPublicKey,
    }) async {
      final socket = await WebSocket.connect('ws://127.0.0.1:$port/fd');
      return ConnectionResult(
        session: await SecureSession.connect(
          transport: WsTransport(socket),
          identity: identity,
          serverStaticPub: serverPublicKey,
        ),
        host: '127.0.0.1',
      );
    });
    addTearDown(client.disconnect);
    await client.connectPair(pair);
    expect(client.state, ConnState.connected, reason: '${client.failure}');
    final file = await _write('${dir.path}/a.txt', utf8.encode('a'));
    await client.sender.setSource(LocalFilesSource([file.path]));

    final started = DateTime.now();
    final code = await client.beginSend().timeout(const Duration(seconds: 12));
    expect(code, FdErrorCode.RECV_NO_RESPONSE);
    final elapsed = DateTime.now().difference(started).inMilliseconds;
    expect(elapsed, greaterThanOrEqualTo(9500));
    expect(elapsed, lessThan(12000), reason: '10초 + 여유');

    // 늦게 온 manifest_req는 OFFER_EXPIRED로 거절된다.
    final serverSession = await accepted.future;
    final errors = <Message>[];
    serverSession.messages.listen(errors.add);
    await serverSession.send(const ManifestReq());
    await _wait(
        () => errors.any((m) =>
            m is ErrorMsg && m.code == FdErrorCode.OFFER_EXPIRED),
        'OFFER_EXPIRED');
  }, timeout: const Timeout(Duration(seconds: 45)));

  test('TC-154 direction-aware error text uses the UI phrase', () async {
    expect(errorText(FdErrorCode.RECV_BUSY),
        'PC가 다른 전송을 처리하고 있습니다. 끝난 뒤 다시 시도하세요.');
    expect(errorText(FdErrorCode.RECV_DIR_UNAVAILABLE),
        'PC의 받는 위치를 사용할 수 없습니다. PC에서 받는 위치를 확인하세요.');
    expect(errorText(FdErrorCode.RECV_NO_RESPONSE),
        'PC가 응답하지 않습니다. 다시 시도하세요.');
    expect(errorText(FdErrorCode.OFFER_EXPIRED),
        '휴대폰이 보내기 요청을 취소했습니다. 휴대폰에서 다시 보내세요.');

    const reverse = TransferDirection.phoneToPc;
    expect(errorText(FdErrorCode.SHARE_NONE, direction: reverse),
        '보낼 항목을 읽을 수 없습니다. 휴대폰에서 다시 선택하세요.');
    expect(errorText(FdErrorCode.SHARE_CHANGED, direction: reverse),
        '보내는 중에 휴대폰의 항목이 바뀌었습니다. 다시 시도하세요.');
    expect(errorText(FdErrorCode.DEST_NO_SPACE, direction: reverse),
        'PC의 여유 공간이 부족합니다.');
    expect(errorText(FdErrorCode.DEST_INVALID_PATH, direction: reverse),
        'PC에서 쓸 수 없는 파일 이름입니다.');
    expect(errorText(FdErrorCode.FILE_READ_FAILED, direction: reverse),
        '휴대폰에서 파일을 읽을 수 없습니다.');
    expect(errorText(FdErrorCode.FILE_WRITE_FAILED, direction: reverse),
        'PC에 파일을 저장할 수 없습니다.');
    for (final code in FdErrorCode.values) {
      expect(errorText(code), isNot(contains(code.name)));
      expect(errorText(code, direction: reverse), isNot(contains(code.name)));
    }
  });

  testWidgets('TC-155 a refused offer keeps A4 connected with a snackbar',
      (tester) async {
    final dir = await _tempW(tester, 'fd_tc155_');
    addTearDown(() => _rmW(tester, dir));
    final server = (await tester.runAsync(() => _server(dir)))!;
    addTearDown(server.dispose);
    final client = _client(dir);
    // 거절된 offer 뒤 client.disconnect()는 fake async에서 bye 응답을 기다리며
    // 멈춘다. 서버 dispose로 세션이 닫히므로 여기선 클라이언트 정리를 생략한다.
    await tester.runAsync(() => _connected(client, server));
    final file = await _writeW(tester, '${dir.path}/a.txt', utf8.encode('a'));
    await tester.runAsync(
        () => client.sender.setSource(LocalFilesSource([file.path])));
    await _pump(tester, ReadyScreen(controller: client));

    server.state = ServerState.transferring;
    // 스낵바는 화면의 [보내기] 버튼에서 띄운다(ReadyScreen._send).
    await _tapSegment(tester, '보내기');
    await tester.tap(find.text('보내기').last);
    await tester.pump();
    final expected = find.text(errorText(FdErrorCode.RECV_BUSY));
    // 실제 루프백 소켓 I/O는 fake async의 pump만으로는 진전하지 않는다. pump와
    // runAsync를 번갈아 실제 이벤트 루프를 돌려 send_offer → error RECV_BUSY
    // 왕복을 관찰한다. 50회 × 20ms = 1초(§0.2 ㉒의 3초 한도 안).
    // testWidgets의 DateTime.now()는 가짜 시계라 pump(0)로 전진하지 않으므로
    // 시간 기반 마감 대신 반복 횟수로 상한을 둔다.
    for (var i = 0; i < 50 && expected.evaluate().isEmpty; i++) {
      await tester.pump();
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    expect(expected, findsWidgets);
    expect(find.text('선택한 파일 1개'), findsOneWidget,
        reason: 'A4 보내기 탭 유지(§17.6-4)');
    expect(find.text('보내는 중…'), findsNothing,
        reason: 'offer 종료 뒤 [보내기] 버튼 원복(§17.6-4)');
    expect(find.text('연결됨'), findsWidgets);
    expect(client.state, ConnState.connected);
    expect(client.offerPending, isFalse);
  }, timeout: const Timeout(Duration(seconds: 30)));

  test('TC-162 app controllers log the release events without INFO paths',
      () async {
    final dir = await _temp('fd_tc162_');
    addTearDown(() => _rm(dir));
    final logs = Directory('${dir.path}/logs')..createSync();
    await FdLog.init(logs, minLevel: FdLevel.debug);
    final receive = '${dir.path}/received';
    final server = await _server(
        dir, defaultReceiveDir: () => receive);
    addTearDown(server.dispose);
    final picked = await _write('${dir.path}/picked.txt', utf8.encode('p'));
    await server.selectFiles([picked.path]);
    final link = await _rawToServer(
      server,
      mode: 'pair',
      token: Uint8List.fromList(server.token!),
    );
    addTearDown(link.session.close);
    await _wait(() => server.state == ServerState.connected, 'connected');
    server.state = ServerState.transferring;
    await link.session.send(const SendOffer(
      shareId: 'x',
      kind: ShareKind.files,
      files: 1,
    ));
    await _wait(() => link.has((m) => m is ErrorMsg), 'send_reject');
    server.state = ServerState.connected;

    final file = await _write('${dir.path}/a.txt', utf8.encode('a'));
    final sender = Sender(announceShareInfo: false, requireOffer: true);
    await sender.setSource(LocalFilesSource([file.path]));
    sender.bind(link.session);
    await link.session.send(SendOffer(
      shareId: sender.shareId ?? '',
      kind: sender.shareInfo.kind,
      files: sender.shareInfo.files,
      bytes: sender.shareInfo.bytes,
    ));
    await _wait(() => server.lastResult != null, 'lastResult',
        timeout: const Duration(seconds: 20));

    final text = File('${logs.path}/fd.log').readAsStringSync();
    for (final ev in [
      'share_selected',
      'send_offer',
      'send_reject',
      'recv_begin',
      'transfer_end'
    ]) {
      expect(text, contains('"ev":"$ev"'), reason: '$ev 누락');
    }
    expect(text, contains('"dir":"phone_to_pc"'));
    for (final line in text.split('\n')) {
      if (line.contains('"lvl":"INFO"')) {
        expect(line, isNot(contains(dir.path)), reason: 'INFO 경로 금지');
        expect(line, isNot(contains('content://')));
      }
    }
  }, timeout: const Timeout(Duration(seconds: 45)));
}

/// 첫 청크 전에 지연을 두어 '소켓을 끊는 순간 전송이 진행 중'임을 보장하는 소스.
/// 타이밍만 늦출 뿐 매니페스트·바이트는 감싼 소스와 동일하다(제품 동작 우회 아님).
class _SlowReadSource implements FileSource, KindedSource {
  _SlowReadSource(this.inner);

  final FileSource inner;

  @override
  ShareKind get kind => kindOf(inner);

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Future<String> sha256(int id) => inner.sha256(id);

  @override
  Stream<Uint8List> openRead(int id) async* {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    yield* inner.openRead(id);
  }
}

class _HangingSource implements FileSource, KindedSource {
  _HangingSource(this.completed);

  final Future<ScanResult> completed;

  @override
  ShareKind get kind => ShareKind.files;

  @override
  String get rootName => '';

  @override
  Future<ScanResult> scan() => completed;

  @override
  Stream<Uint8List> openRead(int id) async* {}

  @override
  Future<String> sha256(int id) async => '';
}
