import 'package:fd_core/fd_core.dart';
import 'package:material_ui/material_ui.dart';

import 'json_store.dart';

String _nowIso() => DateTime.now().toUtc().toIso8601String();

class TrustedDevice {
  const TrustedDevice({
    required this.deviceId,
    required this.name,
    required this.publicKey,
    required this.pairedAt,
    required this.lastSeenAt,
  });

  final String deviceId;
  final String name;
  final String publicKey;
  final String pairedAt;
  final String lastSeenAt;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'name': name,
    'publicKey': publicKey,
    'pairedAt': pairedAt,
    'lastSeenAt': lastSeenAt,
  };

  static TrustedDevice? fromJson(Map<String, dynamic> json) {
    final deviceId = json['deviceId'];
    final name = json['name'];
    final publicKey = json['publicKey'];
    final pairedAt = json['pairedAt'];
    final lastSeenAt = json['lastSeenAt'];
    if (deviceId is! String ||
        name is! String ||
        publicKey is! String ||
        pairedAt is! String ||
        lastSeenAt is! String) {
      return null;
    }
    return TrustedDevice(
      deviceId: deviceId,
      name: name,
      publicKey: publicKey,
      pairedAt: pairedAt,
      lastSeenAt: lastSeenAt,
    );
  }
}

/// Windows trusted devices (§12.2).
class TrustedDeviceStore extends ChangeNotifier {
  TrustedDeviceStore(this._store);

  final JsonStore _store;
  final List<TrustedDevice> devices = <TrustedDevice>[];

  Future<void> load() async {
    devices.clear();
    final data = _store.read();
    for (final item in (data?['devices'] as List? ?? const [])) {
      if (item is Map) {
        final device = TrustedDevice.fromJson(Map<String, dynamic>.from(item));
        if (device != null) devices.add(device);
      }
    }
    notifyListeners();
  }

  TrustedDevice? find(String deviceId) {
    for (final device in devices) {
      if (device.deviceId == deviceId) return device;
    }
    return null;
  }

  Future<void> upsert(TrustedDevice device) async {
    final index = devices.indexWhere((d) => d.deviceId == device.deviceId);
    if (index >= 0) {
      final existing = devices[index];
      devices[index] = TrustedDevice(
        deviceId: device.deviceId,
        name: device.name,
        publicKey: device.publicKey,
        pairedAt: existing.pairedAt,
        lastSeenAt: device.lastSeenAt,
      );
    } else {
      devices.add(device);
    }
    await _save();
  }

  Future<void> touch(String deviceId) async {
    final index = devices.indexWhere((d) => d.deviceId == deviceId);
    if (index < 0) return;
    final device = devices[index];
    devices[index] = TrustedDevice(
      deviceId: device.deviceId,
      name: device.name,
      publicKey: device.publicKey,
      pairedAt: device.pairedAt,
      lastSeenAt: _nowIso(),
    );
    await _save();
  }

  Future<void> remove(String deviceId) async {
    devices.removeWhere((d) => d.deviceId == deviceId);
    await _save();
  }

  Future<void> _save() async {
    await _store.write({
      'version': 1,
      'devices': devices.map((d) => d.toJson()).toList(),
    });
    notifyListeners();
  }
}

class TrustedHost {
  const TrustedHost({
    required this.deviceId,
    required this.name,
    required this.publicKey,
    required this.hosts,
    required this.port,
    required this.pairedAt,
    required this.lastSeenAt,
  });

  final String deviceId;
  final String name;
  final String publicKey;
  final List<String> hosts;
  final int port;
  final String pairedAt;
  final String lastSeenAt;

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'name': name,
    'publicKey': publicKey,
    'hosts': hosts,
    'port': port,
    'pairedAt': pairedAt,
    'lastSeenAt': lastSeenAt,
  };

  static TrustedHost? fromJson(Map<String, dynamic> json) {
    final deviceId = json['deviceId'];
    final name = json['name'];
    final publicKey = json['publicKey'];
    final hosts = json['hosts'];
    final port = json['port'];
    final pairedAt = json['pairedAt'];
    final lastSeenAt = json['lastSeenAt'];
    if (deviceId is! String ||
        name is! String ||
        publicKey is! String ||
        hosts is! List ||
        port is! int ||
        pairedAt is! String ||
        lastSeenAt is! String) {
      return null;
    }
    return TrustedHost(
      deviceId: deviceId,
      name: name,
      publicKey: publicKey,
      hosts: hosts.whereType<String>().toList(),
      port: port,
      pairedAt: pairedAt,
      lastSeenAt: lastSeenAt,
    );
  }
}

/// Android trusted hosts (§12.3).
class TrustedHostStore extends ChangeNotifier {
  TrustedHostStore(this._store);

  final JsonStore _store;
  final List<TrustedHost> hosts = <TrustedHost>[];

  Future<void> load() async {
    hosts.clear();
    final data = _store.read();
    if (data == null && _store.file.existsSync()) {
      // Corrupt or unreadable: A1 would silently show the empty state.
      FdLog.warn('store', 'trusted_load_failed', {
        'file': 'trusted_hosts.json',
      });
    }
    var skipped = 0;
    for (final item in (data?['hosts'] as List? ?? const [])) {
      if (item is Map) {
        final host = TrustedHost.fromJson(Map<String, dynamic>.from(item));
        if (host != null) {
          hosts.add(host);
          continue;
        }
      }
      skipped++;
    }
    if (skipped > 0) {
      FdLog.warn('store', 'trusted_entry_skipped', {'count': skipped});
    }
    _sort();
    notifyListeners();
  }

  TrustedHost? find(String deviceId) {
    for (final host in hosts) {
      if (host.deviceId == deviceId) return host;
    }
    return null;
  }

  Future<void> upsert(TrustedHost host) async {
    final index = hosts.indexWhere((h) => h.deviceId == host.deviceId);
    if (index >= 0) {
      final existing = hosts[index];
      hosts[index] = TrustedHost(
        deviceId: host.deviceId,
        name: host.name,
        publicKey: host.publicKey,
        hosts: host.hosts,
        port: host.port,
        pairedAt: existing.pairedAt,
        lastSeenAt: host.lastSeenAt,
      );
    } else {
      hosts.add(host);
    }
    _sort();
    await _save();
  }

  Future<void> remove(String deviceId) async {
    hosts.removeWhere((h) => h.deviceId == deviceId);
    await _save();
  }

  void _sort() => hosts.sort((a, b) => b.lastSeenAt.compareTo(a.lastSeenAt));

  Future<void> _save() async {
    await _store.write({
      'version': 1,
      'hosts': hosts.map((h) => h.toJson()).toList(),
    });
    notifyListeners();
  }
}

String trustedNow() => _nowIso();
