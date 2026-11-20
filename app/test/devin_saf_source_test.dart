// Self-check for the SAF send sources (§17.5). New file.
import 'dart:typed_data';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/saf_file_source.dart';

class _FakeApi implements SafSourceApi {
  _FakeApi(this.children, this.docs);

  final Map<String, List<Map<String, dynamic>>> children;
  final Map<String, Map<String, dynamic>> docs;

  @override
  Future<List<Map<String, dynamic>>> childDocs(String parentDocUri) async =>
      children[parentDocUri] ?? const [];

  @override
  Future<Map<String, dynamic>?> queryDoc(String docUri) async => docs[docUri];

  @override
  Future<String> sha256(String docUri) async => 'hash';

  @override
  Future<int> openRead(String docUri) async => 1;

  @override
  Future<Uint8List> read(int handle, int max) async => Uint8List(0);

  @override
  Future<void> closeRead(int handle) async {}
}

Map<String, dynamic> _doc(
  String name,
  String uri, {
  bool isDir = false,
  int size = 0,
  bool virtual = false,
}) =>
    {
      'name': name,
      'uri': uri,
      'isDir': isDir,
      'size': size,
      'virtual': virtual,
    };

void main() {
  test('§17.5 tree scan keeps files-first order and numbers duplicates',
      () async {
    final api = _FakeApi(
      {
        'tree:root': [
          _doc('b.txt', 'doc:b', size: 1),
          _doc('a', 'doc:a', isDir: true),
          _doc('X.txt', 'doc:x1', size: 2),
          _doc('x.txt', 'doc:x2', size: 0),
          _doc('Thumbs.db', 'doc:thumb', size: 3),
          _doc('bad:name.txt', 'doc:bad', size: 4),
        ],
      },
      const {},
    );
    final source = SafTreeSource(
      treeUri: 'tree:root',
      label: '내장 저장공간/DCIM/Camera',
      api: api,
    );
    final scan = await source.scan();

    expect(source.rootName, 'Camera');
    expect(source.kind, ShareKind.folder);
    expect(scan.files, 3);
    expect(scan.dirs, 1);
    expect(scan.excluded, 2);
    expect(scan.entries.map((entry) => entry.p).toList(), [
      'b.txt',
      'X.txt',
      'x (1).txt',
      'a',
    ]);
    expect(scan.entries.map((entry) => entry.i).toList(), [1, 2, 3, 4]);
    expect(scan.entries.last.d, isTrue);
  });

  test('§17.5 tree scan drops unknown-size and virtual files', () async {
    final api = _FakeApi(
      {
        'tree:root': [
          _doc('cloud.doc', 'doc:cloud', size: -1),
          _doc('stream.doc', 'doc:stream', size: 5, virtual: true),
          _doc('real.txt', 'doc:real', size: 5),
        ],
      },
      const {},
    );
    final scan = await SafTreeSource(
      treeUri: 'tree:root',
      label: 'Camera',
      api: api,
    ).scan();
    expect(scan.entries.map((entry) => entry.p).toList(), ['real.txt']);
    expect(scan.excluded, 2);
  });

  test('§17.5 picked files re-query, exclude and number duplicates', () async {
    final api = _FakeApi(const {}, {
      'doc:1': _doc('note.txt', 'doc:1', size: 3),
      'doc:2': _doc('Note.txt', 'doc:2', size: 4),
      'doc:3': _doc('gone.txt', 'doc:3', size: 5, virtual: true),
    });
    final source = SafFilesSource(
      const [
        PickedDoc(uri: 'doc:1', name: 'note.txt', size: 3),
        PickedDoc(uri: 'doc:2', name: 'Note.txt', size: 4),
        PickedDoc(uri: 'doc:3', name: 'gone.txt', size: 5),
        PickedDoc(uri: 'doc:missing', name: 'missing.txt', size: 1),
      ],
      api: api,
    );
    final scan = await source.scan();
    expect(source.kind, ShareKind.files);
    expect(source.rootName, '');
    expect(scan.dirs, 0);
    expect(scan.entries.map((entry) => entry.p).toList(), [
      'Note.txt',
      'note (1).txt',
    ]);
    expect(scan.excluded, 2);
  });
}
