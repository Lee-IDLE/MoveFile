import 'dart:convert';

import 'package:unorm_dart/unorm_dart.dart' as unorm;

String nfcNormalize(String value) => unorm.nfc(value);

const Set<int> _forbiddenCodes = {
  0x00, // NUL
  0x5c, // backslash
  0x3a, // :
  0x2a, // *
  0x3f, // ?
  0x22, // "
  0x3c, // <
  0x3e, // >
  0x7c, // |
};

bool _isForbidden(int codeUnit) =>
    codeUnit < 0x20 || _forbiddenCodes.contains(codeUnit);

/// §7.3 relative path rules.
bool validateRelPath(String path) {
  if (path.isEmpty || path.startsWith('/')) return false;
  for (final segment in path.split('/')) {
    if (segment.isEmpty || segment == '.' || segment == '..') return false;
    if (utf8.encode(segment).length > 255) return false;
    for (final unit in segment.codeUnits) {
      if (_isForbidden(unit)) return false;
    }
  }
  return true;
}

/// Makes a single path segment safe (§7.1 root name rule).
String sanitizeSegment(String value) {
  final normalized = nfcNormalize(value);
  final buffer = StringBuffer();
  for (final unit in normalized.codeUnits) {
    if (unit == 0x2f || _isForbidden(unit)) {
      buffer.write('_');
    } else {
      buffer.writeCharCode(unit);
    }
  }
  final result = buffer.toString();
  return result.isEmpty ? 'PC_Folder' : result;
}

/// Converts a Windows absolute path under [root] to a relative path (§7.3).
String normalizeFromWindows(String root, String absolute) {
  String clean(String p) {
    var value = nfcNormalize(p.replaceAll('\\', '/'));
    while (value.length > 1 && value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  final r = clean(root);
  final a = clean(absolute);
  if (a == r) return '';
  if (!a.startsWith('$r/')) return '';
  return a.substring(r.length + 1);
}

String parentOfRel(String rel) {
  final index = rel.lastIndexOf('/');
  return index < 0 ? '' : rel.substring(0, index);
}

String nameOfRel(String rel) {
  final index = rel.lastIndexOf('/');
  return index < 0 ? rel : rel.substring(index + 1);
}

String joinRel(String parent, String name) =>
    parent.isEmpty ? name : '$parent/$name';

/// §7.4.2/§17.11-5: `stem (n).ext`, or `name (n)` without an extension.
String numberedName(String name, int n) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name ($n)';
  return '${name.substring(0, dot)} ($n)${name.substring(dot)}';
}

const Set<String> _reservedNames = {
  'con',
  'prn',
  'aux',
  'nul',
  'com1',
  'com2',
  'com3',
  'com4',
  'com5',
  'com6',
  'com7',
  'com8',
  'com9',
  'lpt1',
  'lpt2',
  'lpt3',
  'lpt4',
  'lpt5',
  'lpt6',
  'lpt7',
  'lpt8',
  'lpt9',
};

/// True when a name is a Windows reserved device name (extension included).
bool isWindowsReservedName(String name) {
  final stem = name.split('.').first.trimRight();
  return _reservedNames.contains(nfcNormalize(stem).toLowerCase());
}

/// §17.6: `validateRelPath` plus Windows-only name rules.
bool validateWindowsRelPath(String rel) {
  if (!validateRelPath(rel)) return false;
  for (final segment in rel.split('/')) {
    if (isWindowsReservedName(segment)) return false;
    if (segment.endsWith('.') || segment.endsWith(' ')) return false;
  }
  return true;
}

/// §17.11-7: a root folder name that Windows can create.
String windowsSafeName(String? name) {
  if (name == null || name.isEmpty) return 'Phone_Folder';
  final normalized = nfcNormalize(name);
  final buffer = StringBuffer();
  for (final unit in normalized.codeUnits) {
    if (unit == 0x2f || _isForbidden(unit)) {
      buffer.write('_');
    } else {
      buffer.writeCharCode(unit);
    }
  }
  var result = buffer.toString().replaceFirst(RegExp(r'[. ]+$'), '');
  if (result.isEmpty) return 'Phone_Folder';
  if (isWindowsReservedName(result)) result = '_$result';
  return result;
}
