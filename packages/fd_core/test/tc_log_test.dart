import 'dart:io';

import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

void main() {
  test('TC-70 secrets are masked, ids shortened, paths stay out of INFO', () async {
    final dir = await Directory.systemTemp.createTemp('fd_tc70_');
    addTearDown(() => dir.delete(recursive: true));
    await FdLog.init(dir, minLevel: FdLevel.debug);

    const deviceId = '3fa2abcd1234567890ef';
    const secretPath = 'secret-folder/a.jpg';
    FdLog.info('session', 'auth_ok', {
      'token': 'super-secret',
      'key': 'k',
      'priv': 'p',
      'secret': 's',
      'deviceId': deviceId,
      'path': secretPath,
      'mode': 'pair',
    });
    FdLog.debug('scan', 'share_selected', {'path': secretPath});

    final text = File('${dir.path}/fd.log').readAsStringSync();
    expect(text, isNot(contains('super-secret')));
    expect(text, contains('"token":"***"'));
    expect(text, contains('"key":"***"'));
    expect(text, contains('"priv":"***"'));
    expect(text, contains('"secret":"***"'));
    expect(text, contains('3fa2…ef'));
    expect(text, isNot(contains(deviceId)));

    final infoLine = text
        .split('\n')
        .firstWhere((line) => line.contains('"lvl":"INFO"'));
    expect(infoLine, isNot(contains(secretPath)));
    expect(infoLine, isNot(contains('photos')));
    final debugLine = text
        .split('\n')
        .firstWhere((line) => line.contains('"lvl":"DEBUG"'));
    expect(debugLine, contains(secretPath));
  });

  test(
    'TC-70 rotation keeps at most five log files',
    () async {
      final dir = await Directory.systemTemp.createTemp('fd_tc70r_');
      addTearDown(() => dir.delete(recursive: true));
      await FdLog.init(dir);
      final payload = 'x' * (5 * 1024 * 1024 + 64);
      for (var i = 0; i < 6; i++) {
        FdLog.info('app', 'bulk', {'n': i, 'blob': payload});
      }
      final names = dir
          .listSync()
          .map((entity) => entity.uri.pathSegments.last)
          .where((name) => name.startsWith('fd.log'))
          .toList();
      expect(names, hasLength(5));
      expect(names, isNot(contains('fd.log.5')));
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
