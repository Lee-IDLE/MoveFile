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
