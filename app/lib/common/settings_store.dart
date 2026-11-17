import 'package:fd_core/fd_core.dart';

import 'json_store.dart';

/// Windows settings (§12.4).
class WindowsSettingsStore {
  WindowsSettingsStore(this._store);

  final JsonStore _store;
  String? lastSharePath;
  bool firewallBannerDismissed = false;

  Future<void> load() async {
    final data = _store.read();
    lastSharePath = data?['lastSharePath'] as String?;
    firewallBannerDismissed = data?['firewallBannerDismissed'] == true;
  }

  Future<void> save() async {
    await _store.write({
      'version': 1,
      'lastSharePath': lastSharePath,
      'firewallBannerDismissed': firewallBannerDismissed,
    });
  }
}

/// Android settings (§12.4).
class AndroidSettingsStore {
  AndroidSettingsStore(this._store);

  final JsonStore _store;
  String? lastTreeUri;
  String? lastTreeLabel;
  ConflictPolicy conflictPolicy = ConflictPolicy.copy;

  Future<void> load() async {
    final data = _store.read();
    lastTreeUri = data?['lastTreeUri'] as String?;
    lastTreeLabel = data?['lastTreeLabel'] as String?;
    conflictPolicy = data?['conflictPolicy'] == 'overwrite'
        ? ConflictPolicy.overwrite
        : ConflictPolicy.copy;
  }

  Future<void> save() async {
    await _store.write({
      'version': 1,
      'lastTreeUri': lastTreeUri,
      'lastTreeLabel': lastTreeLabel,
      'conflictPolicy': conflictPolicy.name,
    });
  }
}
