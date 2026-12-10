import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:luci_mobile/ilink/ilink_api.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';

const _token =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _fingerprint =
    '59DD30186C0F4E97DEE91E0D745A9654DA8BCABEB641DE1B9E55F526C99D5BAD';

void main() {
  test(
    'ILinkGatewayClient handles /v1/dashboard, HTML 502, LAN cooldown and non-idempotent POST',
    () async {
      final context = SecurityContext()
        ..useCertificateChain('test/fixtures/test_cert.pem')
        ..usePrivateKey('test/fixtures/test_key.pem');
      final server = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      addTearDown(() => server.close(force: true));

      var removeHits = 0;
      server.listen((request) {
        final response = request.response;
        if (request.uri.path == '/v1/dashboard') {
          response.headers.contentType = ContentType.json;
          response.write(
            jsonEncode({
              'apiVersion': 1,
              'data': {
                'status': {
                  'hostname': 'R3S-v110',
                  'model': 'NanoPi R3S',
                  'uptime': 500,
                  'load': [0.1, 0.2, 0.3],
                  'memory': {'total': 1000, 'available': 500},
                },
                'clients': [
                  {
                    'macaddr': '00:11:22:33:44:55',
                    'ipaddr': '192.168.100.2',
                    'hostname': 'pixel',
                  },
                ],
                'interfaces': [
                  {
                    'interface': 'lan',
                    'up': true,
                    'proto': 'static',
                    'device': 'br-lan',
                  },
                ],
                'services': [
                  {'id': 'openclash', 'label': 'OpenClash', 'running': true},
                ],
              },
            }),
          );
        } else if (request.uri.path == '/v1/status') {
          response.statusCode = 502;
          response.headers.contentType = ContentType.html;
          response.write('<html><body>502 Bad Gateway</body></html>');
        } else if (request.uri.path == '/v1/files/remove') {
          removeHits++;
          response.statusCode = 503;
          response.write(jsonEncode({'error': 'unavailable'}));
        } else {
          response.statusCode = 404;
        }
        response.close();
      });

      final client = ILinkGatewayClient();
      addTearDown(client.dispose);

      // 1. LAN-only profile (empty remoteUrl) works via 1-RTT /v1/dashboard.
      final lanOnly = ILinkProfile(
        remoteUrl: '',
        token: _token,
        lanUrl: 'https://localhost:${server.port}',
        certificateSha256: _fingerprint,
      );
      expect(ILinkGatewayClient.validateConfiguration(lanOnly), isNull);
      final dash = await client.load(lanOnly);
      expect(dash.hostname, 'R3S-v110');
      expect(dash.services.single['label'], 'OpenClash');
      expect(dash.clients.single.connectionLabel, '在线');

      // 2. HTML 502 error page yields ILinkApiException(502), not FormatException.
      await expectLater(
        client.json('GET', 'status'),
        throwsA(
          isA<ILinkApiException>().having(
            (e) => e.statusCode,
            'statusCode',
            502,
          ),
        ),
      );

      // 3. Non-idempotent POST never replays onto second endpoint.
      client.configure(
        ILinkProfile(
          remoteUrl: 'https://localhost:${server.port}',
          token: _token,
          lanUrl: 'https://localhost:${server.port}',
          certificateSha256: _fingerprint,
        ),
      );
      await expectLater(
        client.json('POST', 'files/remove', {'path': 'x'}),
        throwsA(isA<ILinkApiException>()),
      );
      expect(removeHits, 1);

      // 4. Failed testAndLoad never overwrites active profile.
      await expectLater(
        client.testAndLoad(
          const ILinkProfile(remoteUrl: 'https://127.0.0.1:1', token: _token),
        ),
        throwsA(isA<ILinkApiException>()),
      );
      final stillWorks = await client.load(lanOnly);
      expect(stillWorks.hostname, 'R3S-v110');
    },
  );
}
