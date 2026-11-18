import 'dart:async';
import 'dart:io';

import 'package:fd_core/fd_core.dart';

class SessionPair {
  SessionPair({
    required this.http,
    required this.serverSocket,
    required this.clientSocket,
    required this.server,
    required this.client,
    required this.serverIdentity,
  });

  final HttpServer http;
  final WebSocket serverSocket;
  final WebSocket clientSocket;
  final SecureSession server;
  final SecureSession client;
  final Identity serverIdentity;

  Future<void> close() async {
    try {
      await client.close();
    } catch (_) {}
    try {
      await server.close();
    } catch (_) {}
    try {
      await clientSocket.close();
    } catch (_) {}
    try {
      await serverSocket.close();
    } catch (_) {}
    await http.close(force: true);
  }
}

Future<SessionPair> connectSessionPair({Identity? serverIdentity}) async {
  final identity = serverIdentity ?? Identity.generate();
  final clientIdentity = Identity.generate();
  final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = Completer<WebSocket>();
  http.listen((request) async {
    if (request.uri.path != '/fd') {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final socket = await WebSocketTransformer.upgrade(request);
    if (!accepted.isCompleted) accepted.complete(socket);
  });

  final clientSocket = await WebSocket.connect('ws://127.0.0.1:${http.port}/fd');
  final serverSocket = await accepted.future;
  final serverFuture = SecureSession.accept(
    transport: WsTransport(serverSocket),
    identity: identity,
  );
  final clientFuture = SecureSession.connect(
    transport: WsTransport(clientSocket),
    identity: clientIdentity,
    serverStaticPub: await identity.publicKey(),
  );
  return SessionPair(
    http: http,
    serverSocket: serverSocket,
    clientSocket: clientSocket,
    server: await serverFuture,
    client: await clientFuture,
    serverIdentity: identity,
  );
}
