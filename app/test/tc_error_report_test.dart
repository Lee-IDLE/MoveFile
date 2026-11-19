import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/common/error_report.dart';

/// §16.1 / TC-80…TC-85. Report text is plain and redacted; widgets are not involved.
void main() {
  final env = ReportEnv(
    appVersion: '0.1.0+1',
    buildMode: 'release',
    os: 'Android 16',
    deviceModel: 'Xiaomi 2412DPC0AG',
    generatedAt: DateTime.utc(2026, 11, 18, 12),
  );

  test('TC-80 report head, error section, then the last 50 log lines', () {
    final lines = <String>[
      for (var i = 0; i < 79; i++) 'L${i.toString().padLeft(3, '0')}',
      'not-json-line',
    ];
    final report = buildErrorReport(env: env, logLines: lines);

    final app = report.indexOf('FolderDownload 오류 보고');
    final version = report.indexOf('앱: 0.1.0+1 (release)');
    final os = report.indexOf('OS: Android 16 · Xiaomi 2412DPC0AG');
    final generated = report.indexOf('생성: 2026-11-18T12:00:00.000Z');
    final errors = report.indexOf('[최근 오류]');
    final tail = report.indexOf('[최근 로그 50줄]');
    expect(app, greaterThanOrEqualTo(0));
    expect(version, greaterThan(app));
    expect(os, greaterThan(version));
    expect(generated, greaterThan(os));
    expect(errors, greaterThan(generated));
    expect(tail, greaterThan(errors));

    final errorSection = _between(report, '[최근 오류]\n', '\n\n[최근 로그 50줄]');
    expect(errorSection.trim(), '없음');

    final logSection = report.substring(tail);
    expect(logSection, contains('L030'));
    expect(logSection, contains('L078'));
    expect(logSection, contains('not-json-line'));
    expect(logSection, isNot(contains('L029')));
    expect(logSection, isNot(contains('L000')));

    final windows = buildErrorReport(
      env: ReportEnv(
        appVersion: '0.1.0+1',
        buildMode: 'debug',
        os: 'Windows 10.0.19045',
        generatedAt: DateTime.utc(2026, 11, 18, 12),
      ),
      logLines: const [],
    );
    expect(windows, contains('앱: 0.1.0+1 (debug)'));
    expect(windows, contains('OS: Windows 10.0.19045\n'));
    expect(windows, isNot(contains(' · ')));
  });

  test('TC-81 recent errors are the last 10 matching lines, oldest first', () {
    final lines = <String>[
      _line(
        ts: '2026-11-18T11:00:00.000Z',
        lvl: 'INFO',
        ev: 'hello',
        data: const {'msg': 'HELLO-KEEP-OUT'},
      ),
      for (var i = 0; i < 12; i++)
        _line(
          ts: '2026-11-18T11:${i.toString().padLeft(2, '0')}:00.000Z',
          lvl: 'INFO',
          ev: 'crash',
          data: {'type': 'StateError', 'msg': 'E${i.toString().padLeft(2, '0')}'},
        ),
      _line(
        ts: '2026-11-18T11:20:00.000Z',
        lvl: 'WARN',
        ev: 'connect_fail',
        data: const {'mode': 'resume', 'stage': 'socket', 'code': 'NET_UNREACHABLE'},
      ),
      _line(
        ts: '2026-11-18T11:21:00.000Z',
        lvl: 'ERROR',
        ev: 'other',
        data: const {'msg': 'ERROR-KEEP'},
      ),
      _line(
        ts: '2026-11-18T11:22:00.000Z',
        lvl: 'DEBUG',
        ev: 'file_fail',
        data: const {'code': 'FILE_WRITE_FAILED'},
      ),
    ];
    final report = buildErrorReport(env: env, logLines: lines);
    final section = _between(report, '[최근 오류]\n', '\n\n[최근 로그 50줄]');
    expect(section, isNot(contains('HELLO-KEEP-OUT')));
    // The cap is the newest 10 matching lines, oldest of those first.
    // hello is ignored. E00–E04 fall off once the three later matches land.
    final heads = section
        .split('\n')
        .where((line) => line.isNotEmpty && !line.startsWith('  '))
        .toList();
    expect(heads, hasLength(10));
    expect(heads.first, '2026-11-18T11:05:00.000Z INFO crash StateError: E05');
    expect(heads[6], '2026-11-18T11:11:00.000Z INFO crash StateError: E11');
    expect(heads[7], contains('connect_fail'));
    expect(heads[7], contains('NET_UNREACHABLE'));
    expect(heads[8], contains('ERROR other'));
    expect(heads[8], contains('ERROR-KEEP'));
    expect(heads[9], contains('file_fail'));
    expect(heads[9], contains('FILE_WRITE_FAILED'));
    expect(section, isNot(contains('E04')));
    expect(section, isNot(contains('E00')));

    // Twelve crashes and nothing after them: still the last 10, oldest first.
    final onlyCrashes = buildErrorReport(
      env: env,
      logLines: [
        for (var i = 0; i < 12; i++)
          _line(
            ts: '2026-11-18T10:${i.toString().padLeft(2, '0')}:00.000Z',
            lvl: 'ERROR',
            ev: 'native_crash',
            data: {'type': 'RuntimeException', 'msg': 'N${i.toString().padLeft(2, '0')}'},
          ),
      ],
    );
    final crashSection = _between(onlyCrashes, '[최근 오류]\n', '\n\n[최근 로그 50줄]');
    final crashHeads = crashSection
        .split('\n')
        .where((line) => line.isNotEmpty && !line.startsWith('  '))
        .toList();
    expect(crashHeads, hasLength(10));
    expect(crashHeads.first, contains('N02'));
    expect(crashHeads.last, contains('N11'));
    expect(crashSection, isNot(contains('N00')));
    expect(crashSection, isNot(contains('N01')));
    for (var i = 1; i < crashHeads.length; i++) {
      expect(crashHeads[i].compareTo(crashHeads[i - 1]), greaterThan(0));
    }
  });

  test('TC-81 a stack is indented two spaces and capped at 20 lines', () {
    final stack = List.generate(25, (i) => '#$i frame').join('\n');
    final report = buildErrorReport(
      env: env,
      logLines: [
        _line(
          ts: '2026-11-18T11:58:01.000Z',
          lvl: 'ERROR',
          ev: 'crash',
          data: {
            'kind': 'flutter',
            'type': 'StateError',
            'msg': 'FD test error',
            'stack': stack,
          },
        ),
      ],
    );
    final section = _between(report, '[최근 오류]\n', '\n\n[최근 로그 50줄]');
    expect(
      section.split('\n').first,
      '2026-11-18T11:58:01.000Z ERROR crash StateError: FD test error',
    );
    final stacks = section
        .split('\n')
        .where((line) => line.startsWith('  #'))
        .toList();
    expect(stacks, isNotEmpty);
    expect(stacks.length, 20);
    expect(stacks.every((line) => line.startsWith('  ')), isTrue);
    expect(stacks.length, lessThanOrEqualTo(20));
  });

  test('TC-82 IPv4 redaction keeps loopback and the version string', () {
    const raw =
        'seen 192.168.0.10 and 10.0.0.5 keep 127.0.0.1 and 0.0.0.0 app 0.1.0+1';
    final out = redactForReport(raw);
    expect(out, contains('192.168.x.x'));
    expect(out, contains('10.0.x.x'));
    expect(out, isNot(contains('192.168.0.10')));
    expect(out, isNot(contains('10.0.0.5')));
    expect(out, contains('127.0.0.1'));
    expect(out, contains('0.0.0.0'));
    expect(out, contains('0.1.0+1'));

    final report = buildErrorReport(
      env: env,
      logLines: const ['peer 192.168.0.10 version 0.1.0+1'],
    );
    expect(report, contains('192.168.x.x'));
    expect(report, isNot(contains('192.168.0.10')));
    expect(report, contains('0.1.0+1'));
  });

  test('TC-83 PC and device names are aliased, including JSON name fields', () {
    const text = 'DESKTOP-EXAMPLE then DESKTOP-EXAMPLE and OFFICE-PC '
        'phone Pixel 8 and Pixel 9 '
        '{"name":"LAB-PC","deviceName":"samsung SM-S921N"} '
        'desktop-th85os1 stays '
        '{"name":"DESKTOP-EXAMPLE"}';
    final out = redactForReport(
      text,
      ctx: const RedactContext(
        pcNames: ['DESKTOP-EXAMPLE', 'OFFICE-PC'],
        deviceNames: ['Pixel 8', 'Pixel 9'],
      ),
    );
    expect(out, isNot(contains('DESKTOP-EXAMPLE')));
    expect(out, isNot(contains('OFFICE-PC')));
    expect(out, isNot(contains('Pixel 8')));
    expect(out, isNot(contains('Pixel 9')));
    expect(out, contains('PC-1'));
    expect(out, contains('PC-2'));
    expect(out, contains('기기-1'));
    expect(out, contains('기기-2'));
    expect(out, contains('desktop-th85os1'));
    expect(out, isNot(contains('LAB-PC')));
    expect(out, isNot(contains('samsung SM-S921N')));
    // The same PC name, in prose and in JSON, shares one alias.
    expect('PC-1'.allMatches(out).length, greaterThanOrEqualTo(2));
    expect(out, isNot(contains('PC-4')));
  });

  test('TC-84 paths and content URIs collapse to the last name', () {
    final input = [
      r'C:\Users\me\Pictures\a.jpg',
      jsonEncode(r'C:\Users\me\b.png'),
      '/storage/emulated/0/Download/FD/c.txt',
      'content://com.android.externalstorage.documents/tree/primary%3ADownload%2FFD',
      r'\\server\share\docs\note.txt',
    ].join('\n');
    final out = redactForReport(input);
    expect(out, contains('…/a.jpg'));
    expect(out, contains('…/b.png'));
    expect(out, contains('…/c.txt'));
    expect(out, contains('…/FD'));
    expect(out, contains('…/note.txt'));
    expect(out, isNot(contains(r'Users\me')));
    expect(out, isNot(contains(r'Users\\me')));
    expect(out, isNot(contains('emulated')));
    expect(out, isNot(contains('content://')));
    expect(out, isNot(contains('primary%3A')));
  });

  test('TC-85 a report over 60000 characters drops the front of the log', () {
    final lines = <String>[
      _line(
        ts: '2026-11-18T11:58:01.000Z',
        lvl: 'ERROR',
        ev: 'crash',
        data: const {'type': 'StateError', 'msg': 'keep-me'},
      ),
      for (var i = 0; i < 50; i++)
        'LOGMARKER-${i.toString().padLeft(2, '0')}-${'Z' * 2000}',
    ];
    final report = buildErrorReport(env: env, logLines: lines);
    expect(report.length, lessThanOrEqualTo(60000));
    expect(report, contains('FolderDownload 오류 보고'));
    expect(report, contains('앱: 0.1.0+1 (release)'));
    expect(report, contains('[최근 오류]'));
    expect(report, contains('StateError: keep-me'));
    expect(report, contains('[최근 로그 50줄]'));
    expect(report, isNot(contains('LOGMARKER-00')));
    expect(report, contains('LOGMARKER-49'));
  });
}

String _line({
  required String ts,
  required String lvl,
  required String ev,
  Map<String, Object?>? data,
}) {
  return jsonEncode({
    'ts': ts,
    'lvl': lvl,
    'tag': 'app',
    'ev': ev,
    'data': ?data,
  });
}

String _between(String report, String start, String end) {
  final from = report.indexOf(start);
  final to = report.indexOf(end);
  expect(from, greaterThanOrEqualTo(0), reason: 'missing $start');
  expect(to, greaterThan(from), reason: 'missing $end');
  return report.substring(from + start.length, to);
}
