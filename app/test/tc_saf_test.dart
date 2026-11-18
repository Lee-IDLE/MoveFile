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
              doc('.fdtmp-stale', 'content://tmp'),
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
    expect(deletes, contains('content://tmp'));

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
}
