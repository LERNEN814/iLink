import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as p;
import 'package:luci_mobile/ilink/files_page.dart';
import 'package:luci_mobile/ilink/ilink_api.dart';
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_l10n.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';
import 'package:luci_mobile/ilink/ilink_ops.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';

class _RichStorageFileService extends FileService {
  _RichStorageFileService(this._health) : super.fake(const []);

  final DiskHealth _health;

  @override
  Future<StorageState> storage() async => StorageState(
    mounted: _health.mounted,
    root: _health.root,
    device: _health.device,
    total: _health.total,
    available: _health.available,
  );

  @override
  Future<DiskHealth> diskHealth() async => _health;
}

Widget _appHost(Widget home, {ILinkController? controller}) {
  final app = p.PrismApp(
    theme: ILinkTheme.of(Brightness.dark),
    darkTheme: ILinkTheme.of(Brightness.dark),
    themeMode: p.ThemeMode.dark,
    localizationsDelegates: const [ILinkUiLocalizations.delegate],
    builder: (context, child) {
      final size = MediaQuery.sizeOf(context);
      return p.ViewScope(size: size, isMobile: true, child: child!);
    },
    home: home,
  );
  if (controller == null) return app;
  return ProviderScope(
    overrides: [iLinkProvider.overrideWith((ref) => controller)],
    child: app,
  );
}

