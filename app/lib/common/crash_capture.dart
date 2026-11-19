import 'dart:async';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/foundation.dart';

/// 지난 실행에서 예상하지 못한 오류가 있었는지(§16.2). A1/W1 배너가 읽는다.
bool hadCrashLastRun = false;

const int _maxStackChars = 4000;
const int _maxNativeStackChars = 8000;

/// `main()`에서 로그 초기화 직후 호출한다(§16.2).
void installCrashCapture({Directory? logDir}) {
  final dir = logDir ?? FdLog.logDirectory;
  FlutterError.onError = (details) {
    _record('flutter', details.exception, details.stack, dir);
    if (kDebugMode) FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _record('platform', error, stack, dir);
    return true;
  };
}

var _lastKey = '';
DateTime? _lastAt;

void _record(String kind, Object error, StackTrace? stack, Directory? dir) {
  final type = error.runtimeType.toString();
  final msg = error.toString();
  final key = '$type|$msg';
  final now = DateTime.now();
  final last = _lastAt;
  if (key == _lastKey && last != null && now.difference(last).inMilliseconds < 1000) {
    return;
  }
  _lastKey = key;
  _lastAt = now;

  final text = stack?.toString() ?? '';
  FdLog.error('app', 'crash', {
    'kind': kind,
    'type': type,
    'msg': msg,
    'stack': text.length <= _maxStackChars
        ? text
        : text.substring(0, _maxStackChars),
  });

  if (dir == null) return;
  try {
    dir.createSync(recursive: true);
    File('${dir.path}/last_crash.flag').writeAsStringSync(
      now.toUtc().toIso8601String(),
    );
  } catch (_) {
    // 기록 실패는 앱 동작에 영향을 주지 않는다.
  }
}

/// 지난 실행의 네이티브 크래시 파일과 flag를 로그로 옮긴다(§16.2).
class CrashCapture {
  /// `logDir`을 주지 않으면 `FdLog`의 로그 폴더를 쓴다.
  static Future<bool> consumePrevious({Directory? logDir}) async {
    final dir = logDir ?? FdLog.logDirectory;
    if (dir == null) return false;
    var had = false;

    final native = File('${dir.path}/native_crash.txt');
    if (native.existsSync()) {
      try {
        final text = native.readAsStringSync();
        final parsed = _parseNativeCrash(text);
        FdLog.error('app', 'native_crash', parsed);
      } catch (_) {
        // 내용을 못 읽어도 파일은 지운다.
      }
      try {
        native.deleteSync();
      } catch (_) {}
      had = true;
    }

    final flag = File('${dir.path}/last_crash.flag');
    if (flag.existsSync()) {
      try {
        flag.deleteSync();
      } catch (_) {}
      had = true;
    }

    if (had) hadCrashLastRun = true;
    return had;
  }

  static Map<String, Object?> _parseNativeCrash(String text) {
    final values = <String, String>{};
    final stack = StringBuffer();
    var inStack = false;
    for (final line in text.split('\n')) {
      if (inStack) {
        stack.writeln(line);
        continue;
      }
      if (line.trim() == 'stack:') {
        inStack = true;
        continue;
      }
      final index = line.indexOf(':');
      if (index <= 0) continue;
      values[line.substring(0, index).trim()] = line.substring(index + 1).trim();
    }
    final stackText = stack.toString();
    return {
      'type': values['exception'] ?? 'NativeCrash',
      'msg': values['message'] ?? text.trim(),
      'stack': stackText.length <= _maxNativeStackChars
          ? stackText
          : stackText.substring(0, _maxNativeStackChars),
    };
  }
}

/// 위 클래스와 같은 동작. 테스트에서 짧게 부를 수 있게 둔다.
Future<bool> consumePrevious({Directory? logDir}) =>
    CrashCapture.consumePrevious(logDir: logDir);
