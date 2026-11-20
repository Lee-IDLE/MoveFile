// Test-only helpers for the release-extension cases (설계서 §17, 테스트설계서 §9).
// Not product code. Only public APIs of fd_core are used.
import 'dart:async';
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';

import 'session_pair.dart';

/// A paired, authenticated session pair. [windows] is the server side and
/// [phone] is the client side, matching the 1차 roles.
class ReleaseRig {
  ReleaseRig(this.pair);

  final SessionPair pair;

  SecureSession get windows => pair.server;
  SecureSession get phone => pair.client;

  Future<void> close() => pair.close();
}

/// Connects two real loopback sessions and completes the pair handshake so
/// that `Sender`/`Receiver` can be bound directly.
Future<ReleaseRig> connectReleaseRig() async {
  final pair = await connectSessionPair();
  final authenticated = pair.client.messages
      .firstWhere((m) => m is AuthOk || m is ErrorMsg)
      .timeout(const Duration(seconds: 5));
  final listener = pair.server.messages.listen((message) async {
    if (message is AuthMsg) {
      pair.server.markAuthenticated();
      await pair.server.send(AuthOk(
        deviceId: await pair.serverIdentity.deviceId(),
        deviceName: 'PC',
        hosts: const ['127.0.0.1'],
        port: 0,
      ));
    }
  });
  await pair.client.send(AuthMsg(
    mode: 'pair',
    token: randomBytes(16),
    deviceName: 'Phone',
  ));
  final response = await authenticated;
  await listener.cancel();
  if (response is! AuthOk) {
    await pair.close();
    throw StateError('pair failed: ${response.type}');
  }
  pair.client.markAuthenticated();
  return ReleaseRig(pair);
}

/// Polls rather than sleeping a fixed amount, so slow CI does not flake.
Future<void> waitUntil(
  bool Function() ready, {
  Duration timeout = const Duration(seconds: 5),
  String reason = 'condition',
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!ready()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('timeout waiting for $reason');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// Collects messages of interest from a session. The stream is read-only here;
/// no product code is touched.
class MessageLog {
  MessageLog(SecureSession session, {bool Function(Message)? where}) {
    session.messages.listen((message) {
      if (where == null || where(message)) messages.add(message);
    });
  }

  final List<Message> messages = <Message>[];

  bool has(bool Function(Message) matches) => messages.any(matches);

  Future<void> wait(
    bool Function(Message) matches, {
    Duration timeout = const Duration(seconds: 5),
    String reason = 'message',
  }) =>
      waitUntil(() => has(matches), timeout: timeout, reason: reason);
}

Future<Sender> bindForwardSender(ReleaseRig rig, FileSource source) async {
  final sender = Sender();
  await sender.setSource(source);
  sender.bind(rig.windows);
  return sender;
}

Future<Sender> bindReverseSender(
  ReleaseRig rig,
  FileSource source, {
  void Function()? onManifestRequested,
}) async {
  final sender = Sender(
    announceShareInfo: false,
    requireOffer: true,
    onManifestRequested: onManifestRequested,
  );
  await sender.setSource(source);
  sender.bind(rig.phone);
  return sender;
}

Receiver makeReceiver({
  required SecureSession session,
  required DestStore store,
  required ShareInfoMsg info,
  ConflictPolicy conflictPolicy = ConflictPolicy.copy,
  Duration progressInterval = const Duration(milliseconds: 500),
  bool cancelGraceCloses = true,
  void Function(TransferProgress)? onProgress,
}) =>
    Receiver(
      session: session,
      destStore: store,
      conflictPolicy: conflictPolicy,
      shareInfo: info,
      progressInterval: progressInterval,
      cancelGraceCloses: cancelGraceCloses,
      onProgress: onProgress,
    );

ShareInfoMsg infoOf(ShareKind kind, {String? name, String? shareId}) =>
    ShareInfoMsg(
      shareId: shareId,
      name: name,
      state: ShareState.ready,
      files: 0,
      dirs: 0,
      bytes: 0,
      kind: kind,
    );

/// Builds the A→W `send_offer` from the sender's snapshot. Overrides let the
/// tests inject an invalid kind/name without changing product code.
SendOffer offerFrom(
  ShareInfoMsg info, {
  ShareKind? kind,
  String? name,
  String? shareId,
}) =>
    SendOffer(
      shareId: shareId ?? info.shareId ?? '',
      kind: kind ?? info.kind,
      name: name ?? info.name,
      files: info.files,
      dirs: info.dirs,
      bytes: info.bytes,
      excluded: info.excluded,
    );

/// Opens the offer, publishes it on the phone session and waits until the
/// Windows side observes it.
Future<SendOffer> publishOffer(
  ReleaseRig rig,
  Sender sender, {
  ShareKind? kind,
  String? name,
  String? shareId,
}) async {
  final incoming = rig.windows.messages
      .firstWhere((m) => m is SendOffer)
      .timeout(const Duration(seconds: 5));
  sender.openOffer();
  await rig.phone.send(offerFrom(sender.shareInfo,
      kind: kind, name: name, shareId: shareId));
  return await incoming as SendOffer;
}

/// Wraps a real source but delays sha256, for the cancel-during-hash case.
class SlowHashSource implements FileSource, KindedSource {
  SlowHashSource(this.inner, this.delay);

  final FileSource inner;
  final Duration delay;

  @override
  ShareKind get kind => kindOf(inner);

  @override
  String get rootName => inner.rootName;

  @override
  Future<ScanResult> scan() => inner.scan();

  @override
  Stream<Uint8List> openRead(int id) => inner.openRead(id);

  @override
  Future<String> sha256(int id) async {
    await Future<void>.delayed(delay);
    return inner.sha256(id);
  }
}

/// Wraps a real source but delays reads, giving the test time to drop the
/// socket or cancel mid-transfer.
class SlowReadSource implements FileSource, KindedSource {
  SlowReadSource(this.inner, this.delay);

  final FileSource inner;
  final Duration delay;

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
    await Future<void>.delayed(delay);
    yield* inner.openRead(id);
  }
}
