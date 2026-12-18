import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_ip_quality.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';
import 'package:luci_mobile/ilink/ilink_ops.dart';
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
  Map<String, ClientPolicy> _policiesByIp = const {};
  bool _serviceBusy = false;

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

  Future<void> _loadPolicies() async {
    try {
      final list = await _systemService.clientPolicies();
      if (!mounted) return;
      setState(() {
        _policiesByIp = {for (final p in list) p.ip: p};
      });
    } catch (_) {
      // Older gateways or test controllers without client-policies stay quiet.
    }
  }

  String get _proxyServiceLabel {
    for (final item in _services) {
      if (item.id == 'openclash' && item.label.isNotEmpty) {
        return item.label;
      }
    }
    return ref.read(iLinkProvider).openClash?.backendLabel ?? '代理';
  }

  Future<void> _openServiceControl(ServiceState service) async {
    await p.showFloatingDialog<void>(
      context: context,
      child: p.AlertDialog(
        title: '${service.label} 服务控制',
        actions: [
          p.TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(
                Navigator.of(context).push(
                  p.CardPageRoute<void>(
                    builder: (_) => ILinkLogViewerPage(
                      service: _systemService,
                      initialFilter:
                          service.id == 'openclash' &&
                              service.label.toLowerCase() == 'retuor'
                          ? 'retuor'
                          : service.id,
                    ),
                  ),
                ),
              );
            },
            child: const Text('查看日志'),
          ),
          p.TextButton(
            onPressed: _serviceBusy
                ? null
                : () {
                    Navigator.of(context).pop();
                    unawaited(
                      _runServiceOp(
                        service,
                        service.running ? 'restart' : 'start',
                      ),
                    );
                  },
            child: Text(service.running ? '重启' : '启动'),
          ),
          if (service.running)
            p.TextButton(
              onPressed: _serviceBusy
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      unawaited(_runServiceOp(service, 'stop'));
                    },
              child: const Text('停止'),
            ),
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
        child: Text(
          '当前状态：${service.running ? '运行中' : '已停止'}。\n'
          '${service.id == 'openclash' || service.id == 'ddnsto' ? '重启或停止该服务会导致短暂断流，请确认后操作。' : '支持查看运行日志或立即启停服务。'}',
        ),
      ),
    );
  }

  Future<void> _runServiceOp(ServiceState service, String op) async {
    final opLabel = switch (op) {
      'start' => '启动',
      'stop' => '停止',
      _ => '重启',
    };
    if (op == 'stop' || service.id == 'openclash' || service.id == 'ddnsto') {
      final confirmed = await p.showFloatingDialog<bool>(
        context: context,
        child: p.AlertDialog(
          title: '$opLabel ${service.label}？',
          destructive: op == 'stop',
          actions: [
            p.TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            p.TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text('确认$opLabel'),
            ),
          ],
          child: Text('将对 ${service.label} 执行$opLabel操作。'),
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() => _serviceBusy = true);
    try {
      await _systemService.serviceControl(service.id, op);
      await _loadServices();
      if (mounted) {
        showILinkToast(
          context,
          '已执行 ${service.label} $opLabel',
          isSuccess: true,
        );
      }
    } catch (error) {
      if (mounted) showILinkToast(context, error.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _openClientControl(Client client) async {
    if (client.ipAddress.isEmpty) {
      showILinkToast(context, '该设备暂无分配 IP，无法设置分流策略');
      return;
    }
    final existing = _policiesByIp[client.ipAddress];
    var policy = existing?.policy ?? 'default';
    var limitMbps = existing?.limitMbps ?? 0;
    var saving = false;
    final hasMac = RegExp(
      r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$',
    ).hasMatch(client.macAddress);

    await p.showFloatingDialog<void>(
      context: context,
      child: StatefulBuilder(
        builder: (dialogContext, setDialogState) => p.AlertDialog(
          title: client.hostname,
          actions: [
            if (hasMac)
              p.TextButton(
                onPressed: saving
                    ? null
                    : () async {
                        try {
                          final res = await _systemService.wol(
                            client.macAddress,
                          );
                          if (!dialogContext.mounted) return;
                          Navigator.of(dialogContext).pop();
                          if (mounted) {
                            showILinkToast(
                              context,
                              res.sent ? '已发送 WoL 唤醒包' : '唤醒失败',
                              isSuccess: res.sent,
                              isError: !res.sent,
                            );
                          }
                        } catch (error) {
                          if (mounted) {
                            showILinkToast(
                              context,
                              error.toString(),
                              isError: true,
                            );
                          }
                        }
                      },
                child: const Text('WoL 唤醒'),
              ),
            p.TextButton(
              onPressed: saving
                  ? null
                  : () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            p.TextButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        final res = await _systemService.setClientPolicy(
                          ip: client.ipAddress,
                          mac: client.macAddress,
                          policy: policy,
                          limitMbps: policy == 'block' ? 0 : limitMbps,
                        );
                        if (!mounted) return;
                        setState(() {
                          _policiesByIp = {
                            for (final item in res.policies) item.ip: item,
                          };
                        });
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                        showILinkToast(
                          context,
                          res.reloadRecommended
                              ? '策略已应用（分流规则需重启 $_proxyServiceLabel 生效）'
                              : '设备策略已应用',
                          isSuccess: true,
                        );
                      } catch (error) {
                        setDialogState(() => saving = false);
                        if (mounted) {
                          showILinkToast(
                            context,
                            error.toString(),
                            isError: true,
                          );
                        }
                      }
                    },
              child: Text(saving ? '应用中…' : '应用策略'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${client.ipAddress} · ${client.macAddress}',
                style: p.AppTextStyle.caption1.of(dialogContext),
              ),
              const SizedBox(height: 12),
              Text(
                '网络分流策略',
                style: p.AppTextStyle.subheadline.of(dialogContext),
              ),
              const SizedBox(height: 8),
              p.SegmentedControl<String>(
                segments: const [
                  ('default', '默认'),
                  ('direct', '直连'),
                  ('proxy', '代理'),
                  ('block', '断网'),
                ],
                value: policy,
                onChanged: (v) => setDialogState(() => policy = v),
              ),
              const SizedBox(height: 12),
              Text('带宽上限', style: p.AppTextStyle.subheadline.of(dialogContext)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final spd in const [0, 10, 50, 100])
                    p.Chip(
                      label: spd == 0 ? '不限' : '${spd}M',
                      selected: limitMbps == spd,
                      onPressed: policy == 'block'
                          ? null
                          : () => setDialogState(() => limitMbps = spd),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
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
        if (_devicesOpen) _loadPolicies();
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
                ILinkSpringPress(
                  onTap: () => _openServiceControl(service),
                  child: ILinkInsetRow(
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
          onToggle: () {
            final opening = !_devicesOpen;
            setState(() => _devicesOpen = opening);
            if (opening) _loadPolicies();
          },
          child: _ClientsList(
            clients: data.clients,
            policiesByIp: _policiesByIp,
            onTapClient: _openClientControl,
          ),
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
  const _ClientsList({
    required this.clients,
    this.policiesByIp = const {},
    this.onTapClient,
  });

  final List<Client> clients;
  final Map<String, ClientPolicy> policiesByIp;
  final ValueChanged<Client>? onTapClient;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    if (clients.isEmpty) {
      return const ILinkEmpty('暂未发现客户端', glyph: ILinkGlyphs.clients);
    }
    return Column(
      children: [
        for (final client in clients)
          ILinkSpringPress(
            onTap: onTapClient == null ? null : () => onTapClient!(client),
            child: ILinkInsetRow(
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
                      if (policiesByIp[client.ipAddress]
                              ?.badgeText
                              .isNotEmpty ==
                          true) ...[
                        const SizedBox(width: 6),
                        ILinkStatusPill(
                          policiesByIp[client.ipAddress]!.badgeText,
                          online:
                              policiesByIp[client.ipAddress]!.policy != 'block',
                          accent:
                              policiesByIp[client.ipAddress]!.policy == 'block'
                              ? scheme.error
                              : scheme.primary,
                        ),
                      ],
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
