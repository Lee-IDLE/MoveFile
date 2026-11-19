import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/common/crash_capture.dart';

class _LongStack implements StackTrace {
  @override
  String toString() => List.generate(
        400,
        (i) => '#$i frame (package:folder_download/main.dart:${i + 1}:1)',
      ).join('\n');
}

StackTrace _stack(String name) => StackTrace.fromString(
      '#0 $name (package:folder_download/main.dart:10:3)\n'
      '#1 run (package:folder_download/main.dart:20:1)',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FlutterExceptionHandler? previousFlutter;
  late bool Function(Object, StackTrace)? previousPlatform;

  setUp(() {
    previousFlutter = FlutterError.onError;
    previousPlatform = PlatformDispatcher.instance.onError;
    hadCrashLastRun = false;
  });

  tearDown(() {
    FlutterError.onError = previousFlutter;
    PlatformDispatcher.instance.onError = previousPlatform;
    hadCrashLastRun = false;
  });

  test('TC-90 Flutter and platform errors are logged once per second', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc90_');
    addTearDown(() => dir.delete(recursive: true));
    await FdLog.init(dir, minLevel: FdLevel.debug);
    installCrashCapture(logDir: dir);

    final details = FlutterErrorDetails(
      exception: StateError('FD test error'),
      stack: _stack('main'),
    );
    FlutterError.onError!(details);
    FlutterError.onError!(details);

    final handled = PlatformDispatcher.instance.onError!(
      StateError('platform boom'),
      _stack('platform'),
    );
    expect(handled, isTrue);

    FlutterError.onError!(
      FlutterErrorDetails(
        exception: StateError('long stack'),
        stack: _LongStack(),
      ),
    );

    final flag = File('${dir.path}/last_crash.flag');
    expect(flag.existsSync(), isTrue);
    expect(flag.readAsStringSync(), matches(RegExp(r'\d{4}-\d{2}-\d{2}T.*Z')));

    final rows = _rows(dir);
    final flutter = rows.where((row) {
      final data = row['data'];
      return row['ev'] == 'crash' &&
          data is Map &&
          data['kind'] == 'flutter' &&
          data['msg'].toString().contains('FD test error');
    }).toList();
    expect(flutter, hasLength(1));
    expect(flutter.single['lvl'], 'ERROR');
    expect((flutter.single['data'] as Map)['type'], 'StateError');
    expect((flutter.single['data'] as Map)['stack'], isNotNull);

    final platform = rows.where((row) {
      final data = row['data'];
      return row['ev'] == 'crash' &&
          data is Map &&
          data['kind'] == 'platform' &&
          data['msg'].toString().contains('platform boom');
    }).toList();
    expect(platform, hasLength(1));
    expect(platform.single['lvl'], 'ERROR');

    final long = rows.where((row) {
      final data = row['data'];
      return data is Map && data['msg'].toString().contains('long stack');
    }).single;
    final stack = (long['data'] as Map)['stack'];
    expect(stack, isA<String>());
    expect((stack as String).length, lessThanOrEqualTo(4000));
    expect(stack.length, greaterThan(0));

    await Future<void>.delayed(const Duration(milliseconds: 1100));
    FlutterError.onError!(details);
    final again = _rows(dir).where((row) {
      final data = row['data'];
      return row['ev'] == 'crash' &&
          data is Map &&
          data['msg'].toString().contains('FD test error');
    });
    expect(again, hasLength(2));
  });

  test('TC-91 native_crash.txt is moved into the log and then forgotten', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc91_');
    addTearDown(() => dir.delete(recursive: true));
    await FdLog.init(dir, minLevel: FdLevel.debug);
    final native = File('${dir.path}/native_crash.txt');
    await native.writeAsString(
      'ts: 2026-11-18T12:00:00.000Z\n'
      'thread: main\n'
      'exception: java.lang.RuntimeException\n'
      'message: FD test native crash\n'
      'stack:\n'
      'java.lang.RuntimeException: FD test native crash\n'
      '\tat Main.crash(Main.kt:1)\n',
    );

    expect(await consumePrevious(logDir: dir), isTrue);
    expect(hadCrashLastRun, isTrue);
    expect(native.existsSync(), isFalse);

    final row = _rows(dir).singleWhere((item) => item['ev'] == 'native_crash');
    expect(row['lvl'], 'ERROR');
    final data = row['data'] as Map;
    expect(data['type'], contains('RuntimeException'));
    expect(data['msg'], contains('FD test native crash'));
    expect(data['stack'], contains('Main.crash'));

    hadCrashLastRun = false;
    expect(await consumePrevious(logDir: dir), isFalse);
    expect(hadCrashLastRun, isFalse);
  });

  test('TC-91 a flag alone counts, and an empty directory does not', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc91f_');
    addTearDown(() => dir.delete(recursive: true));
    await FdLog.init(dir);
    final flag = File('${dir.path}/last_crash.flag');
    await flag.writeAsString('2026-11-18T12:00:00.000Z');

    expect(await consumePrevious(logDir: dir), isTrue);
    expect(hadCrashLastRun, isTrue);
    expect(flag.existsSync(), isFalse);
    expect(await consumePrevious(logDir: dir), isFalse);

    final empty = await Directory.systemTemp.createTemp('fd_tc91e_');
    addTearDown(() => empty.delete(recursive: true));
    hadCrashLastRun = false;
    expect(await consumePrevious(logDir: empty), isFalse);
    expect(hadCrashLastRun, isFalse);
  });
}

List<Map<String, dynamic>> _rows(Directory dir) {
  final file = File('${dir.path}/fd.log');
  expect(file.existsSync(), isTrue);
  return file
      .readAsLinesSync()
      .where((line) => line.trim().isNotEmpty)
      .map((line) => jsonDecode(line) as Map<String, dynamic>)
      .toList();
}
