import 'dart:convert';
import 'dart:io';

enum FdLevel { debug, info, warn, error }

/// §11 JSONL rotating logger. The app injects the log directory.
class FdLog {
  FdLog._(this.directory, this.minLevel);

  static const int _maxBytes = 5 * 1024 * 1024;
  static FdLog? _instance;

  final Directory directory;
  final FdLevel minLevel;

  static Directory? get logDirectory => _instance?.directory;

  static File? get logFile =>
      _instance == null ? null : File('${_instance!.directory.path}/fd.log');

  /// Last [max] log lines for the error report (§16.1). Reads `fd.log.1` only
  /// when `fd.log` alone does not fill the request.
  static List<String> recentLines({int max = 50}) {
    final instance = _instance;
    if (instance == null) return const [];
    final lines = <String>[];
    for (final name in const ['fd.log', 'fd.log.1']) {
      final file = File('${instance.directory.path}/$name');
      if (!file.existsSync()) continue;
      try {
        lines.insertAll(0, file.readAsLinesSync());
      } catch (_) {
        continue;
      }
      if (lines.length >= max) break;
    }
    return lines.length <= max ? lines : lines.sublist(lines.length - max);
  }

  static Future<void> init(Directory logDir, {FdLevel minLevel = FdLevel.info}) async {
    try {
      await logDir.create(recursive: true);
    } catch (_) {}
    _instance = FdLog._(logDir, minLevel);
  }

  static void debug(String tag, String ev, [Map<String, Object?>? data]) =>
      _instance?._write(FdLevel.debug, tag, ev, data);

  static void info(String tag, String ev, [Map<String, Object?>? data]) =>
      _instance?._write(FdLevel.info, tag, ev, data);

  static void warn(String tag, String ev, [Map<String, Object?>? data]) =>
      _instance?._write(FdLevel.warn, tag, ev, data);

  static void error(String tag, String ev, [Map<String, Object?>? data]) =>
      _instance?._write(FdLevel.error, tag, ev, data);

  void _write(FdLevel level, String tag, String ev, Map<String, Object?>? data) {
    if (level.index < minLevel.index) return;
    final line = jsonEncode({
      'ts': DateTime.now().toUtc().toIso8601String(),
      'lvl': level.name.toUpperCase(),
      'tag': tag,
      'ev': ev,
      if (data != null) 'data': _sanitize(data, level),
    });
    final file = File('${directory.path}/fd.log');
    try {
      _rotateIfNeeded(file);
      file.writeAsStringSync('$line\n', mode: FileMode.append);
    } catch (_) {
      // logging must never break the app
    }
  }

  void _rotateIfNeeded(File file) {
    if (!file.existsSync() || file.lengthSync() <= _maxBytes) return;
    final last = File('${file.path}.4');
    if (last.existsSync()) last.deleteSync();
    for (var i = 3; i >= 1; i--) {
      final from = File('${file.path}.$i');
      if (from.existsSync()) from.renameSync('${file.path}.${i + 1}');
    }
    file.renameSync('${file.path}.1');
  }

  static Map<String, Object?> _sanitize(
    Map<String, Object?> data,
    FdLevel level,
  ) {
    const secretKeys = {'token', 'key', 'priv', 'secret', 'room'};
    const idKeys = {'deviceId', 'publicKey', 'peer', 'id'};
    const pathKeys = {'path', 'p', 'current', 'currentPath', 'root'};
    final result = <String, Object?>{};
    data.forEach((key, value) {
      if (level != FdLevel.debug && pathKeys.contains(key)) {
        return;
      }
      if (secretKeys.contains(key)) {
        result[key] = '***';
      } else if (idKeys.contains(key) && value is String && value.length > 6) {
        result[key] = '${value.substring(0, 4)}…${value.substring(value.length - 2)}';
      } else if (value is String) {
        result[key] = maskRoomPaths(value);
      } else {
        result[key] = value;
      }
    });
    return result;
  }
}

final RegExp _roomPath = RegExp(r'/v1/room/[A-Za-z0-9_-]{43}');

/// §18.16-4: the room ID is a secret; strip it from any logged string.
String maskRoomPaths(String value) =>
    value.replaceAllMapped(_roomPath, (_) => '/v1/room/***');
