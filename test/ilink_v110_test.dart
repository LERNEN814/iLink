import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' as p;
import 'package:luci_mobile/ilink/dashboard_page.dart';
import 'package:luci_mobile/ilink/files_page.dart';
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_home.dart';
import 'package:luci_mobile/ilink/ilink_l10n.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';
import 'package:luci_mobile/ilink/ilink_settings.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_traffic.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';

const _token =
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

class _FakeStorageFileService extends FileService {
  _FakeStorageFileService(this._storage) : super.fake(const []);

  final StorageState _storage;

  @override
  Future<StorageState> storage() async => _storage;
}

void main() {
  group('v1.1.0 regression tests', () {
    test(
      'theme index maps consistently between mode names and indices',
      () async {
        final controller = ILinkController();
        expect(controller.themeIndex, 0);
        expect(controller.themeMode, 'system');

        // Calling setThemeMode updates themeIndex consistently (no channel in unit test -> ignore MissingPlugin).
        for (final pair in [('light', 1), ('dark', 2), ('system', 0)]) {
          try {
            await controller.setThemeMode(pair.$1);
          } catch (_) {}
          expect(controller.themeIndex, pair.$2);
          expect(controller.themeMode, pair.$1);
        }
        controller.dispose();
      },
    );

    test(
      'TrafficChartPainter repaints on revision and theme color changes',
      () {
        final a = TrafficChartPainter(
          points: const [TrafficPoint(0, 0), TrafficPoint(10, 5)],
          capacity: 60,
          revision: 1,
          down: const Color(0xFF111111),
          up: const Color(0xFF222222),
          grid: const Color(0xFF333333),
        );
        final same = TrafficChartPainter(
          points: const [TrafficPoint(0, 0), TrafficPoint(10, 5)],
          capacity: 60,
          revision: 1,
          down: const Color(0xFF111111),
          up: const Color(0xFF222222),
          grid: const Color(0xFF333333),
        );
        final nextRev = TrafficChartPainter(
          points: const [TrafficPoint(0, 0), TrafficPoint(0, 0)],
          capacity: 60,
          revision: 2,
          down: const Color(0xFF111111),
          up: const Color(0xFF222222),
          grid: const Color(0xFF333333),
        );
        final nextColor = TrafficChartPainter(
          points: const [TrafficPoint(0, 0), TrafficPoint(10, 5)],
          capacity: 60,
          revision: 1,
          down: const Color(0xFFAAAAAA),
          up: const Color(0xFF222222),
          grid: const Color(0xFF333333),
        );
        expect(a.shouldRepaint(same), isFalse);
        expect(nextRev.shouldRepaint(a), isTrue);
        expect(nextColor.shouldRepaint(a), isTrue);
      },
    );

    testWidgets('ILinkHome preserves Dashboard state across tab switches', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final controller = ILinkController()
        ..profile = const ILinkProfile(
          remoteUrl: 'https://home.ddnsto.com',
          token: _token,
        )
        ..data = ILinkData(
          status: const {
            'hostname': 'iStoreOS',
            'model': 'NanoPi R3S',
            'uptime': 1200,
            'load': [0.1],
            'memory': {'total': 1000, 'available': 500},
          },
          clients: const [],
          interfaces: const [],
          transport: 'DDNSTO',
          fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [iLinkProvider.overrideWith((ref) => controller)],
          child: p.PrismApp(
            theme: ILinkTheme.of(Brightness.light),
            darkTheme: ILinkTheme.of(Brightness.dark),
            liquidGlass: p.LiquidGlassQuality.standard,
            localizationsDelegates: const [ILinkUiLocalizations.delegate],
            builder: (context, child) {
              final size = MediaQuery.sizeOf(context);
              return p.ViewScope(size: size, isMobile: true, child: child!);
            },
            home: const ILinkHome(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      final dashboardBefore = tester.state(find.byType(DashboardPage));
      await tester.tap(find.text('工具'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('概览'));
      await tester.pump(const Duration(milliseconds: 300));
      final dashboardAfter = tester.state(find.byType(DashboardPage));

      expect(
        identical(dashboardBefore, dashboardAfter),
        isTrue,
        reason: 'IndexedStack must not destroy tab state on navigation switch',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('ILinkSettingsPage pops when editing connection settings', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final controller = ILinkController()
        ..profile = const ILinkProfile(
          remoteUrl: 'https://home.ddnsto.com',
          token: _token,
        )
        ..data = ILinkData(
          status: const {'hostname': 'iStoreOS'},
          clients: const [],
          interfaces: const [],
          transport: 'DDNSTO',
          fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
        );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [iLinkProvider.overrideWith((ref) => controller)],
          child: p.PrismApp(
            theme: ILinkTheme.of(Brightness.light),
            darkTheme: ILinkTheme.of(Brightness.dark),
            localizationsDelegates: const [ILinkUiLocalizations.delegate],
            builder: (context, child) {
              final size = MediaQuery.sizeOf(context);
              return p.ViewScope(size: size, isMobile: true, child: child!);
            },
            home: Builder(
              builder: (context) => p.FilledButton(
                onPressed: () => openSettings(context),
                child: const Text('打开设置'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开设置'));
      await tester.pumpAndSettle();
      expect(find.byType(ILinkSettingsPage), findsOneWidget);

      await tester.tap(find.text('修改连接设置'));
      await tester.pumpAndSettle();
      expect(find.byType(ILinkSettingsPage), findsNothing);
      expect(controller.editing, isTrue);
    });

    testWidgets(
      'FilesPage renders disk-detach banner when storage is unmounted',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final controller = ILinkController()
          ..profile = const ILinkProfile(
            remoteUrl: 'https://home.ddnsto.com',
            token: _token,
          )
          ..data = ILinkData(
            status: const {},
            clients: const [],
            interfaces: const [],
            transport: 'DDNSTO',
            fetchedAt: DateTime.fromMillisecondsSinceEpoch(0),
          );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [iLinkProvider.overrideWith((ref) => controller)],
            child: p.PrismApp(
              theme: ILinkTheme.of(Brightness.light),
              darkTheme: ILinkTheme.of(Brightness.dark),
              localizationsDelegates: const [ILinkUiLocalizations.delegate],
              builder: (context, child) {
                final size = MediaQuery.sizeOf(context);
                return p.ViewScope(size: size, isMobile: true, child: child!);
              },
              home: FilesPage(
                service: _FakeStorageFileService(
                  const StorageState(mounted: false, root: '/mnt/data_sdb1'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('存储设备未挂载'), findsOneWidget);
        expect(find.text('重新检测'), findsOneWidget);
      },
    );

    testWidgets(
      'ILinkGlassSurface renders cleanly in both glass and solid modes',
      (tester) async {
        for (final glass in [p.LiquidGlassQuality.ultra, null]) {
          await tester.pumpWidget(
            p.PrismApp(
              theme: ILinkTheme.of(Brightness.dark),
              darkTheme: ILinkTheme.of(Brightness.dark),
              themeMode: p.ThemeMode.dark,
              liquidGlass: glass,
              localizationsDelegates: const [ILinkUiLocalizations.delegate],
              builder: (context, child) {
                final size = MediaQuery.sizeOf(context);
                return p.ViewScope(size: size, isMobile: true, child: child!);
              },
              home: const p.Surface(
                child: Center(
                  child: ILinkGlassSurface(
                    padding: EdgeInsets.all(16),
                    child: Text('Glass Card'),
                  ),
                ),
              ),
            ),
          );
          await tester.pump();
          expect(find.text('Glass Card'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );

    test('orderedProxyGroups places 最终出口 strictly first', () {
      final ordered = orderedProxyGroups([
        const ProxyGroup(
          name: 'GLOBAL',
          type: 'Selector',
          now: 'DIRECT',
          nodes: [],
        ),
        const ProxyGroup(name: '节点选择', type: 'Selector', now: 'A', nodes: []),
        const ProxyGroup(name: '自动选择', type: 'URLTest', now: 'B', nodes: []),
        const ProxyGroup(
          name: '🎯 最终出口',
          type: 'Selector',
          now: 'C',
          nodes: [],
        ),
        const ProxyGroup(
          name: '🐟 漏网之鱼',
          type: 'Selector',
          now: '🎯 最终出口',
          nodes: [],
        ),
      ]);
      expect(ordered.map((g) => g.name).toList(), [
        '🎯 最终出口',
        '节点选择',
        '自动选择',
        '🐟 漏网之鱼',
        'GLOBAL',
      ]);
    });

    testWidgets('ILinkRefreshButton renders and invokes callback', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        p.PrismApp(
          theme: ILinkTheme.of(Brightness.dark),
          darkTheme: ILinkTheme.of(Brightness.dark),
          themeMode: p.ThemeMode.dark,
          localizationsDelegates: const [ILinkUiLocalizations.delegate],
          builder: (context, child) {
            final size = MediaQuery.sizeOf(context);
            return p.ViewScope(size: size, isMobile: true, child: child!);
          },
          home: p.Surface(
            child: Center(child: ILinkRefreshButton(onPressed: () => taps++)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ILinkRefreshButton));
      await tester.pump();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    });
  });
}
