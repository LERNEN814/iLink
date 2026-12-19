import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' as icons;
import 'package:prism_ui/prism_ui.dart' as p;
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';

class ProxyPage extends ConsumerStatefulWidget {
  const ProxyPage({super.key, this.service});

  /// Injected in tests; production builds use the gateway client.
  final OpenClashService? service;

  @override
  ConsumerState<ProxyPage> createState() => _ProxyPageState();
}

class _ProxyPageState extends ConsumerState<ProxyPage> {
  late final OpenClashService _service;
  OpenClashData? _data;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  int _tab = 0;
  int _groupIndex = 0;
  final Map<String, int> _delays = {};
  final Set<String> _testing = {};
  List<ConfigEntry> _configEntries = const [];
  Map<String, SubscriptionUsage> get _usage => ref.read(iLinkProvider).quota;
  final Set<String> _usageLoading = {};
  List<ProxyConnection> _connections = const [];
  bool _connectionsLoading = false;
  String _currentConfig = '';
  bool _serviceBusy = false;
  bool _testingAll = false;
  bool _failoverBusy = false;
  WatchdogStatus? _watchdog;
  List<OpenClashRule> _rules = const [];
  List<String> _ocLogs = const [];
  bool _logsExpanded = false;
  bool _logsLoading = false;

  String get _backendLabel => _data?.backendLabel ?? '代理';

  @override
  void initState() {
    super.initState();
    final controller = ref.read(iLinkProvider);
    _service = widget.service ?? OpenClashService(controller.client);
    final cached = controller.openClash;
    if (cached != null &&
        controller.isFresh(
          controller.openClashAt,
          const Duration(seconds: 15),
        )) {
      _data = cached;
      _currentConfig = cached.configName;
      _loading = false;
      unawaited(_loadConfigs());
      if (_tab == 1) unawaited(_loadConnectionsIfNeeded());
      unawaited(_loadControlExtras());
      return;
    }
    unawaited(_refresh());
  }

  Future<void> _loadControlExtras() async {
    try {
      final results = await Future.wait([
        _service.rules(),
        _service.watchdogStatus(),
      ]);
      if (!mounted) return;
      setState(() {
        _rules = results[0] as List<OpenClashRule>;
        _watchdog = results[1] as WatchdogStatus;
      });
    } catch (_) {
      // Optional v1.2 endpoints stay silent when running against older gateways.
    }
  }

