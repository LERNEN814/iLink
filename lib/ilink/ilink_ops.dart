import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' as icons;
import 'package:prism_ui/prism_ui.dart' as p;
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';

class ILinkLogViewerPage extends StatefulWidget {
  const ILinkLogViewerPage({
    super.key,
    required this.service,
    this.initialFilter = 'all',
    this.initialLines,
  });

  final SystemInfoService service;
  final String initialFilter;
  final List<String>? initialLines;

  @override
  State<ILinkLogViewerPage> createState() => _ILinkLogViewerPageState();
}

class _ILinkLogViewerPageState extends State<ILinkLogViewerPage> {
  static const _filters = [
    ('all', '全部'),
    ('ilink', 'iLink'),
    ('retuor', 'Retuor'),
    ('openclash', 'OpenClash'),
    ('ddnsto', 'DDNSTO'),
    ('kernel', '内核'),
    ('alist', 'AList'),
    ('qbittorrent', 'qBittorrent'),
    ('fastnet', 'FastNet'),
  ];

  late String _filter = widget.initialFilter;
  List<String> _lines = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final seeded = widget.initialLines;
    if (seeded != null) {
      _lines = seeded;
    } else {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.logs(filter: _filter, lines: 120);
      if (mounted) setState(() => _lines = result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _copyAll() {
    if (_lines.isEmpty) return;
    Clipboard.setData(ClipboardData(text: _lines.join('\n')));
    showILinkToast(context, '已复制 ${_lines.length} 行日志', isSuccess: true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    return ILinkPage(
      title: '系统日志',
      refreshing: _loading,
      onRefresh: _load,
      action: _lines.isEmpty
          ? null
          : p.AppBarActionButton(
              data: p.IconButtonData(
                glyph: ILinkGlyphs.copy,
                tooltip: '复制全部日志',
                onPressed: _copyAll,
              ),
            ),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final item in _filters)
              ILinkSpringPress(
                onTap: _loading
                    ? null
                    : () {
                        setState(() => _filter = item.$1);
                        unawaited(_load());
                      },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: ShapeDecoration(
                    color: _filter == item.$1
                        ? scheme.primary.withValues(alpha: 0.16)
                        : p.SurfaceLevel.inset.colorOf(scheme),
                    shape: p.AppShape.full.copyWith(
                      side: BorderSide(
                        color: _filter == item.$1
                            ? scheme.primary.withValues(alpha: 0.45)
                            : const Color(0x00000000),
                        width: 0.8,
                      ),
                    ),
                  ),
                  child: Text(
                    item.$2,
                    style: p.AppTextStyle.caption1
                        .of(context, emphasized: _filter == item.$1)
                        .copyWith(
                          color: _filter == item.$1
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_error != null) ILinkMessage(_error!),
        if (_loading && _lines.isEmpty)
          const ILinkCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ILinkShimmer(width: double.infinity, height: 14),
                SizedBox(height: 8),
                ILinkShimmer(width: 240, height: 14),
                SizedBox(height: 8),
                ILinkShimmer(width: 280, height: 14),
              ],
            ),
          )
        else if (_lines.isEmpty)
          const ILinkEmpty('暂无匹配日志', glyph: ILinkGlyphs.terminal)
        else
          ILinkCard(
            child: p.SelectionArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '共 ${_lines.length} 行 · 长按可选中复制',
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _lines.join('\n'),
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(
                          fontFamily: 'monospace',
                          height: 1.45,
                          color: scheme.onSurface,
                        ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class ILinkPortsPage extends StatefulWidget {
  const ILinkPortsPage({super.key, required this.service, this.initialData});

  final SystemInfoService service;
  final PortsOverview? initialData;

  @override
  State<ILinkPortsPage> createState() => _ILinkPortsPageState();
}

class _ILinkPortsPageState extends State<ILinkPortsPage> {
  final TextEditingController _mac = TextEditingController();
  PortsOverview? _ports;
  bool _loading = false;
  bool _sendingWol = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialData != null) {
      _ports = widget.initialData;
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _mac.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.service.ports();
      if (mounted) setState(() => _ports = result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendWol() async {
    final mac = _mac.text.trim();
    if (!RegExp(r'^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$').hasMatch(mac)) {
      showILinkToast(
        context,
        '请输入标准 MAC 地址（例如 AA:BB:CC:DD:EE:FF）',
        isError: true,
      );
      return;
    }
    setState(() => _sendingWol = true);
    try {
      final res = await widget.service.wol(mac);
      if (!mounted) return;
      showILinkToast(
        context,
        res.sent
            ? '已发送唤醒包到 $mac'
            : (res.output.isNotEmpty ? res.output : '唤醒发送失败'),
        isSuccess: res.sent,
        isError: !res.sent,
      );
    } catch (error) {
      if (mounted) showILinkToast(context, error.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _sendingWol = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = p.Theme.of(context).colorScheme;
    final ports = _ports;
    return ILinkPage(
      title: '端口转发与唤醒',
      refreshing: _loading,
      onRefresh: _load,
      children: [
        if (_error != null) ILinkMessage(_error!),
        const ILinkSectionTitle('局域网唤醒 (Wake-on-LAN)'),
        ILinkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              p.TextFormField(
                controller: _mac,
                decoration: const p.InputDecoration(
                  hintText: '目标设备 MAC（如 AA:BB:CC:DD:EE:FF）',
                ),
              ),
              const SizedBox(height: 10),
              p.FilledButton(
                onPressed: _sendingWol ? null : _sendWol,
                child: Text(_sendingWol ? '发送中…' : '发送魔术唤醒包'),
              ),
              const SizedBox(height: 6),
              Text(
                '提示：也可以直接在首页「设备」列表点击离线设备直接唤醒。',
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        const ILinkSectionTitle('防火墙端口转发'),
        if (_loading && ports == null)
          const ILinkCard(
            child: Column(
              children: [
                ILinkShimmer(width: double.infinity, height: 18),
                SizedBox(height: 10),
                ILinkShimmer(width: double.infinity, height: 18),
              ],
            ),
          )
        else if (ports == null || ports.redirects.isEmpty)
          const ILinkEmpty('暂未配置静态端口转发规则', glyph: ILinkGlyphs.network)
        else
          ILinkCard(
            child: Column(
              children: [
                for (final r in ports.redirects)
                  ILinkInsetRow(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                r.name.isEmpty ? '转发规则' : r.name,
                                style: p.AppTextStyle.headline.of(context),
                              ),
                            ),
                            ILinkStatusPill(
                              r.enabled ? '已启用' : '已停用',
                              online: r.enabled,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ILinkKeyValue(
                          r.proto.toUpperCase(),
                          '${r.srcPort} → ${r.destIp}:${r.destPort.isEmpty ? r.srcPort : r.destPort}',
                          tabular: true,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const ILinkSectionTitle('UPnP 动态映射'),
        if (ports == null || ports.upnp.isEmpty)
          const ILinkEmpty('当前无 UPnP 活动租约', glyph: ILinkGlyphs.proxy)
        else
          ILinkCard(
            child: Column(
              children: [
                for (final u in ports.upnp)
                  ILinkInsetRow(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          u.desc.isEmpty ? '${u.proto} 映射' : u.desc,
                          style: p.AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        const SizedBox(height: 4),
                        ILinkKeyValue(
                          u.proto.toUpperCase(),
                          '${u.extPort} → ${u.destIp}:${u.intPort}',
                          tabular: true,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class ILinkTunnelCertCard extends ConsumerStatefulWidget {
  const ILinkTunnelCertCard({super.key, this.initialStatus});

  final TunnelCertStatus? initialStatus;

  @override
  ConsumerState<ILinkTunnelCertCard> createState() =>
      _ILinkTunnelCertCardState();
}

class _ILinkTunnelCertCardState extends ConsumerState<ILinkTunnelCertCard> {
  TunnelCertStatus? _status;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialStatus != null) {
      _status = widget.initialStatus;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load() async {
    final client = ref.read(iLinkProvider).client;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await SystemInfoService(client).tunnelCert();
      if (mounted) setState(() => _status = result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  static String _normFp(String raw) =>
      raw.replaceAll(':', '').trim().toUpperCase();

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(iLinkProvider.select((s) => s.profile));
    final scheme = p.Theme.of(context).colorScheme;
    final status = _status;
    final localFp = _normFp(profile?.certificateSha256 ?? '');
    final remoteFp = _normFp(status?.certFingerprint ?? '');
    final fpMatched =
        localFp.isNotEmpty && remoteFp.isNotEmpty && localFp == remoteFp;
    final days = status?.certDaysRemaining;
    final certExpiring = days != null && days < 30;

    return ILinkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'DDNSTO 与网关证书',
                  style: p.AppTextStyle.headline.of(context),
                ),
              ),
              p.IconButton(
                tooltip: '刷新状态',
                onPressed: _loading ? null : _load,
                icon: _loading
                    ? const p.ActivityIndicator(size: 16)
                    : icons.GlyphIcon(
                        ILinkGlyphs.refresh,
                        size: 18,
                        color: scheme.onSurfaceVariant,
                      ),
              ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _error!,
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.error),
              ),
            )
          else if (status == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: ILinkShimmer(width: double.infinity, height: 16),
            )
          else ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'DDNSTO 守护进程',
                    style: p.AppTextStyle.subheadline.of(context),
                  ),
                ),
                ILinkStatusPill(
                  status.ddnstoRunning ? '在线' : '未运行',
                  online: status.ddnstoRunning,
                ),
              ],
            ),
            if (status.ddnstoAddress.isNotEmpty) ...[
              const SizedBox(height: 6),
              ILinkKeyValue('远程地址', status.ddnstoAddress, copyable: true),
            ],
            if (status.certNotAfter.isNotEmpty)
              ILinkKeyValue(
                '证书有效期',
                days != null
                    ? '剩余 $days 天 · ${status.certNotAfter}'
                    : status.certNotAfter,
              ),
            if (certExpiring)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(
                  '网关自签证书即将到期，续签后需在连接设置中更新 SHA-256 指纹。',
                  style: p.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.warning),
                ),
              ),
            if (remoteFp.isNotEmpty) ...[
              ILinkKeyValue(
                '指纹校验',
                localFp.isEmpty
                    ? '本机未固定 LAN 证书指纹'
                    : (fpMatched ? '与本机固定指纹一致' : '与本机固定指纹不一致！'),
              ),
              ILinkKeyValue(
                'SHA-256',
                '${remoteFp.substring(0, remoteFp.length.clamp(0, 16))}…',
                tabular: true,
              ),
            ],
            const SizedBox(height: 10),
            p.OutlinedButton(
              onPressed: () {
                final summary = [
                  if (status.certLanUrl.isNotEmpty) 'LAN: ${status.certLanUrl}',
                  if (profile?.remoteUrl.isNotEmpty == true)
                    'DDNSTO: ${profile!.remoteUrl}',
                  if (remoteFp.isNotEmpty) 'SHA256: $remoteFp',
                ].join('\n');
                Clipboard.setData(ClipboardData(text: summary));
                showILinkToast(context, '已复制新设备配对摘要（不含令牌）', isSuccess: true);
              },
              child: const Text('复制新设备配对摘要'),
            ),
          ],
        ],
      ),
    );
  }
}
