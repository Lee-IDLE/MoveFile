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

  Future<void> write(Map<String, Object?> data) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(data), flush: true);
    await tmp.rename(file.path);
  }
}
