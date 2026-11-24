import 'dart:convert';
import 'dart:typed_data';

import '../util/bytes.dart';
import 'error_codes.dart';
import '../transfer/progress.dart';

enum ShareState { none, scanning, ready, error }

/// §17.2: `folder` shares one directory tree, `files` shares picked files.
enum ShareKind { folder, files }

class ManifestEntry {
  const ManifestEntry({
    required this.i,
    required this.p,
    required this.d,
    required this.s,
    this.absPath,
  });

  final int i;
  final String p;
  final bool d;
  final int s;
  final String? absPath;

  Map<String, Object?> toJson() => {'i': i, 'p': p, 'd': d, 's': s};

  static ManifestEntry fromJson(Map<String, dynamic> json) => ManifestEntry(
        i: _int(json, 'i'),
        p: _str(json, 'p'),
        d: _bool(json, 'd'),
        s: _int(json, 's'),
      );
}

sealed class Message {
  const Message();

  String get type;

  Map<String, Object?> toJson();
}

class DataChunk extends Message {
  const DataChunk({required this.fileId, required this.offset, required this.data});

  final int fileId;
  final int offset;
  final Uint8List data;

  @override
  String get type => 'data';

  @override
  Map<String, Object?> toJson() => const {};
}

class Hello extends Message {
  const Hello({required this.v, required this.e, required this.s});

  final int v;
  final Uint8List e;
  final Uint8List s;

  @override
  String get type => 'hello';

  @override
  Map<String, Object?> toJson() =>
      {'type': type, 'v': v, 'e': b64urlEncode(e), 's': b64urlEncode(s)};
}

class HelloAck extends Message {
  const HelloAck({required this.v, required this.e});

  final int v;
  final Uint8List e;

  @override
  String get type => 'hello_ack';

  @override
  Map<String, Object?> toJson() => {'type': type, 'v': v, 'e': b64urlEncode(e)};
}

class HelloErr extends Message {
  const HelloErr({required this.code});

  final FdErrorCode code;

  @override
  String get type => 'hello_err';

  @override
  Map<String, Object?> toJson() => {'type': type, 'code': code.name};
}

class AuthMsg extends Message {
  const AuthMsg({required this.mode, this.token, required this.deviceName});

  final String mode;
  final Uint8List? token;
  final String deviceName;

  @override
  String get type => 'auth';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'mode': mode,
        if (token != null) 'token': b64urlEncode(token!),
        'deviceName': deviceName,
      };
}

class AuthOk extends Message {
  const AuthOk({
    required this.deviceId,
    required this.deviceName,
    required this.hosts,
    required this.port,
  });

  final String deviceId;
  final String deviceName;
  final List<String> hosts;
  final int port;

  @override
  String get type => 'auth_ok';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'deviceId': deviceId,
        'deviceName': deviceName,
        'hosts': hosts,
        'port': port,
      };
}

/// §18.7: Windows asks the phone to wait for the remote pairing approval.
class PairPending extends Message {
  const PairPending({required this.timeoutSec});

  final int timeoutSec;

  @override
  String get type => 'pair_pending';

  @override
  Map<String, Object?> toJson() => {'type': type, 'timeoutSec': timeoutSec};
}

class ErrorMsg extends Message {
  const ErrorMsg({required this.code, this.msg});

  final FdErrorCode code;
  final String? msg;

  @override
  String get type => 'error';

  @override
  Map<String, Object?> toJson() =>
      {'type': type, 'code': code.name, if (msg != null) 'msg': msg};
}

class Ping extends Message {
  const Ping({required this.ts});

  final int ts;

  @override
  String get type => 'ping';

  @override
  Map<String, Object?> toJson() => {'type': type, 'ts': ts};
}

class Pong extends Message {
  const Pong({required this.ts});

  final int ts;

  @override
  String get type => 'pong';

  @override
  Map<String, Object?> toJson() => {'type': type, 'ts': ts};
}

class Bye extends Message {
  const Bye({this.reason});

  final String? reason;

  @override
  String get type => 'bye';

  @override
  Map<String, Object?> toJson() =>
      {'type': type, if (reason != null) 'reason': reason};
}

