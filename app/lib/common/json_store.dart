import 'dart:convert';
import 'dart:io';

/// Atomic JSON file store (§12). Unknown versions are moved to `.bak`.
class JsonStore {
  JsonStore(this.file);

  final File file;

  Map<String, dynamic>? read({int version = 1}) {
    try {
      if (!file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic>) return null;
      if (decoded['version'] != version) {
        try {
          file.renameSync('${file.path}.bak');
        } catch (_) {}
        return null;
      }
      return decoded;
    } catch (_) {
      return null;
    }
  }

  Future<void>? _tail;

  /// 쓰기는 호출한 순서대로 하나씩 한다. 임시 파일 이름이 하나뿐이라 겹치면
  /// 먼저 끝난 쪽이 rename한 뒤 나중 쪽 rename이 ENOENT로 실패한다.
  /// 내용은 호출 시점에 굳혀 둔다(나중에 실행돼도 그 시점의 상태가 저장된다).
  /// 진행 중인 쓰기가 없으면 바로 쓴다(미리 만든 Future를 들고 있지 않는다).
  Future<void> write(Map<String, Object?> data) {
    final json = jsonEncode(data);
    final previous = _tail;
    final run = previous == null ? _writeNow(json) : previous.then((_) => _writeNow(json));
    late final Future<void> tail;
    tail = run.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (identical(_tail, tail)) _tail = null;
    });
    _tail = tail;
    return run;
  }

  Future<void> _writeNow(String json) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(json, flush: true);
    await tmp.rename(file.path);
  }
}
