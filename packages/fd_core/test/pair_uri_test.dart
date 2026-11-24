import 'package:fd_core/fd_core.dart';
import 'package:test/test.dart';

void main() {
  final publicKey = randomBytes(32);
  final token = randomBytes(16);

  test('QR URI round trip', () {
    final uri = PairUri(
      deviceId: 'a' * 32,
      name: '데스크톱 PC',
      publicKey: publicKey,
      token: token,
      port: 47823,
      hosts: ['192.168.0.12', '10.0.0.5'],
    );
    final parsed = PairUri.parse(uri.encode());
    expect(parsed.deviceId, 'a' * 32);
    expect(parsed.name, '데스크톱 PC');
    expect(parsed.publicKey, publicKey);
    expect(parsed.token, token);
    expect(parsed.port, 47823);
    expect(parsed.hosts, ['192.168.0.12', '10.0.0.5']);
    expect(uri.encode(), startsWith('fd1://pair?v=2&'));
    final v1 = uri.encode().replaceFirst('v=2', 'v=1');
    final parsedV1 = PairUri.parse(v1);
    expect(parsedV1.token, token, reason: 'v=1 is not QR_INVALID');
  });

  test('QR URI rejects invalid input', () {
    final valid = PairUri(
      deviceId: 'b' * 32,
      name: 'PC',
      publicKey: publicKey,
      token: token,
      port: 47823,
      hosts: ['192.168.0.2'],
    ).encode();

    final bad = <String>[
      'https://pair?v=1',
      'fd1://other?v=1',
      valid.replaceFirst('v=2', 'v=3'),
      valid.replaceFirst('v=2&', ''),
      valid.replaceFirst('p=47823', 'p=0'),
      valid.replaceFirst('p=47823', 'p=99999'),
      valid.replaceFirst(RegExp(r'h=[^&]*'), 'h='),
      valid.replaceFirst('t=${b64urlEncode(token)}', 't=${b64urlEncode(token.sublist(0, 15))}'),
      valid.replaceFirst('k=${b64urlEncode(publicKey)}', 'k=${b64urlEncode(publicKey.sublist(0, 31))}'),
      'not a uri',
    ];
    for (final raw in bad) {
      expect(
        () => PairUri.parse(raw),
        throwsA(isA<FdError>().having((e) => e.code, 'code', FdErrorCode.QR_INVALID)),
        reason: raw,
      );
    }
  });
}