class ShareInfoMsg extends Message {
  const ShareInfoMsg({
    this.shareId,
    this.name,
    required this.state,
    this.files = 0,
    this.dirs = 0,
    this.bytes = 0,
    this.excluded = 0,
    this.kind = ShareKind.folder,
  });

  final String? shareId;
  final String? name;
  final ShareState state;
  final int files;
  final int dirs;
  final int bytes;
  final int excluded;
  final ShareKind kind;

  @override
  String get type => 'share_info';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'shareId': shareId,
        'name': name,
        'state': state.name,
        'files': files,
        'dirs': dirs,
        'bytes': bytes,
        'excluded': excluded,
        'kind': kind.name,
      };
}

class ManifestReq extends Message {
  const ManifestReq();

  @override
  String get type => 'manifest_req';

  @override
  Map<String, Object?> toJson() => {'type': type};
}

class ManifestPage extends Message {
  const ManifestPage({
    required this.shareId,
    required this.page,
    required this.entries,
    required this.last,
    this.kind = ShareKind.folder,
  });

  final String shareId;
  final int page;
  final List<ManifestEntry> entries;
  final bool last;
  final ShareKind kind;

  @override
  String get type => 'manifest_page';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'shareId': shareId,
        'page': page,
        'entries': entries.map((e) => e.toJson()).toList(),
        'last': last,
        'kind': kind.name,
      };
}

/// §17.2(4): Android asks Windows to receive. Fields mirror `share_info`.
class SendOffer extends Message {
  const SendOffer({
    required this.shareId,
    required this.kind,
    this.name,
    this.files = 0,
    this.dirs = 0,
    this.bytes = 0,
    this.excluded = 0,
  });

  final String shareId;
  final ShareKind kind;
  final String? name;
  final int files;
  final int dirs;
  final int bytes;
  final int excluded;

  @override
  String get type => 'send_offer';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'shareId': shareId,
        'kind': kind.name,
        'name': name,
        'files': files,
        'dirs': dirs,
        'bytes': bytes,
        'excluded': excluded,
      };
}

/// §17.2(4): Android cancels an in-flight phone → PC transfer.
class CancelReq extends Message {
  const CancelReq();

  @override
  String get type => 'cancel_req';

  @override
  Map<String, Object?> toJson() => {'type': type};
}

class TransferBegin extends Message {
  const TransferBegin({
    required this.shareId,
    required this.files,
    required this.bytes,
  });

  final String shareId;
  final int files;
  final int bytes;

  @override
  String get type => 'transfer_begin';

  @override
  Map<String, Object?> toJson() =>
      {'type': type, 'shareId': shareId, 'files': files, 'bytes': bytes};
}

class FileHashReq extends Message {
  const FileHashReq({required this.shareId, required this.i});

  final String shareId;
  final int i;

  @override
  String get type => 'file_hash_req';

  @override
  Map<String, Object?> toJson() => {'type': type, 'shareId': shareId, 'i': i};
}

class FileHashMsg extends Message {
  const FileHashMsg({required this.i, required this.sha256});

  final int i;
  final String sha256;

  @override
  String get type => 'file_hash';

  @override
  Map<String, Object?> toJson() => {'type': type, 'i': i, 'sha256': sha256};
}

class FileReq extends Message {
  const FileReq({required this.shareId, required this.i});

  final String shareId;
  final int i;

  @override
  String get type => 'file_req';

  @override
  Map<String, Object?> toJson() => {'type': type, 'shareId': shareId, 'i': i};
}

class FileStart extends Message {
  const FileStart({required this.i, required this.s});

  final int i;
  final int s;

  @override
  String get type => 'file_start';

  @override
  Map<String, Object?> toJson() => {'type': type, 'i': i, 's': s};
}

class FileEnd extends Message {
  const FileEnd({required this.i, required this.sha256});

  final int i;
  final String sha256;

  @override
  String get type => 'file_end';

  @override
  Map<String, Object?> toJson() => {'type': type, 'i': i, 'sha256': sha256};
}

class FileErrorMsg extends Message {
  const FileErrorMsg({required this.i, required this.code, this.msg});

  final int i;
  final FdErrorCode code;
  final String? msg;

  @override
  String get type => 'file_error';

  @override
  Map<String, Object?> toJson() =>
      {'type': type, 'i': i, 'code': code.name, if (msg != null) 'msg': msg};
}

