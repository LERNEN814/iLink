import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_ip_quality.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_traffic.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';
import 'package:prism_ui/prism_ui.dart' as p;

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardState();
}

class _DashboardState extends ConsumerState<DashboardPage> {
  late final OpenClashService _openClashService;
  late final SystemInfoService _systemService;
  bool _servicesOpen = false;
  bool _servicesLoading = false;
  String? _servicesError;
  List<ServiceState> _services = const [];
  bool _devicesOpen = false;
  bool _interfacesOpen = false;

  @override
  void initState() {
    super.initState();
    final controller = ref.read(iLinkProvider);
    _openClashService = OpenClashService(controller.client);
    _systemService = SystemInfoService(controller.client);
    final initial = controller.data?.services ?? const [];
    if (initial.isNotEmpty) {
      _services = initial.map(ServiceState.fromJson).toList();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _loadServices());
    }
  }

  Future<void> _loadServices() async {
    if (_servicesLoading) return;
    setState(() {
      _servicesLoading = true;
      _servicesError = null;
    });
    try {
      final services = await _systemService.services();
      if (!mounted) return;
      setState(() {
        _services = services;
        _servicesError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _servicesError = error.toString());
    } finally {
      if (mounted) setState(() => _servicesLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final slice = ref.watch(
      iLinkProvider.select(
        (s) => (data: s.data, error: s.error, refreshing: s.refreshing),
      ),
    );
    final data = slice.data!;
    final controller = ref.read(iLinkProvider);
    final services = _services.isNotEmpty
        ? _services
        : data.services.map(ServiceState.fromJson).toList();
    final memory = data.memory;
    final used =
        ((memory['total'] as num? ?? 0) - (memory['available'] as num? ?? 0));
    final scheme = p.Theme.of(context).colorScheme;
    final hasError = slice.error != null;

    return ILinkPage(
      title: 'iLink',
      refreshing: slice.refreshing,
      onRefresh: () {
        _loadServices();
        controller.refresh(resetTransport: true);
      },
      children: [
        if (hasError) ILinkMessage(slice.error!),
        ILinkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      data.hostname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: p.AppTextStyle.title2.of(
                        context,
                        emphasized: true,
                      ),
                    ),
                  ),
                  ILinkStatusPill(
                    data.transport == 'LAN' ? 'LAN 直连' : 'DDNSTO',
                    online: !hasError,
                    accent: hasError
                        ? scheme.error
                        : (data.transport == 'LAN'
                              ? scheme.success
                              : scheme.primary),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                hasError ? '连接异常，显示缓存数据' : '路由器运行正常',
                style: p.AppTextStyle.title3
                    .of(context, emphasized: true)
                    .copyWith(color: hasError ? scheme.error : null),
              ),
              const SizedBox(height: 4),
              Text(
                '${data.model} · 已运行 ${formatUptime(data.uptime)}',
                style: p.AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ILinkMetric(
                label: '内存使用',
                value: '${(data.memoryUsage * 100).round()}%',
                detail: '${formatBytes(used)} 已使用',
                progress: data.memoryUsage,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ILinkMetric(
                label: '系统负载',
                value: data.load.isEmpty
                    ? '—'
                    : data.load.first.toStringAsFixed(2),
                detail: data.load.length >= 3
                    ? '5m ${data.load[1].toStringAsFixed(2)} · 15m ${data.load[2].toStringAsFixed(2)}'
                    : '1 分钟平均负载',
              ),
            ),
          ],
        ),
        ILinkIpQualityCard(service: _openClashService),
        ILinkTrafficCard(
          service: _systemService,
          activeTab: controller.activeTab,
        ),
        ILinkExpandableCard(
          title: '服务',
          summary: _servicesError != null
              ? '服务状态读取失败，点击重试'
              : services.isEmpty
              ? (_servicesLoading ? '正在读取服务状态' : '暂无服务数据')
              : '${services.where((s) => s.running).length}/${services.length} 运行中',
          expanded: _servicesOpen,
          onToggle: () {
            final opening = !_servicesOpen;
            setState(() => _servicesOpen = opening);
            if (opening) _loadServices();
          },
          child: Column(
            children: [
              if (_servicesError != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _servicesError!,
                          style: p.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: scheme.error),
                        ),
                      ),
                      p.TextButton(
                        onPressed: _servicesLoading ? null : _loadServices,
                        child: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              for (final service in services)
                ILinkInsetRow(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          service.label,
                          style: p.AppTextStyle.subheadline.of(context),
                        ),
                      ),
                      ILinkStatusPill(
                        service.running ? '运行中' : '已停止',
                        online: service.running,
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        ILinkExpandableCard(
          title: '设备',
          summary: data.clients.isEmpty
              ? '暂无在线设备'
              : '${data.clients.length} 台设备在线',
          expanded: _devicesOpen,
          onToggle: () => setState(() => _devicesOpen = !_devicesOpen),
          child: _ClientsList(clients: data.clients),
        ),
        ILinkExpandableCard(
          title: '网络接口',
          summary: '${data.onlineInterfaces} / ${data.interfaces.length} 个已连接',
          expanded: _interfacesOpen,
          onToggle: () => setState(() => _interfacesOpen = !_interfacesOpen),
          child: _InterfacesList(interfaces: data.interfaces),
        ),
        const ILinkSectionTitle('系统'),
        ILinkCard(
          child: Column(
            children: [
              ILinkKeyValue('系统版本', data.release, copyable: true),
              ILinkKeyValue('内核', data.kernel, copyable: true),
              ILinkKeyValue(
                '最近更新',
                '${data.fetchedAt.hour.toString().padLeft(2, '0')}:${data.fetchedAt.minute.toString().padLeft(2, '0')}:${data.fetchedAt.second.toString().padLeft(2, '0')}',
                tabular: true,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ClientsList extends StatelessWidget {
  const _ClientsList({required this.clients});

  final List<Client> clients;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    if (clients.isEmpty) {
      return const ILinkEmpty('暂未发现客户端', glyph: ILinkGlyphs.clients);
    }
    return Column(
      children: [
        for (final client in clients)
          ILinkInsetRow(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        client.hostname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: p.AppTextStyle.headline.of(context),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ILinkStatusPill(
                      client.connectionLabel,
                      online: client.isOnline != false,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  client.ipAddress,
                  style: p.AppTextStyle.subheadline
                      .of(context)
                      .copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    client.macAddress,
                    if (client.vendor?.isNotEmpty == true) client.vendor!,
                  ].join(' · '),
                  style: p.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _InterfacesList extends StatelessWidget {
  const _InterfacesList({required this.interfaces});

  final List<NetworkInterface> interfaces;

  @override
  Widget build(BuildContext context) {
    if (interfaces.isEmpty) {
      return const ILinkEmpty('未获取到网络接口', glyph: ILinkGlyphs.proxy);
    }
    return Column(
      children: [
        for (final iface in interfaces)
          ILinkInsetRow(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        iface.name,
                        style: p.AppTextStyle.headline.of(context),
                      ),
                    ),
                    ILinkStatusPill(
                      iface.isUp ? '已连接' : '未连接',
                      online: iface.isUp,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ILinkKeyValue(
                  'IPv4',
                  iface.ipAddress ?? '—',
                  copyable: iface.ipAddress != null,
                  tabular: true,
                ),
                ILinkKeyValue('协议', iface.protocol),
                ILinkKeyValue('设备', iface.device),
                ILinkKeyValue(
                  '网关',
                  iface.gateway ?? '—',
                  copyable: iface.gateway != null,
                  tabular: true,
                ),
              ],
            ),
          ),
      ],
    );
  }
}
