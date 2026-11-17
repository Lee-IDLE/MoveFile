import 'dart:io';

const List<String> _virtualNames = [
  'vEthernet',
  'VirtualBox',
  'VMware',
  'Hyper-V',
  'WSL',
  'Docker',
  'Loopback',
  'Bluetooth',
];
const List<String> _wifiNames = ['Wi-Fi', 'WLAN', 'Wireless'];

/// §7.5 IPv4 candidates for the QR.
Future<List<String>> netCandidates() async {
  final List<NetworkInterface> interfaces;
  try {
    interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
      includeLoopback: false,
    );
  } catch (_) {
    return const [];
  }

  final scored = <({String ip, int score})>[];
  final seen = <String>{};
  for (final iface in interfaces) {
    final name = iface.name.toLowerCase();
    var score = 1;
    if (_wifiNames.any((n) => name.contains(n.toLowerCase()))) score = 0;
    if (_virtualNames.any((n) => name.contains(n.toLowerCase()))) score = 2;
    for (final address in iface.addresses) {
      final ip = address.address;
      if (!_isPrivate(ip) || !seen.add(ip)) continue;
      scored.add((ip: ip, score: score));
    }
  }
  scored.sort((a, b) => a.score.compareTo(b.score));
  return scored.take(4).map((entry) => entry.ip).toList();
}

bool _isPrivate(String ip) {
  final parts = ip.split('.').map(int.tryParse).toList();
  if (parts.length != 4 || parts.any((part) => part == null)) return false;
  final a = parts[0]!;
  final b = parts[1]!;
  if (a == 10) return true;
  if (a == 172 && b >= 16 && b <= 31) return true;
  if (a == 192 && b == 168) return true;
  return false;
}