class Ack extends Message {
  const Ack({required this.i, required this.o});

  final int i;
  final int o;

  @override
  String get type => 'ack';

  @override
  Map<String, Object?> toJson() => {'type': type, 'i': i, 'o': o};
}

class ProgressMsg extends Message {
  const ProgressMsg({
    required this.doneFiles,
    required this.doneBytes,
    required this.skippedFiles,
    required this.failedFiles,
    required this.totalFiles,
    required this.totalBytes,
    this.current,
    required this.bps,
  });

  final int doneFiles;
  final int doneBytes;
  final int skippedFiles;
  final int failedFiles;
  final int totalFiles;
  final int totalBytes;
  final String? current;
  final int bps;

  @override
  String get type => 'progress';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'doneFiles': doneFiles,
        'doneBytes': doneBytes,
        'skippedFiles': skippedFiles,
        'failedFiles': failedFiles,
        'totalFiles': totalFiles,
        'totalBytes': totalBytes,
        'current': current,
        'bps': bps,
      };
}

class TransferEnd extends Message {
  const TransferEnd({
    required this.result,
    required this.ok,
    required this.skipped,
    required this.failed,
    this.code,
    this.failures = const [],
  });

  final TransferOutcome result;
  final int ok;
  final int skipped;
  final int failed;
  final FdErrorCode? code;
  final List<TransferFailure> failures;

  @override
  String get type => 'transfer_end';

  @override
  Map<String, Object?> toJson() => {
        'type': type,
        'result': result.name,
        'ok': ok,
        'skipped': skipped,
        'failed': failed,
        if (code != null) 'code': code!.name,
        if (failures.isNotEmpty)
          'failures': [
            for (final failure in failures)
              {'p': failure.path, 'code': failure.code.name},
          ],
      };
}

class TransferCancel extends Message {
  const TransferCancel();

  @override
  String get type => 'transfer_cancel';

  @override
  Map<String, Object?> toJson() => {'type': type};
}

class TransferCancelled extends Message {
  const TransferCancelled();

  @override
  String get type => 'transfer_cancelled';

  @override
  Map<String, Object?> toJson() => {'type': type};
}

Never _bad() => throw const FdError(FdErrorCode.PROTO_BAD_FRAME);

String _str(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) _bad();
  return value;
}

String? _optStr(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) _bad();
  return value;
}

int _int(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! int) _bad();
  return value;
}

bool _bool(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! bool) _bad();
  return value;
}

List<dynamic> _list(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! List) _bad();
  return value;
}

FdErrorCode _code(Map<String, dynamic> json, String key) {
  final code = fdErrorCodeFromName(_str(json, key));
  if (code == null) _bad();
  return code;
}

ShareKind _kind(Map<String, dynamic> json, String key) {
  final name = json[key];
  if (name == null) return ShareKind.folder;
  final kind = ShareKind.values.where((k) => k.name == name).firstOrNull;
  if (kind == null) _bad();
  return kind;
}

List<TransferFailure> _failures(Map<String, dynamic> json) {
  final value = json['failures'];
  if (value == null) return const [];
  if (value is! List) _bad();
  final result = <TransferFailure>[];
  for (final item in value) {
    if (item is! Map) _bad();
    final map = Map<String, dynamic>.from(item);
    result.add(
      TransferFailure(path: _str(map, 'p'), code: _code(map, 'code')),
    );
  }
  return result;
}