  Future<void> _loadConfigs() async {
    try {
      final loaded = await _service.loadConfigs();
      if (!mounted) return;
      setState(() {
        _configEntries = loaded.entries;
        if (loaded.current.isNotEmpty) _currentConfig = loaded.current;
      });
    } catch (_) {
      // Config list failure stays non-blocking on initial cache render.
    }
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        _service.load(),
        _service.loadConfigs(),
      ]);
      final data = results[0] as OpenClashData;
      final configs =
          results[1]
              as ({
                List<String> configs,
                String current,
                List<ConfigEntry> entries,
              });
      ref.read(iLinkProvider).cacheOpenClash(data);
      if (!mounted) return;
      setState(() {
        _data = data;
        _configEntries = configs.entries;
        _currentConfig = configs.current.isNotEmpty
            ? configs.current
            : data.configName;
        _error = null;
      });
      if (_tab == 1) await _loadConnectionsIfNeeded(force: true);
      unawaited(_loadControlExtras());
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Connections are the heaviest payload, so they load only when shown.
  Future<void> _loadConnectionsIfNeeded({bool force = false}) async {
    final controller = ref.read(iLinkProvider);
    if (!force &&
        controller.connections != null &&
        controller.isFresh(
          controller.connectionsAt,
          const Duration(seconds: 10),
        )) {
      final cachedConnections = controller.connections;
      if (mounted && cachedConnections != null) {
        setState(() => _connections = cachedConnections);
      }
      return;
    }
    if (_connectionsLoading) return;
    setState(() => _connectionsLoading = true);
    try {
      final value = await _service.connectionList();
      controller.cacheConnections(value);
      if (mounted) setState(() => _connections = value);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _connectionsLoading = false);
    }
  }

  Future<void> _run(
    Future<void> Function() action, {
    String? toastMessage,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _refresh();
      if (mounted && toastMessage != null) {
        showILinkToast(context, toastMessage, isSuccess: true);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test(ProxyNode node) async {
    if (_testing.contains(node.name)) return;
    setState(() => _testing.add(node.name));
    try {
      final delay = await _service.testDelay(node.name);
      if (mounted) setState(() => _delays[node.name] = delay == 0 ? -1 : delay);
    } catch (_) {
      if (mounted) setState(() => _delays[node.name] = -1);
    } finally {
      if (mounted) setState(() => _testing.remove(node.name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final scheme = p.Theme.of(context).colorScheme;
    return ILinkPage(
      title: '代理',
      refreshing: _loading,
      onRefresh: _busy ? null : _refresh,
      children: [
        if (_error != null) ILinkMessage(_error!),
        if (data == null)
          _loading
              ? const ILinkCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ILinkShimmer(width: 140, height: 22),
                      SizedBox(height: 12),
                      ILinkShimmer(width: double.infinity, height: 14),
                      SizedBox(height: 8),
                      ILinkShimmer(width: 220, height: 14),
                    ],
                  ),
                )
              : ILinkCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '$_backendLabel 未运行或无响应',
                        style: p.AppTextStyle.title3.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _error ?? '启动后即可查看代理信息。',
                        style: p.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: p.FilledButton(
                              onPressed: _serviceBusy ? null : _startService,
                              child: Text(_serviceBusy ? '启动中…' : '启动服务'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: p.OutlinedButton(
                              onPressed: _loading ? null : _refresh,
                              child: const Text('重新加载'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
        else ...[
          ILinkCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        data.backendLabel,
                        style: p.AppTextStyle.title3.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ),
                    ILinkStatusPill(
                      data.running ? '运行中' : '已停止',
                      online: data.running,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ILinkKeyValue('配置文件', data.configName, copyable: true),
                ILinkKeyValue('核心', data.coreVersionLabel),
                ILinkKeyValue('模式', data.mode.toUpperCase()),
                const SizedBox(height: 12),
                ILinkInsetRow(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _InlineStat(
                          label: '活跃连接',
                          value: '${data.connectionTotal}',
                        ),
                      ),
                      Expanded(
                        child: _InlineStat(
                          label: '下载',
                          value: formatBytes(data.download),
                        ),
                      ),
                      Expanded(
                        child: _InlineStat(
                          label: '上传',
                          value: formatBytes(data.upload),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          p.SegmentedControl<int>(
            segments: const [(0, '代理'), (1, '连接'), (2, '配置')],
            value: _tab,
            onChanged: (value) {
              setState(() => _tab = value);
              if (value == 1) unawaited(_loadConnectionsIfNeeded());
            },
          ),
          const SizedBox(height: 14),
          if (_tab == 0) _buildGroups(data),
          if (_tab == 1) _buildConnections(),
          if (_tab == 2) _buildConfig(data),
        ],
      ],
    );
  }

  Widget _buildGroups(OpenClashData data) {
    if (data.groups.isEmpty) {
      return const ILinkEmpty('暂无代理组', glyph: ILinkGlyphs.proxy);
    }
    final groups = orderedProxyGroups(data.groups);
    _groupIndex = _groupIndex.clamp(0, groups.length - 1);
    final group = groups[_groupIndex];
    final scheme = p.Theme.of(context).colorScheme;
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '按组并发测速 · 点击节点切换',
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
            p.OutlinedButton(
              onPressed: _testingAll ? null : _testAll,
              child: Text(_testingAll ? '测速中…' : '一键测速'),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: groups.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) => p.Chip(
              label: groups[index].name,
              selected: _groupIndex == index,
              onPressed: () => setState(() => _groupIndex = index),
            ),
          ),
        ),
        const SizedBox(height: 12),
        ILinkInsetRow(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: p.OutlinedButton(
                      onPressed: _failoverBusy
                          ? null
                          : () => _runFailover(group.name),
                      child: Text(_failoverBusy ? '巡检中…' : '立即巡检降级'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: p.OutlinedButton(
                      onPressed: () => _toggleWatchdog(group.name),
                      child: Text(
                        _watchdog?.enabled == true ? '自动巡检：已开' : '自动巡检：关闭',
                      ),
                    ),
                  ),
                ],
              ),
              if (_watchdog != null && _watchdog!.history.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final line in _watchdog!.history.reversed.take(3))
                  Text(
                    line,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: p.AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        ILinkCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      group.name,
                      style: p.AppTextStyle.headline.of(context),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${group.type} · 当前 ${group.now}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: p.AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Text(
                '${group.nodes.length} 节点',
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.52,
          ),
          itemCount: group.nodes.length,
          itemBuilder: (context, index) {
            final node = group.nodes[index];
            final selected = group.now == node.name;
            final delay =
                _delays[node.name] ?? (node.delay > 0 ? node.delay : null);
            final delayColor = delay == null || delay == 0
                ? scheme.onSurfaceVariant
                : delay < 0 || delay > 800
                ? scheme.error
                : delay < 350
                ? scheme.success
                : scheme.warning;
            final cardShape = p.AppShape.all(20).copyWith(
              side: BorderSide(
                color: selected
                    ? scheme.primary.withValues(alpha: 0.65)
                    : scheme.outlineVariant.withValues(alpha: 0.25),
                width: selected ? 1.2 : 0.7,
              ),
            );
            return ILinkSpringPress(
              onTap: _busy || group.type != 'Selector'
                  ? null
                  : () => _run(
                      () => _service.select(group.name, node.name),
                      toastMessage: '已切换到 ${node.name}',
                    ),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: selected
                      ? scheme.primary.withValues(alpha: 0.14)
                      : p.SurfaceLevel.card.colorOf(scheme),
                  shape: cardShape,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(13, 11, 10, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              node.type,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: p.AppTextStyle.caption2
                                  .of(context)
                                  .copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                          if (selected)
                            icons.GlyphIcon(
                              ILinkGlyphs.check,
                              size: 14,
                              color: scheme.primary,
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Expanded(
                        child: Text(
                          node.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: p.AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          const Spacer(),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _test(node),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: ShapeDecoration(
                                color: delayColor.withValues(alpha: 0.12),
                                shape: p.AppShape.full,
                              ),
                              child: Text(
                                _testing.contains(node.name)
                                    ? '测速中…'
                                    : delay == null || delay == 0
                                    ? '测速'
                                    : delay < 0
                                    ? '超时'
                                    : '$delay ms',
                                style: p.AppTextStyle.caption2
                                    .of(context, emphasized: true)
                                    .copyWith(
                                      color: delayColor,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildConnections() {
    if (_connectionsLoading && _connections.isEmpty) {
      return const ILinkCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ILinkShimmer(width: 200, height: 16),
            SizedBox(height: 10),
            ILinkShimmer(width: 140, height: 12),
          ],
        ),
      );
    }
    if (_connections.isEmpty) {
      return const ILinkEmpty('暂无活跃连接', glyph: ILinkGlyphs.proxy);
    }
    final scheme = p.Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final connection in _connections)
          ILinkCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  connection.host.isEmpty ? '未知目标' : connection.host,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: p.AppTextStyle.subheadline.of(
                    context,
                    emphasized: true,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${connection.rule} · ${connection.chain.join(' → ')}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: p.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '↑ ${formatBytes(connection.upload)}  ↓ ${formatBytes(connection.download)}',
                        style: p.AppTextStyle.caption1
                            .of(context)
                            .copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                      ),
                    ),
                    p.TextButton(
                      onPressed: _busy || connection.host.isEmpty
                          ? null
                          : () => _showRuleDialog(connection.host),
                      child: const Text('规则'),
                    ),
                    p.TextButton(
                      onPressed: _busy
                          ? null
                          : () => _run(
                              () => _service.close(connection.id),
                              toastMessage: '已断开连接',
                            ),
                      child: const Text('断开'),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<bool> _confirm(
    String title,
    String detail, {
    bool destructive = false,
  }) async {
    final result = await p.showFloatingDialog<bool>(
      context: context,
      child: p.AlertDialog(
        title: title,
        destructive: destructive,
        actions: [
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确认'),
          ),
        ],
        child: Text(detail),
      ),
    );
    return result == true;
  }

  Future<void> _switchCore(String core) async {
    final data = _data;
    if (data == null || data.activeCore == core) return;
    final label = core == 'concord' ? 'Concord (Rust)' : 'Mihomo (Go)';
    final caveat = core == 'concord'
        ? '\n\n注意：Concord v0.1.0+3 已知在 jp_home OpenVPN file provider 上返回 0 节点，如需 OpenVPN 请保留 Mihomo。'
        : '';
    final ok = await _confirm(
      '切换代理内核',
      '将 Retuor 切换为 $label 并重启服务（短暂断流约 3–8 秒）。如新内核启动失败，网关会自动回滚。$caveat',
    );
    if (!ok || !mounted) return;
    setState(() => _serviceBusy = true);
    try {
      await _service.switchCore(core);
      if (!mounted) return;
      showILinkToast(context, '正在切换到 $label…');
      await Future<void>.delayed(
        Duration(seconds: core == 'concord' ? 4 : 6),
      );
      if (!mounted) return;
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _switchMode(String mode) async {
    if (_data?.mode.toLowerCase() == mode) return;
    final ok = await _confirm(
      '切换模式',
      '将 $_backendLabel 切换为 ${_modeLabel(mode)}，现有连接会按新规则重新匹配。',
    );
    if (!ok || !mounted) return;
    await _run(
      () => _service.setMode(mode),
      toastMessage: '已切换为${_modeLabel(mode)}模式',
    );
  }

  Future<void> _switchConfig(String name) async {
    if (name == _currentConfig) return;
    final ok = await _confirm(
      '切换配置',
      '将加载 $name 并重启 $_backendLabel。重启期间网络会短暂中断，外网访问也会断开数秒。',
    );
    if (!ok || !mounted) return;
    setState(() => _serviceBusy = true);
    try {
      await _service.switchConfig(name);
      if (!mounted) return;
      setState(() => _currentConfig = name);
      showILinkToast(context, '正在切换到 $name…');
      await Future<void>.delayed(const Duration(seconds: 5));
      if (!mounted) return;
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Widget _configRow(ConfigEntry entry) {
    final usage = _usage[entry.name];
    final loading = _usageLoading.contains(entry.name);
    final scheme = p.Theme.of(context).colorScheme;
    final percent = usage?.percent;
    final meta = <String>[
      if (entry.remaining != null) '剩余 ${entry.remaining}',
      if (entry.expire != null) '到期 ${entry.expire}',
      if (usage != null && usage.total > 0)
        '已用 ${formatBytes(usage.used)} / ${formatBytes(usage.total)}',
      if (usage != null && usage.total == 0) '订阅未提供流量信息',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.name,
                  style: p.AppTextStyle.subheadline.of(
                    context,
                    emphasized: entry.active,
                  ),
                ),
              ),
              if (entry.active)
                const ILinkStatusPill('使用中')
              else
                p.TextButton(
                  onPressed: _serviceBusy
                      ? null
                      : () => _switchConfig(entry.name),
                  child: const Text('切换'),
                ),
              if (!entry.active)
                p.TextButton(
                  onPressed: _serviceBusy
                      ? null
                      : () => _deleteConfig(entry.name),
                  child: Text('删除', style: TextStyle(color: scheme.error)),
                ),
              p.IconButton(
                tooltip: '刷新流量',
                onPressed: loading ? null : () => _refreshUsage(entry),
                icon: loading
                    ? const p.ActivityIndicator(size: 16)
                    : icons.GlyphIcon(
                        ILinkGlyphs.refresh,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
              ),
            ],
          ),
          if (percent != null) ...[
            const SizedBox(height: 4),
            p.LinearProgressIndicator(
              value: percent,
              minHeight: 6,
              backgroundColor: scheme.surfaceContainerHighest,
            ),
          ],
          if (meta.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                meta,
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _refreshUsage(ConfigEntry entry) async {
    if (_usageLoading.contains(entry.name)) return;
    setState(() => _usageLoading.add(entry.name));
    try {
      final usage = await _service.subscription(entry.name);
      ref.read(iLinkProvider).cacheQuota(entry.name, usage);
      if (mounted) {
        setState(() {});
        showILinkToast(context, '已刷新 ${entry.name} 流量', isSuccess: true);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _usageLoading.remove(entry.name));
    }
  }

  /// Uses the core's batch `/group/{name}/delay` endpoint per group instead of
  /// firing 100+ individual node HTTP probes.
  Future<void> _testAll() async {
    final groups = _data?.groups ?? const [];
    if (groups.isEmpty || _testingAll) return;
    setState(() => _testingAll = true);
    try {
      final ordered = orderedProxyGroups(groups);
      for (final group in ordered) {
        if (!mounted) return;
        try {
          final delays = await _service.testGroupDelay(group.name);
          if (!mounted) return;
          setState(() {
            for (final entry in delays.entries) {
              _delays[entry.key] = entry.value <= 0 ? -1 : entry.value;
            }
          });
        } catch (_) {
          // Keep going for remaining groups.
        }
      }
      if (mounted) showILinkToast(context, '节点测速完成', isSuccess: true);
    } finally {
      if (mounted) setState(() => _testingAll = false);
    }
  }

  Future<void> _runFailover(String groupName) async {
    if (_failoverBusy) return;
    setState(() => _failoverBusy = true);
    try {
      final res = await _service.failover(group: groupName);
      await _loadControlExtras();
      if (res.switched) await _refresh();
      if (!mounted) return;
      final msg = res.switched
          ? '已将 ${res.group} 从 ${res.from} 切换至 ${res.to} (${res.delay}ms)'
          : (res.message?.isNotEmpty == true
                ? res.message!
                : '${res.group} 当前节点 ${res.current} 正常 (${res.delay}ms)');
      showILinkToast(context, msg, isSuccess: true);
    } catch (error) {
      if (mounted) showILinkToast(context, error.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _failoverBusy = false);
    }
  }

  Future<void> _toggleWatchdog(String groupName) async {
    final nextEnabled = !(_watchdog?.enabled ?? false);
    try {
      final status = await _service.setWatchdog(
        enabled: nextEnabled,
        group: groupName,
      );
      if (!mounted) return;
      setState(() => _watchdog = status);
      showILinkToast(
        context,
        status.enabled ? '已开启 5 分钟自动巡检降级 (${status.group})' : '已关闭自动巡检降级',
        isSuccess: true,
      );
    } catch (error) {
      if (mounted) showILinkToast(context, error.toString(), isError: true);
    }
  }

  Future<void> _showRuleDialog(String rawHost) async {
    final target = rawHost.split(':').first.trim();
    if (target.isEmpty) return;
    await p.showFloatingDialog<void>(
      context: context,
      child: p.AlertDialog(
        title: '改写分流规则',
        actions: [
          p.TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(_applyRule(target, 'direct'));
            },
            child: const Text('强制直连'),
          ),
          p.TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(_applyRule(target, 'proxy'));
            },
            child: const Text('走最终出口'),
          ),
          p.TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(_applyRule(target, 'reject'));
            },
            child: const Text('拦截阻断'),
          ),
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
        ],
        child: Text('目标：$target\n写入自定义规则后将断开当前匹配连接；如需长期全局接管可在配置页重启 $_backendLabel。'),
      ),
    );
  }

  Future<void> _applyRule(String target, String action) async {
    try {
      final res = await _service.ruleAction(target: target, action: action);
      if (!mounted) return;
      setState(() => _rules = res.rules);
      if (_tab == 1) await _loadConnectionsIfNeeded(force: true);
      if (!mounted) return;
      showILinkToast(
        context,
        action == 'remove'
            ? '已移除规则：$target'
            : (res.reloadRecommended ? '已写入规则（重启 $_backendLabel 后全面生效）' : '规则已更新'),
        isSuccess: true,
      );
    } catch (error) {
      if (mounted) showILinkToast(context, error.toString(), isError: true);
    }
  }

  Future<void> _showImportDialog() async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    var autoUpdate = false;
    var importing = false;
    try {
      await p.showFloatingDialog<void>(
        context: context,
        child: StatefulBuilder(
          builder: (dialogContext, setDialogState) => p.AlertDialog(
            title: '导入订阅配置',
            actions: [
              p.TextButton(
                onPressed: importing
                    ? null
                    : () => Navigator.of(dialogContext).pop(),
                child: const Text('取消'),
              ),
              p.TextButton(
                onPressed: importing
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final url = urlCtrl.text.trim();
                        if (name.isEmpty || !url.startsWith('https://')) {
                          showILinkToast(
                            context,
                            '请输入英文配置名与 https:// 订阅地址',
                            isError: true,
                          );
                          return;
                        }
                        setDialogState(() => importing = true);
                        try {
                          await _service.importConfig(
                            name: name,
                            url: url,
                            autoUpdate: autoUpdate,
                          );
                          if (dialogContext.mounted) {
                            Navigator.of(dialogContext).pop();
                          }
                          await _refresh();
                          if (mounted) {
                            showILinkToast(
                              context,
                              '已导入 $name.yaml',
                              isSuccess: true,
                            );
                          }
                        } catch (error) {
                          setDialogState(() => importing = false);
                          if (mounted) {
                            showILinkToast(
                              context,
                              error.toString(),
                              isError: true,
                            );
                          }
                        }
                      },
                child: Text(importing ? '导入中…' : '导入'),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                p.TextFormField(
                  controller: nameCtrl,
                  decoration: const p.InputDecoration(
                    hintText: '配置名（字母/数字/-/_，如 my_sub）',
                  ),
                ),
                const SizedBox(height: 10),
                p.TextFormField(
                  controller: urlCtrl,
                  decoration: const p.InputDecoration(
                    hintText: 'https:// 订阅链接',
                  ),
                ),
                const SizedBox(height: 10),
                p.SegmentedControl<bool>(
                  segments: const [(false, '仅单次导入'), (true, '加入自动更新')],
                  value: autoUpdate,
                  onChanged: (v) => setDialogState(() => autoUpdate = v),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      nameCtrl.dispose();
      urlCtrl.dispose();
    }
  }

  Future<void> _deleteConfig(String name) async {
    final ok = await _confirm(
      '删除配置文件',
      '将从路由器删除 $name 并移除同名自动更新订阅，此操作不可撤销。',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(() => _service.deleteConfig(name), toastMessage: '已删除 $name');
  }

  Future<void> _loadOcLogs() async {
    if (_logsLoading) return;
    setState(() => _logsLoading = true);
    try {
      final lines = await _service.logs();
      if (mounted) setState(() => _ocLogs = lines);
    } catch (error) {
      if (mounted) showILinkToast(context, error.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _logsLoading = false);
    }
  }

  Future<void> _startService() async {
    setState(() => _serviceBusy = true);
    try {
      await _service.service('start');
      for (var attempt = 0; attempt < 6; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 3));
        if (!mounted) return;
        try {
          await _refresh();
          if (_data != null) return;
        } catch (_) {
          // Wait for controller socket to come up.
        }
      }
      if (mounted) {
        setState(() => _error = '启动超时，请稍后下拉刷新重试。');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  Future<void> _serviceAction(String op) async {
    final label = switch (op) {
      'start' => '启动',
      'stop' => '停止',
      _ => '重启',
    };
    final ok = await _confirm(
      '$label $_backendLabel',
      op == 'stop' ? '停止后所有代理与透明代理规则失效，可能需要重启才能恢复。' : '$label 期间网络会短暂中断数秒。',
      destructive: op == 'stop',
    );
    if (!ok || !mounted) return;
    setState(() => _serviceBusy = true);
    try {
      await _service.service(op);
      if (!mounted) return;
      showILinkToast(context, '正在$label $_backendLabel…');
      await Future<void>.delayed(const Duration(seconds: 5));
      if (!mounted) return;
      await _refresh();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _serviceBusy = false);
    }
  }

  static String _modeLabel(String mode) => switch (mode) {
    'global' => '全局',
    'direct' => '直连',
    _ => '规则',
  };

  Widget _buildConfig(OpenClashData data) {
    final normalizedMode = switch (data.mode.toLowerCase()) {
      'global' => 'global',
      'direct' => 'direct',
      _ => 'rule',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ILinkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('运行模式', style: p.AppTextStyle.headline.of(context)),
              const SizedBox(height: 12),
              p.SegmentedControl<String>(
                segments: const [
                  ('rule', '规则'),
                  ('global', '全局'),
                  ('direct', '直连'),
                ],
                value: normalizedMode,
                onChanged: _busy || _serviceBusy ? (_) {} : _switchMode,
              ),
              if (data.supportsCoreSwitch) ...[
                const SizedBox(height: 14),
                Text(
                  '代理内核',
                  style: p.AppTextStyle.footnote.of(context, emphasized: true),
                ),
                const SizedBox(height: 8),
                p.SegmentedControl<String>(
                  segments: const [
                    ('mihomo', 'Mihomo'),
                    ('concord', 'Concord'),
                  ],
                  value: data.activeCore == 'concord' ? 'concord' : 'mihomo',
                  onChanged: _busy || _serviceBusy ? (_) {} : _switchCore,
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: p.OutlinedButton(
                      onPressed: _serviceBusy
                          ? null
                          : () => _serviceAction(
                              data.running ? 'restart' : 'start',
                            ),
                      child: Text(data.running ? '重启服务' : '启动服务'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: p.OutlinedButton(
                      onPressed: _serviceBusy || !data.running
                          ? null
                          : () => _serviceAction('stop'),
                      child: const Text('停止服务'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        ILinkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '配置文件',
                      style: p.AppTextStyle.headline.of(context),
                    ),
                  ),
                  p.TextButton(
                    onPressed: _serviceBusy ? null : _showImportDialog,
                    child: const Text('+ 导入订阅'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '切换会重启 $_backendLabel，网络短暂中断。点右侧刷新可读取订阅流量。',
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(
                      color: p.Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 10),
              if (_configEntries.isEmpty)
                Text('未发现配置文件', style: p.AppTextStyle.footnote.of(context))
              else
                for (final entry in _configEntries) _configRow(entry),
              const SizedBox(height: 12),
              ILinkKeyValue(
                '累计下载',
                formatBytes(data.downloadTotal),
                tabular: true,
              ),
              ILinkKeyValue(
                '累计上传',
                formatBytes(data.uploadTotal),
                tabular: true,
              ),
              ILinkKeyValue('混合端口', '${data.mixedPort}', tabular: true),
            ],
          ),
        ),
        ILinkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '自定义分流规则 (${_rules.length})',
                      style: p.AppTextStyle.headline.of(context),
                    ),
                  ),
                  if (_rules.isNotEmpty)
                    p.TextButton(
                      onPressed: _serviceBusy
                          ? null
                          : () => _serviceAction('restart'),
                      child: const Text('重启应用'),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (_rules.isEmpty)
                Text(
                  '可在「连接」列表中点击任意连接的「规则」快速添加直连/代理/阻断规则。',
                  style: p.AppTextStyle.caption1
                      .of(context)
                      .copyWith(
                        color: p.Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                )
              else
                for (final rule in _rules)
                  ILinkInsetRow(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rule.target,
                                style: p.AppTextStyle.subheadline.of(
                                  context,
                                  emphasized: true,
                                ),
                              ),
                              Text(
                                '${rule.kind.toUpperCase()} · ${rule.actionLabel}',
                                style: p.AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(
                                      color: p.Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        p.TextButton(
                          onPressed: () => _applyRule(rule.target, 'remove'),
                          child: const Text('移除'),
                        ),
                      ],
                    ),
                  ),
            ],
          ),
        ),
        ILinkExpandableCard(
          title: '内核日志',
          summary: _ocLogs.isEmpty ? '点击展开读取' : '${_ocLogs.length} 行',
          expanded: _logsExpanded,
          onToggle: () {
            final opening = !_logsExpanded;
            setState(() => _logsExpanded = opening);
            if (opening) _loadOcLogs();
          },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  p.TextButton(
                    onPressed: _logsLoading ? null : _loadOcLogs,
                    child: Text(_logsLoading ? '读取中…' : '刷新日志'),
                  ),
                ],
              ),
              if (_ocLogs.isEmpty)
                const Text('暂无日志')
              else
                p.SelectionArea(
                  child: Text(
                    _ocLogs.join('\n'),
                    style: p.AppTextStyle.caption2
                        .of(context)
                        .copyWith(fontFamily: 'monospace', height: 1.4),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InlineStat extends StatelessWidget {
  const _InlineStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          label,
          style: p.AppTextStyle.caption2
              .of(context)
              .copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: p.AppTextStyle.headline
                .of(context)
                .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
        ),
      ],
    );
  }
}