void main() {
  group('v1.2.0 models', () {
    test(
      'parse ClientPolicy, OpenClashRule, FailoverResult, WatchdogStatus',
      () {
        final cp = ClientPolicy.fromJson(const {
          'ip': '192.168.100.50',
          'mac': 'AA:BB:CC:DD:EE:FF',
          'policy': 'direct',
          'limitMbps': 50,
        });
        expect(cp.policyLabel, '强制直连');
        expect(cp.badgeText, '强制直连 · 限速 50M');

        final rule = OpenClashRule.fromJson(const {
          'target': 'example.com',
          'kind': 'domain',
          'action': 'proxy',
          'group': '🎯 最终出口',
        });
        expect(rule.actionLabel, '🎯 最终出口');

        final fo = FailoverResult.fromJson(const {
          'checked': true,
          'switched': true,
          'group': '🎯 最终出口',
          'from': 'NodeA',
          'to': 'NodeB',
          'delay': 88,
        });
        expect(fo.switched, isTrue);
        expect(fo.to, 'NodeB');
        expect(fo.delay, 88);

        final wd = WatchdogStatus.fromJson(const {
          'enabled': true,
          'group': '🎯 最终出口',
          'history': ['2026-12-11 NodeA -> NodeB (88ms)'],
        });
        expect(wd.enabled, isTrue);
        expect(wd.history.single, contains('NodeB'));
      },
    );

    test('parse DiskHealth, PortsOverview, TunnelCertStatus', () {
      final dh = DiskHealth.fromJson(const {
        'mounted': true,
        'root': '/mnt/data_sdb1',
        'device': '/dev/sda1',
        'blockDevice': '/dev/sda',
        'fsType': 'exfat',
        'readOnly': false,
        'model': 'Lenovo thinkplus 1TB',
        'total': 1000000000,
        'available': 800000000,
        'io': {
          'reads': 10,
          'writes': 20,
          'bytesRead': 4096,
          'bytesWritten': 8192,
        },
        'smartSupported': false,
        'health': 'UNSUPPORTED',
        'smartNote': '当前 USB 存储桥接芯片不支持 SMART 透传',
      });
      expect(dh.model, 'Lenovo thinkplus 1TB');
      expect(dh.bytesWritten, 8192);
      expect(dh.smartSupported, isFalse);

      final ports = PortsOverview.fromJson(const {
        'redirects': [
          {
            'name': 'nas-https',
            'proto': 'tcp',
            'srcPort': '9443',
            'destIp': '192.168.100.20',
            'destPort': '443',
            'enabled': true,
          },
        ],
        'upnp': [
          {
            'proto': 'UDP',
            'extPort': '51820',
            'destIp': '192.168.100.2',
            'intPort': '51820',
            'desc': 'WireGuard',
          },
        ],
      });
      expect(ports.redirects.single.srcPort, '9443');
      expect(ports.upnp.single.desc, 'WireGuard');

      final tc = TunnelCertStatus.fromJson(const {
        'ddnsto': {
          'running': true,
          'enabled': true,
          'address': 'https://demo.tocmcc.cn:443',
          'routerId': 'abc123',
        },
        'cert': {
          'subject': 'CN = iStoreOS',
          'notAfter': 'Jan 31 15:26:24 2027 GMT',
          'daysRemaining': 51,
          'fingerprint': '21E23F9A',
          'lanUrl': 'https://192.168.100.1:8443',
        },
      });
      expect(tc.ddnstoRunning, isTrue);
      expect(tc.certDaysRemaining, 51);
      expect(tc.certFingerprint, '21E23F9A');
    });
  });

  group('v1.2.0 widgets', () {
    testWidgets(
      'ILinkLogViewerPage, ILinkPortsPage and ILinkTunnelCertCard render',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final svc = SystemInfoService(ILinkGatewayClient());
        await tester.pumpWidget(
          _appHost(
            ILinkLogViewerPage(
              service: svc,
              initialLines: const ['Dec 11 ilink-gateway: ready'],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('ilink-gateway: ready'), findsOneWidget);

        await tester.pumpWidget(
          _appHost(
            ILinkPortsPage(
              service: svc,
              initialData: const PortsOverview(
                redirects: [
                  PortRedirect(
                    name: 'ssh-forward',
                    proto: 'tcp',
                    srcPort: '2222',
                    destIp: '192.168.100.10',
                    destPort: '22',
                  ),
                ],
                upnp: [],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('ssh-forward'), findsOneWidget);

        final controller = ILinkController()
          ..profile = const ILinkProfile(
            remoteUrl: 'https://demo.tocmcc.cn',
            token:
                'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
            lanUrl: 'https://192.168.100.1:8443',
            certificateSha256: '21E23F9A',
          );
        await tester.pumpWidget(
          _appHost(
            const p.Surface(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: ILinkTunnelCertCard(
                  initialStatus: TunnelCertStatus(
                    ddnstoRunning: true,
                    ddnstoEnabled: true,
                    ddnstoAddress: 'https://demo.tocmcc.cn:443',
                    certNotAfter: 'Jan 31 15:26:24 2027 GMT',
                    certDaysRemaining: 51,
                    certFingerprint: '21:E2:3F:9A',
                    certLanUrl: 'https://192.168.100.1:8443',
                  ),
                ),
              ),
            ),
            controller: controller,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('与本机固定指纹一致'), findsOneWidget);
        expect(find.text('复制新设备配对摘要'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('FilesPage renders USB DiskHealth card and expands details', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final controller = ILinkController()
        ..profile = const ILinkProfile(
          remoteUrl: 'https://home.ddnsto.com',
          token:
              'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        )
        ..data = ILinkData(
          status: const {'mounts': []},
          clients: const [],
          interfaces: const [],
          transport: 'DDNSTO',
          fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
        );

      await tester.pumpWidget(
        _appHost(
          FilesPage(
            service: _RichStorageFileService(
              const DiskHealth(
                mounted: true,
                root: '/mnt/data_sdb1',
                device: '/dev/sda1',
                fsType: 'exfat',
                model: 'Lenovo thinkplus 1TB',
                total: 1000000000,
                available: 750000000,
                smartNote: '当前 USB 存储桥接芯片不支持 SMART 透传',
              ),
            ),
          ),
          controller: controller,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('外接存储健康'), findsOneWidget);
      await tester.tap(find.text('外接存储健康'));
      await tester.pumpAndSettle();
      expect(find.text('Lenovo thinkplus 1TB'), findsOneWidget);
      expect(find.text('安全卸载'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
