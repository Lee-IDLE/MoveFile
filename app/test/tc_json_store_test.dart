import 'dart:convert';
import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:folder_download/common/json_store.dart';
import 'package:folder_download/common/settings_store.dart';

void main() {
  test('TC-71 atomic write, unknown version, missing conflictPolicy', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc71_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/settings.json');
    final store = JsonStore(file);
    await store.write({
      'version': 1,
      'conflictPolicy': 'overwrite',
    });
    expect(File('${file.path}.tmp').existsSync(), isFalse);
    expect(store.read()?['conflictPolicy'], 'overwrite');

    final partial = File('${file.path}.tmp');
    await partial.writeAsString('{"version":1,"broken":', flush: true);
    expect(store.read()?['conflictPolicy'], 'overwrite');
    await partial.delete();

    await file.writeAsString(jsonEncode({'version': 9, 'conflictPolicy': 'overwrite'}));
    expect(store.read(), isNull);
    expect(File('${file.path}.bak').existsSync(), isTrue);
    expect(file.existsSync(), isFalse);

    await file.writeAsString(jsonEncode({
      'version': 1,
      'lastTreeLabel': 'Pictures',
    }));
    final settings = AndroidSettingsStore(JsonStore(file));
    await settings.load();
    expect(settings.conflictPolicy, ConflictPolicy.copy);
    expect(settings.lastTreeLabel, 'Pictures');
  });

  test('overlapping writes to one store are applied in call order', () async {
    final dir = await Directory.systemTemp.createTemp('fd_json_');
    addTearDown(() => dir.delete(recursive: true));
    final store = JsonStore(File('${dir.path}/a.json'));

    // 페어링 저장(upsert)과 해제(remove)처럼 await 없이 겹치는 쓰기.
    final writes = <Future<void>>[
      for (var i = 0; i < 20; i++) store.write({'version': 1, 'n': i}),
    ];
    await Future.wait(writes);

    expect(store.read()!['n'], 19);
    expect(File('${dir.path}/a.json.tmp').existsSync(), isFalse);
  });

  test('a failed write does not block the writes queued after it', () async {
    final dir = await Directory.systemTemp.createTemp('fd_json_');
    addTearDown(() => dir.delete(recursive: true));
    final store = JsonStore(File('${dir.path}/missing/a.json'));

    await expectLater(store.write({'version': 1}), throwsA(isA<FileSystemException>()));
    await Directory('${dir.path}/missing').create();
    await store.write({'version': 1, 'ok': true});
    expect(jsonDecode(File('${dir.path}/missing/a.json').readAsStringSync())['ok'], isTrue);
  });
}
