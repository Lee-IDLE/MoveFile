import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('fd_scan_');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('scans files first, then directories, sorted by name', () async {
    await File('${root.path}/b.txt').writeAsString('bb');
    await File('${root.path}/A.txt').writeAsString('a');
    await Directory('${root.path}/d').create();
    await File('${root.path}/d/inner.txt').writeAsString('inner');
    await Directory('${root.path}/c').create();

    final result = scanDirectory(root.path);
    final paths = result.entries.map((e) => e.p).toList();
    expect(paths, ['A.txt', 'b.txt', 'c', 'd', 'd/inner.txt']);
    expect(result.files, 3);
    expect(result.dirs, 2);
    expect(result.bytes, 2 + 1 + 5);
    expect(result.excluded, 0);
  });

  test('includes empty dirs, 0-byte and Korean names; excludes system files',
      () async {
    await Directory('${root.path}/빈 폴더').create();
    await File('${root.path}/empty.bin').writeAsBytes(const []);
    await File('${root.path}/한글 이름.txt').writeAsString('korean');
    await File('${root.path}/Thumbs.db').writeAsBytes(const [1, 2]);
    await File('${root.path}/desktop.ini').writeAsBytes(const [3]);

    final result = scanDirectory(root.path);
    final paths = result.entries.map((e) => e.p).toSet();
    expect(paths, containsAll(['빈 폴더', 'empty.bin', '한글 이름.txt']));
    expect(paths, isNot(contains('Thumbs.db')));
    expect(paths, isNot(contains('desktop.ini')));
    expect(result.excluded, 2);
    expect(
      result.entries.firstWhere((e) => e.p == 'empty.bin').s,
      0,
    );
    expect(
      result.entries.firstWhere((e) => e.p == '빈 폴더').d,
      isTrue,
    );
  });

  test('empty root scans to zero entries', () async {
    final result = scanDirectory(root.path);
    expect(result.entries, isEmpty);
    expect(result.files, 0);
    expect(result.dirs, 0);
    expect(result.bytes, 0);
  });

  test('root name sanitizing', () {
    expect(shareRootName(r'D:\'), 'Drive_D');
    expect(shareRootName(r'D:\Photos\2026'), '2026');
  });
}