Message decodeControlJson(Map<String, dynamic> json) {
  final type = json['type'];
  if (type is! String) _bad();
  switch (type) {
    case 'auth':
      final token = json['token'];
      return AuthMsg(
        mode: _str(json, 'mode'),
        token: token == null ? null : _b64(json, 'token'),
        deviceName: _str(json, 'deviceName'),
      );
    case 'auth_ok':
      return AuthOk(
        deviceId: _str(json, 'deviceId'),
        deviceName: _str(json, 'deviceName'),
        hosts: _list(json, 'hosts').map((h) {
          if (h is! String) _bad();
          return h;
        }).toList(),
        port: _int(json, 'port'),
      );
    case 'error':
      return ErrorMsg(code: _code(json, 'code'), msg: _optStr(json, 'msg'));
    case 'pair_pending':
      return PairPending(timeoutSec: _int(json, 'timeoutSec'));
    case 'ping':
      return Ping(ts: _int(json, 'ts'));
    case 'pong':
      return Pong(ts: _int(json, 'ts'));
    case 'bye':
      return Bye(reason: _optStr(json, 'reason'));
    case 'share_info':
      final stateName = _str(json, 'state');
      final state = ShareState.values
          .where((s) => s.name == stateName)
          .firstOrNull;
      if (state == null) _bad();
      return ShareInfoMsg(
        shareId: _optStr(json, 'shareId'),
        name: _optStr(json, 'name'),
        state: state,
        files: _int(json, 'files'),
        dirs: _int(json, 'dirs'),
        bytes: _int(json, 'bytes'),
        excluded: _int(json, 'excluded'),
        kind: _kind(json, 'kind'),
      );
    case 'manifest_req':
      return const ManifestReq();
    case 'manifest_page':
      return ManifestPage(
        shareId: _str(json, 'shareId'),
        page: _int(json, 'page'),
        entries: _list(json, 'entries').map((e) {
          if (e is! Map) _bad();
          return ManifestEntry.fromJson(Map<String, dynamic>.from(e));
        }).toList(),
        last: _bool(json, 'last'),
        kind: _kind(json, 'kind'),
      );
    case 'send_offer':
      return SendOffer(
        shareId: _str(json, 'shareId'),
        kind: _kind(json, 'kind'),
        name: _optStr(json, 'name'),
        files: _int(json, 'files'),
        dirs: _int(json, 'dirs'),
        bytes: _int(json, 'bytes'),
        excluded: _int(json, 'excluded'),
      );
    case 'cancel_req':
      return const CancelReq();
    case 'transfer_begin':
      return TransferBegin(
        shareId: _str(json, 'shareId'),
        files: _int(json, 'files'),
        bytes: _int(json, 'bytes'),
      );
    case 'file_hash_req':
      return FileHashReq(shareId: _str(json, 'shareId'), i: _int(json, 'i'));
    case 'file_hash':
      return FileHashMsg(i: _int(json, 'i'), sha256: _str(json, 'sha256'));
    case 'file_req':
      return FileReq(shareId: _str(json, 'shareId'), i: _int(json, 'i'));
    case 'file_start':
      return FileStart(i: _int(json, 'i'), s: _int(json, 's'));
    case 'file_end':
      return FileEnd(i: _int(json, 'i'), sha256: _str(json, 'sha256'));
    case 'file_error':
      return FileErrorMsg(
        i: _int(json, 'i'),
        code: _code(json, 'code'),
        msg: _optStr(json, 'msg'),
      );
    case 'ack':
      return Ack(i: _int(json, 'i'), o: _int(json, 'o'));
    case 'progress':
      return ProgressMsg(
        doneFiles: _int(json, 'doneFiles'),
        doneBytes: _int(json, 'doneBytes'),
        skippedFiles: _int(json, 'skippedFiles'),
        failedFiles: _int(json, 'failedFiles'),
        totalFiles: _int(json, 'totalFiles'),
        totalBytes: _int(json, 'totalBytes'),
        current: _optStr(json, 'current'),
        bps: _int(json, 'bps'),
      );
    case 'transfer_end':
      final resultName = _str(json, 'result');
      final result = TransferOutcome.values
          .where((r) => r.name == resultName)
          .firstOrNull;
      if (result == null) _bad();
      return TransferEnd(
        result: result,
        ok: _int(json, 'ok'),
        skipped: _int(json, 'skipped'),
        failed: _int(json, 'failed'),
        code: json['code'] == null ? null : _code(json, 'code'),
        failures: _failures(json),
      );
    case 'transfer_cancel':
      return const TransferCancel();
    case 'transfer_cancelled':
      return const TransferCancelled();
    default:
      _bad();
  }
}

Uint8List _b64(Map<String, dynamic> json, String key) {
  try {
    return b64urlDecode(_str(json, key));
  } on FormatException {
    _bad();
  }
}

Map<String, dynamic> decodeJsonObject(String text) {
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) _bad();
    return decoded;
  } on FormatException {
    _bad();
  }
}
