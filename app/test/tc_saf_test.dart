import 'package:fd_core/fd_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/android/saf_dest_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('fd/saf');
  final childCalls = <String>[];
  final deletes = <String>[];
  final created = <Map<String, dynamic>>[];
  var createName = 'note.txt';
  var renameName = 'next.txt';
  var deny = false;

  Map<String, dynamic> doc(String name, String uri, {bool isDir = false, int size = 0}) => {
        'name': name,
        'uri': uri,
        'isDir': isDir,
        'size': size,
      };

  setUp(() {
    childCalls.clear();
    deletes.clear();
    created.clear();
    createName = 'note.txt';
    renameName = 'next.txt';
    deny = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (deny) {
        throw PlatformException(code: 'DEST_NO_PERMISSION', message: 'SecurityException');
      }
      switch (call.method) {
        case 'childDocs':
          final parent = call.arguments as String;
          childCalls.add(parent);
          if (parent == 'content://tree') {
            return [
              doc('Photos', 'content://photos', isDir: true),
              doc('.fdtmp-12-a1b2c3', 'content://tmp-own'),
              doc('.fdtmp-stale', 'content://tmp-user'),
              doc('.fdtmp-note.txt', 'content://tmp-note'),
              doc('.fdtmp-3-abcdef', 'content://tmp-dir', isDir: true),
            ];
          }
          if (parent == 'content://photos') {
            return [
              doc('Foo.TXT', 'content://foo', size: 4),
              ...created,
            ];
          }
          return <Map<String, dynamic>>[];
        case 'delete':
          deletes.add('${call.arguments}');
          return null;
        case 'createFile':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          created.add(doc(createName, 'content://created'));
          return {'uri': 'content://created', 'name': createName, 'asked': args['name']};
        case 'rename':
          return {'uri': 'content://renamed', 'name': renameName};
        case 'openWrite':
          return 7;
        case 'closeWrite':
        case 'write':
          return null;
        default:
          return null;
      }
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('TC-31 path cache, temp cleanup and case-insensitive stat', () async {
    final store = SafDestStore('content://tree');
    final root = await store.ensureRoot('Photos');
    expect(root, 'Photos');
    // §17.11-11 / TC-151: only ^\.fdtmp-\d+-[0-9a-f]{6}$ files, not every .fdtmp- name.
    expect(deletes, unorderedEquals(['content://tmp-own']));

    final before = childCalls.length;
    final stat = await store.stat('foo.txt');
    expect(stat, isNotNull);
    expect(stat!.size, 4);
    expect(stat.isDir, isFalse);
    final listed = childCalls.length;
    expect(listed, greaterThan(before));
    final again = await store.stat('FOO.txt');
    expect(again!.size, 4);
    expect(childCalls.length, listed);
  });

  test('TC-31 createFile name mismatch is FILE_WRITE_FAILED', () async {
    createName = 'note (1).txt';
    final store = SafDestStore('content://tree');
    await store.ensureRoot('Photos');
    await expectLater(
      store.openWrite('note.txt'),
      throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.FILE_WRITE_FAILED)),
    );
    expect(deletes, contains('content://created'));
  });

  test('TC-31 rename name mismatch is FILE_WRITE_FAILED', () async {
    final store = SafDestStore('content://tree');
    await store.ensureRoot('Photos');
    await store.openWrite('note.txt');
    renameName = 'not-next.txt';
    await expectLater(
      store.rename('note.txt', 'next.txt'),
      throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.FILE_WRITE_FAILED)),
    );
  });

  test('TC-31 SecurityException maps to DEST_NO_PERMISSION', () async {
    deny = true;
    final store = SafDestStore('content://tree');
    await expectLater(
      store.ensureRoot('Photos'),
      throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.DEST_NO_PERMISSION)),
    );
  });

  test('TC-31 nested documents stay under the share root at depth >= 3', () async {
    // Real tree URI vs per-document URI. Children are stored per parent, so a
    // create that passes the tree URI for a nested segment lands at the root.
    // SafPlugin.kt is not invoked; parent resolution on a device is 검증 이관
    // (tool/check_saf_parent.py covers the known flatten pattern in source).
    const treeUri = 'content://a/tree/primary:Download';
    final nodes = <String, Map<String, dynamic>>{};
    final children = <String, List<String>>{};
    final creates = <Map<String, String>>[];
    final handles = <int, String>{};
    var seq = 0;

    String docUri(String docId) => '$treeUri/document/$docId';

    String add(String parent, String name, {required bool isDir, int size = 0}) {
      final parentId = parent == treeUri
          ? 'primary:Download'
          : parent.substring(parent.indexOf('/document/') + '/document/'.length);
      final docId = '$parentId/$name';
      final uri = docUri(docId);
      nodes[uri] = {
        'name': name,
        'uri': uri,
        'isDir': isDir,
        'size': size,
      };
      children.putIfAbsent(parent, () => <String>[]).add(uri);
      creates.add({'parent': parent, 'name': name, 'uri': uri});
      return uri;
    }

    Set<String> relSet() {
      final out = <String>{};
      void walk(String parent, String prefix) {
        for (final uri in children[parent] ?? const <String>[]) {
          final node = nodes[uri]!;
          final rel = prefix.isEmpty ? '${node['name']}' : '$prefix/${node['name']}';
          out.add(rel);
          if (node['isDir'] == true) walk(uri, rel);
        }
      }

      walk(treeUri, '');
      return out;
    }

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'childDocs':
          final parent = call.arguments as String;
          return [
            for (final uri in children[parent] ?? const <String>[]) nodes[uri],
          ];
        case 'createDir':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          return add('${args['parent']}', '${args['name']}', isDir: true);
        case 'createFile':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final uri = add('${args['parent']}', '${args['name']}', isDir: false);
          return {'uri': uri, 'name': args['name']};
        case 'rename':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final uri = '${args['uri']}';
          final name = '${args['name']}';
          final node = nodes[uri];
          if (node == null) {
            throw PlatformException(code: 'FILE_WRITE_FAILED');
          }
          node['name'] = name;
          return {'uri': uri, 'name': name};
        case 'delete':
          final uri = '${call.arguments}';
          nodes.remove(uri);
          for (final list in children.values) {
            list.remove(uri);
          }
          return null;
        case 'openWrite':
          final handle = ++seq;
          handles[handle] = '${call.arguments}';
          return handle;
        case 'write':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          final uri = handles[(args['handle'] as num).toInt()];
          final bytes = args['bytes'];
          if (uri != null && bytes is Uint8List) {
            nodes[uri]!['size'] = bytes.length;
          }
          return null;
        case 'closeWrite':
          return null;
        default:
          return null;
      }
    });

    final store = SafDestStore(treeUri);
    expect(await store.ensureRoot('Photos'), 'Photos');
    await store.ensureDir('a');
    await store.ensureDir('a/b');
    await store.ensureDir('a/b/c');
    await store.ensureDir('a/empty');
    // First childDocs of a directory deletes leftover .fdtmp-* (§7.4.2).
    // A real transfer lists the parent before openWrite, so prime that here.
    expect(await store.stat('a/b/c/missing'), isNull);
    final writer = await store.openWrite('a/b/c/.fdtmp-1');
    await writer.write(Uint8List.fromList(const [1, 2, 3, 4]));
    await writer.close();
    await store.rename('a/b/c/.fdtmp-1', 'a/b/c/note.txt');

    expect(creates.where((call) => call['parent'] == treeUri).map((call) => call['name']), [
      'Photos',
    ]);
    final fileCreate = creates.singleWhere((call) => call['name'] == '.fdtmp-1');
    expect(fileCreate['parent'], isNot(treeUri));
    expect(fileCreate['parent'], contains('/document/'));
    expect(
      creates.singleWhere((call) => call['name'] == 'c')['parent'],
      isNot(treeUri),
    );
    expect(relSet(), {
      'Photos',
      'Photos/a',
      'Photos/a/b',
      'Photos/a/b/c',
      'Photos/a/b/c/note.txt',
      'Photos/a/empty',
    });
    final stat = await store.stat('a/b/c/note.txt');
    expect(stat, isNotNull);
    expect(stat!.isDir, isFalse);
    expect(stat.size, 4);
    final empty = await store.stat('a/empty');
    expect(empty, isNotNull);
    expect(empty!.isDir, isTrue);
  });
}
