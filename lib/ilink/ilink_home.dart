import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luci_mobile/ilink/dashboard_page.dart';
import 'package:luci_mobile/ilink/files_page.dart';
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';
import 'package:luci_mobile/ilink/proxy_page.dart';
import 'package:luci_mobile/ilink/tools_page.dart';
import 'package:prism_ui/prism_ui.dart' as p;

class ILinkHome extends ConsumerStatefulWidget {
  const ILinkHome({super.key});

  @override
  ConsumerState<ILinkHome> createState() => _ILinkHomeState();
}

class _ILinkHomeState extends ConsumerState<ILinkHome>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _index = 0;
  double _slideFrom = 1;
  Timer? _timer;
  late final AnimationController _tabMotion;

  static const _pages = <Widget>[
    DashboardPage(),
    ProxyPage(),
    FilesPage(),
    ToolsPage(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabMotion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 1,
    );
    _startPolling();
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      ref.read(iLinkProvider).refresh(silent: true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      ref.read(iLinkProvider).refresh(silent: true, resetTransport: true);
    } else {
      _timer?.cancel();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tabMotion.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _selectTab(int index) {
    if (index == _index) return;
    setState(() {
      _slideFrom = index > _index ? 1 : -1;
      _index = index;
    });
    ref.read(iLinkProvider).activeTab.value = index;
    if (!MediaQuery.disableAnimationsOf(context)) {
      _tabMotion.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final slice = ref.watch(
      iLinkProvider.select(
        (s) => (hasData: s.data != null, loading: s.loading, error: s.error),
      ),
    );
    if (!slice.hasData) {
      if (slice.loading) return const ILinkLoading();
      final controller = ref.read(iLinkProvider);
      return ILinkPage(
        title: 'iLink',
        children: [
          const SizedBox(height: 56),
          ILinkMessage(slice.error ?? '暂时无法获取路由器状态'),
          p.FilledButton(
            onPressed: slice.loading
                ? null
                : () => controller.refresh(resetTransport: true),
            child: const Text('重新连接'),
          ),
          const SizedBox(height: 8),
          p.TextButton(
            onPressed: controller.startEditing,
            child: const Text('检查连接设置'),
          ),
        ],
      );
    }

    const destinations = [
      p.NavigationDockDestination(glyph: ILinkGlyphs.dashboard, label: '概览'),
      p.NavigationDockDestination(glyph: ILinkGlyphs.proxy, label: '代理'),
      p.NavigationDockDestination(glyph: ILinkGlyphs.files, label: '文件'),
      p.NavigationDockDestination(glyph: ILinkGlyphs.tools, label: '工具'),
    ];
    return p.Surface(
      color: p.SurfaceLevel.page.colorOf(p.Theme.of(context).colorScheme),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // IndexedStack has a stable identity across tab switches so page
          // controllers, directory paths, and upgrade polling stay alive.
          p.BottomInsetScope(
            inset: p.NavigationDock.insetOf(context),
            child: AnimatedBuilder(
              animation: _tabMotion,
              builder: (context, child) {
                final t = Curves.easeOutCubic.transform(_tabMotion.value);
                return Opacity(
                  opacity: (0.4 + 0.6 * t).clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: Offset(_slideFrom * 18 * (1 - t), 0),
                    child: child,
                  ),
                );
              },
              child: IndexedStack(index: _index, children: _pages),
            ),
          ),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                child: p.NavigationDock(
                  destinations: destinations,
                  selectedIndex: _index,
                  onSelected: _selectTab,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
