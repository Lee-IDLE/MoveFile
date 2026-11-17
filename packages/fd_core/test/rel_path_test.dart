import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

void main() {
  test('valid relative paths', () {
    expect(validateRelPath('a'), isTrue);
    expect(validateRelPath('a/b.txt'), isTrue);
    expect(validateRelPath('사진/2026/한글 파일.jpg'), isTrue);
    expect(validateRelPath('.hidden'), isTrue);
    expect(validateRelPath('dir/file (1).txt'), isTrue);
  });

  test('invalid relative paths', () {
    expect(validateRelPath(''), isFalse);
    expect(validateRelPath('/a'), isFalse);
    expect(validateRelPath('a/'), isFalse);
    expect(validateRelPath('a//b'), isFalse);
    expect(validateRelPath('a/./b'), isFalse);
    expect(validateRelPath('a/../b'), isFalse);
    expect(validateRelPath('a:b'), isFalse);
    expect(validateRelPath(r'a\b'), isFalse);
    expect(validateRelPath('a*b'), isFalse);
    expect(validateRelPath('a?b'), isFalse);
    expect(validateRelPath('a"b'), isFalse);
    expect(validateRelPath('a<b'), isFalse);
    expect(validateRelPath('a>b'), isFalse);
    expect(validateRelPath('a|b'), isFalse);
    expect(validateRelPath('a\u0001b'), isFalse);
    expect(validateRelPath('a' * 256), isFalse);
  });

  test('segment sanitizing', () {
    expect(sanitizeSegment('a:b*c?'), 'a_b_c_');
    expect(sanitizeSegment(''), 'PC_Folder');
    expect(sanitizeSegment('사진'), '사진');
  });

  test('windows absolute path to relative', () {
    expect(
      normalizeFromWindows(r'D:\Photos', r'D:\Photos\a\b.txt'),
      'a/b.txt',
    );
    expect(
      normalizeFromWindows('D:\\Photos\\', 'D:\\Photos\\한글.txt'),
      '한글.txt',
    );
    expect(normalizeFromWindows(r'D:\Photos', r'E:\Other\b.txt'), '');
  });
}
