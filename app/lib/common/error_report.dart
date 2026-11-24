import 'dart:convert';

/// 보고서 머리에 들어가는 실행 환경(§16.1).
class ReportEnv {
  const ReportEnv({
    required this.appVersion,
    required this.buildMode,
    required this.os,
    this.deviceModel,
    required this.generatedAt,
  });

  final String appVersion;
  final String buildMode;
  final String os;
  final String? deviceModel;
  final DateTime generatedAt;
}

/// 가릴 이름 목록(§16.1, 결정 H4).
class RedactContext {
  const RedactContext({this.pcNames = const [], this.deviceNames = const []});

  final List<String> pcNames;
  final List<String> deviceNames;
}

const Set<String> _errorEvents = {
  'crash',
  'native_crash',
  'connect_fail',
  'auth_fail',
  'conn_lost',
  'error',
  'file_fail',
};

const int _maxReportChars = 60000;
const int _logTailLines = 50;
const int _maxErrorLines = 10;
const int _maxStackLines = 20;

/// 오류 보기 화면의 평문 보고서(§16.1). 순수 Dart: Flutter에 의존하지 않는다.
String buildErrorReport({
  required ReportEnv env,
  required List<String> logLines,
  RedactContext ctx = const RedactContext(),
}) {
  final head = StringBuffer()
    ..writeln('FolderDownload 오류 보고')
    ..writeln('앱: ${env.appVersion} (${env.buildMode})')
    ..writeln(
      'OS: ${env.os}${env.deviceModel == null ? '' : ' · ${env.deviceModel}'}',
    )
    ..writeln('생성: ${env.generatedAt.toUtc().toIso8601String()}')
    ..writeln()
    ..writeln('[최근 오류]');

  final errors = _recentErrors(logLines);
  if (errors.isEmpty) {
    head.writeln('없음');
  } else {
    for (final line in errors) {
      head.writeln(line);
    }
  }

  final tail = logLines.length <= _logTailLines
      ? List<String>.of(logLines)
      : logLines.sublist(logLines.length - _logTailLines);

  String compose(List<String> lines) {
    final buffer = StringBuffer(head)..writeln()..writeln('[최근 로그 $_logTailLines줄]');
    for (final line in lines) {
      buffer.writeln(line);
    }
    return buffer.toString();
  }

  var report = compose(tail);
  var start = 0;
  while (report.length > _maxReportChars && start < tail.length) {
    start++;
    report = compose(tail.sublist(start));
  }
  return redactForReport(report, ctx: ctx);
}

/// 보고서에서 IP·이름·경로를 가린다(§16.1, 결정 H4).
String redactForReport(
  String text, {
  RedactContext ctx = const RedactContext(),
}) {
  var out = text;

  // §18.16-4: the relay room ID is a secret and must not reach a report.
  out = out.replaceAllMapped(_roomPath, (_) => '/v1/room/***');

  final pcs = List<String>.of(ctx.pcNames);
  final devices = List<String>.of(ctx.deviceNames);
  for (final match in _nameKeys.allMatches(out)) {
    final value = _jsonString(match.group(2)!);
    if (value.isEmpty) continue;
    final list = match.group(1) == 'name' ? pcs : devices;
    if (!list.contains(value)) list.add(value);
  }
  for (var i = 0; i < pcs.length; i++) {
    if (pcs[i].isEmpty) continue;
    out = out.replaceAll(pcs[i], 'PC-${i + 1}');
  }
  for (var i = 0; i < devices.length; i++) {
    if (devices[i].isEmpty) continue;
    out = out.replaceAll(devices[i], '기기-${i + 1}');
  }

  out = out.replaceAllMapped(_contentUri, (match) {
    final name = _lastSegment(_percentDecode(match[0]!));
    return name.isEmpty ? '…' : '…/$name';
  });
  out = out.replaceAllMapped(_windowsPath, (match) {
    final name = _lastSegment(match[0]!);
    return name.isEmpty ? '…' : '…/$name';
  });
  out = out.replaceAllMapped(_uncPath, (match) {
    final name = _lastSegment(match[0]!);
    return name.isEmpty ? '…' : '…/$name';
  });
  out = out.replaceAllMapped(_posixPath, (match) {
    final name = _lastSegment(match[0]!);
    return name.isEmpty ? '…' : '…/$name';
  });

  return out.replaceAllMapped(_ipv4, (match) {
    final full = match[0]!;
    if (full == '127.0.0.1' || full == '0.0.0.0') return full;
    return '${match[1]}.${match[2]}.x.x';
  });
}

final RegExp _nameKeys = RegExp(r'"(name|deviceName)"\s*:\s*"((?:[^"\\]|\\.)*)"');
final RegExp _roomPath = RegExp(r'/v1/room/[A-Za-z0-9_-]{43}');
final RegExp _ipv4 = RegExp(r'\b(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})\b');
final RegExp _contentUri = RegExp(r'content://[^\s"<>]+');
final RegExp _windowsPath = RegExp(r'[A-Za-z]:\\[^\s"<>|]*');
final RegExp _uncPath = RegExp(r'\\\\[^\s"<>|]+');
final RegExp _posixPath = RegExp(r'/(?:storage|sdcard|data|home|Users)/[^\s"<>]*');

List<String> _recentErrors(List<String> logLines) {
  final selected = <List<String>>[];
  for (final line in logLines) {
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } catch (_) {
      continue;
    }
    if (decoded is! Map) continue;
    final level = decoded['lvl'];
    final event = decoded['ev'];
    final isError = level == 'ERROR' || (event is String && _errorEvents.contains(event));
    if (!isError) continue;
    final entry = <String>[
      '${decoded['ts'] ?? ''} ${level ?? ''} ${event ?? ''}'
          '${_summary(decoded['data'])}'.trimRight(),
    ];
    final data = decoded['data'];
    final stack = data is Map ? data['stack'] : null;
    if (stack is String && stack.trim().isNotEmpty) {
      final lines = stack
          .split('\n')
          .where((value) => value.trim().isNotEmpty)
          .take(_maxStackLines);
      for (final value in lines) {
        entry.add('  $value');
      }
    }
    selected.add(entry);
  }
  final tail = selected.length <= _maxErrorLines
      ? selected
      : selected.sublist(selected.length - _maxErrorLines);
  return [for (final entry in tail) entry.join('\n')];
}

String _summary(Object? data) {
  if (data is! Map) return '';
  final type = data['type'];
  final msg = data['msg'];
  if (type is String && type.isNotEmpty) {
    return msg is String && msg.isNotEmpty ? ' $type: $msg' : ' $type';
  }
  if (msg is String && msg.isNotEmpty) return ' $msg';
  final code = data['code'];
  if (code is String && code.isNotEmpty) return ' $code';
  final parts = <String>[];
  data.forEach((key, value) {
    if (key == 'stack' || value == null) return;
    parts.add('$key=$value');
  });
  return parts.isEmpty ? '' : ' ${parts.join(' ')}';
}

String _jsonString(String raw) {
  try {
    final value = jsonDecode('"$raw"');
    return value is String ? value : raw;
  } catch (_) {
    return raw;
  }
}

String _percentDecode(String value) {
  try {
    return Uri.decodeComponent(value);
  } catch (_) {
    return value;
  }
}

String _lastSegment(String value) {
  final parts = value.split(RegExp(r'[/\\:]'));
  for (var i = parts.length - 1; i >= 0; i--) {
    final part = parts[i].trim();
    if (part.isNotEmpty && part != 'content') return part;
  }
  return '';
}
