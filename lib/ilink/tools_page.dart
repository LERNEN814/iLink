import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/icons/icons.dart' as icons;
import 'package:prism_ui/prism_ui.dart' as p;
import 'package:url_launcher/url_launcher.dart';
import 'package:luci_mobile/ilink/ilink_controller.dart';
import 'package:luci_mobile/ilink/ilink_feature_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_glass.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';
import 'package:luci_mobile/ilink/ilink_notifications.dart';
import 'package:luci_mobile/ilink/ilink_ops.dart';
import 'package:luci_mobile/ilink/ilink_settings.dart';
import 'package:luci_mobile/ilink/ilink_terminal.dart';
import 'package:luci_mobile/ilink/ilink_theme.dart';
import 'package:luci_mobile/ilink/ilink_widgets.dart';

class ToolsPage extends ConsumerStatefulWidget {
  const ToolsPage({super.key});

  @override
  ConsumerState<ToolsPage> createState() => _ToolsState();
}

class _ToolsState extends ConsumerState<ToolsPage> {
  final TextEditingController _link = TextEditingController();
  List<DownloadJob> _jobs = const [];
  List<String> _updates = const [];
  int _pinnedUpdates = 0;
  bool _checkingFirmware = false;
  FirmwareInfo? _firmware;
  String? _firmwareNote;
  bool _downloading = false;
  String? _removingJobId;
  bool _checkingUpdates = false;
  bool _updatesChecked = false;
  String? _updateError;
  bool _upgrading = false;
  String _upgradeState = 'idle';
  List<String> _upgradeLog = const [];
  String? _downloadNote;
  FastNetResult? _fastNet;
  String? _fastNetLabel;
  bool _fastNetBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshJobs());
  }

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  Future<void> _refreshJobs() async {
    try {
      final jobs = await DownloaderService(
        ref.read(iLinkProvider).client,
      ).jobs();
      if (mounted) setState(() => _jobs = jobs);
    } catch (error) {
      if (mounted) setState(() => _downloadNote = error.toString());
    }
  }

  Future<void> _submitLink() async {
    final url = _link.text.trim();
    if (url.isEmpty) return;
    setState(() {
      _downloading = true;
      _downloadNote = null;
    });
    try {
      final kind = await DownloaderService(
        ref.read(iLinkProvider).client,
      ).submit(url);
      _link.clear();
      if (!mounted) return;
      final note = kind == 'torrent'
          ? '已提交到 qBittorrent'
          : '已开始解析并下载到 video 目录';
      setState(() => _downloadNote = note);
      showILinkToast(context, note, isSuccess: true);
      await _refreshJobs();
    } catch (error) {
      if (mounted) setState(() => _downloadNote = error.toString());
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _removeJob(DownloadJob job) async {
    if (_removingJobId != null) return;
    final confirmed = await p.showFloatingDialog<bool>(
      context: context,
      child: p.AlertDialog(
        title: '移除下载任务？',
        destructive: true,
        actions: [
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('移除'),
          ),
        ],
        child: Text(job.name.isEmpty ? job.id : job.name),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _removingJobId = job.id);
    try {
      await DownloaderService(ref.read(iLinkProvider).client).remove(job);
      await _refreshJobs();
      if (mounted) showILinkToast(context, '已移除任务', isSuccess: true);
    } catch (error) {
      if (mounted) setState(() => _downloadNote = error.toString());
    } finally {
      if (mounted) setState(() => _removingJobId = null);
    }
  }

  Future<void> _openTerminal() async {
    if (!await confirmTerminal(context)) return;
    if (!mounted) return;
    await Navigator.of(context).push(
      p.CardPageRoute<void>(
        builder: (_) => ILinkTerminalPage(
          service: SystemInfoService(ref.read(iLinkProvider).client),
        ),
      ),
    );
  }

  Future<void> _openLogs() async {
    await Navigator.of(context).push(
      p.CardPageRoute<void>(
        builder: (_) => ILinkLogViewerPage(
          service: SystemInfoService(ref.read(iLinkProvider).client),
        ),
      ),
    );
  }

  Future<void> _openPorts() async {
    await Navigator.of(context).push(
      p.CardPageRoute<void>(
        builder: (_) => ILinkPortsPage(
          service: SystemInfoService(ref.read(iLinkProvider).client),
        ),
      ),
    );
  }

  Future<void> _checkFirmware() async {
    setState(() => _checkingFirmware = true);
    try {
      final info = await SystemInfoService(
        ref.read(iLinkProvider).client,
      ).firmware();
      if (!mounted) return;
      setState(() {
        _firmware = info;
        _firmwareNote = info.available.isEmpty
            ? '当前 ${info.release} 已是最新'
            : '有 ${info.available.length} 个基础组件新版本，需在网页端更新';
      });
    } catch (error) {
      if (mounted) setState(() => _firmwareNote = error.toString());
    } finally {
      if (mounted) setState(() => _checkingFirmware = false);
    }
  }

  Future<void> _openLuCiFlash() async {
    final lanUrl = ref.read(iLinkProvider).profile?.lanUrl.trim() ?? '';
    final lanHost = Uri.tryParse(lanUrl)?.host;
    final host = (lanHost != null && lanHost.isNotEmpty)
        ? lanHost
        : '192.168.100.1';
    final uri = Uri.parse('http://$host/cgi-bin/luci/admin/system/flash');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _startUpgrade() async {
    final confirmed = await p.showFloatingDialog<bool>(
      context: context,
      child: p.AlertDialog(
        title: '更新全部应用？',
        destructive: true,
        actions: [
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          p.TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('开始更新'),
          ),
        ],
        child: Text(
          '将升级 ${_updates.length} 个软件包，期间网络可能短暂波动；'
          '正在运行的服务会在完成后自动重启。固件不会被动到。',
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    const noticeId = 4099;
    const notifier = TransferNotifier();
    setState(() {
      _upgrading = true;
      _upgradeState = 'running';
      _upgradeLog = const [];
      _updateError = null;
    });
    try {
      await SystemInfoService(ref.read(iLinkProvider).client).startUpgrade();
      unawaited(
        notifier.progress(
          id: noticeId,
          title: '正在更新应用',
          text: '${_updates.length} 个软件包',
          fraction: 0.5,
        ),
      );
      await _pollUpgrade(noticeId: noticeId, notifier: notifier);
    } catch (error) {
      unawaited(
        notifier.done(
          id: noticeId,
          title: '更新失败',
          text: error.toString(),
          failed: true,
        ),
      );
      if (mounted) {
        setState(() {
          _upgrading = false;
          _upgradeState = 'error';
          _upgradeLog = [error.toString()];
        });
      }
    }
  }

  Future<void> _pollUpgrade({
    required int noticeId,
    required TransferNotifier notifier,
  }) async {
    for (var attempt = 0; attempt < 120; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      if (!mounted) return;
      try {
        final status = await SystemInfoService(
          ref.read(iLinkProvider).client,
        ).upgradeStatus();
        if (!mounted) return;
        setState(() {
          _upgradeState = status.state;
          _upgradeLog = status.tail;
        });
        if (status.state != 'running') break;
      } catch (_) {
        // Keep polling while router restarts services.
      }
    }
    final stillRunning = _upgradeState == 'running';
    final failed = _upgradeState == 'error';
    unawaited(
      notifier.done(
        id: noticeId,
        title: failed
            ? '更新失败'
            : stillRunning
            ? '升级仍在后台运行'
            : '应用更新完成',
        text: failed
            ? (_upgradeLog.isEmpty ? '见路由器日志' : _upgradeLog.last)
            : stillRunning
            ? '轮询已超时，请稍后重新检查状态'
            : '服务已按需重启',
        failed: failed,
      ),
    );
    if (!mounted) return;
    setState(() => _upgrading = false);
    if (!stillRunning) await _checkUpdates();
  }

  Future<void> _checkUpdates() async {
    setState(() {
      _checkingUpdates = true;
      _updateError = null;
    });
    try {
      final check = await SystemInfoService(
        ref.read(iLinkProvider).client,
      ).updates();
      if (mounted) {
        setState(() {
          _updatesChecked = true;
          _updates = check.packages;
          _pinnedUpdates = check.pinned;
        });
        showILinkToast(
          context,
          check.packages.isEmpty
              ? '当前软件包均已是最新'
              : '发现 ${check.packages.length} 个可更新软件包',
          isSuccess: true,
        );
      }
    } catch (error) {
      if (mounted) setState(() => _updateError = error.toString());
    } finally {
      if (mounted) setState(() => _checkingUpdates = false);
    }
  }

  Future<void> _runFastNet(String kind) async {
    final service = FastNetService(ref.read(iLinkProvider).client);
    setState(() {
      _fastNetBusy = true;
      _fastNetLabel = switch (kind) {
        'nat' => 'NAT 检测',
        'ipv6' => 'IPv6 检测',
        _ => '快速体检',
      };
      _fastNet = null;
    });
    try {
      final result = switch (kind) {
        'nat' => await service.nat(),
        'ipv6' => await service.ipv6(),
        _ => await service.quick(),
      };
      if (mounted) setState(() => _fastNet = result);
    } catch (error) {
      if (mounted) {
        setState(
          () => _fastNet = FastNetResult(
            summary: {'error': error.toString()},
            logs: const [],
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _fastNetBusy = false);
    }
  }

  static String _summaryLabel(String key) => switch (key) {
    'natType' => 'NAT 类型',
    'natError' => 'NAT 状态',
    'publicIp' || 'externalIp' => '公网 IP',
    'ipv6' || 'hasIpv6' => 'IPv6 支持',
    'ipv6Address' => 'IPv6 地址',
    'ipv6Info' => 'IPv6 状态',
    'mappedAddress' => '公网映射',
    'stunServer' => 'STUN 服务器',
    'mapping' => '映射行为',
    'filtering' => '过滤行为',
    'error' => '异常信息',
    _ => key,
  };

  Widget _fastNetCard() {
    final scheme = p.Theme.of(context).colorScheme;
    final result = _fastNet;
    final summary = result?.summary ?? const <String, dynamic>{};
    final ping = (summary['pingMs'] as num?)?.toStringAsFixed(1);
    final jitter = (summary['jitterMs'] as num?)?.toStringAsFixed(1);
    final down = (summary['downloadBps'] as num?)?.toDouble();
    final up = (summary['uploadBps'] as num?)?.toDouble();
    final recentLogs = result == null || result.logs.isEmpty
        ? const <String>[]
        : result.logs.skip(math.max(0, result.logs.length - 8)).toList();

    return ILinkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('网络体检', style: p.AppTextStyle.headline.of(context)),
          const SizedBox(height: 6),
          Text(
            '在路由器上测速，会短暂占用带宽并消耗流量。',
            style: p.AppTextStyle.caption1
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: p.OutlinedButton(
                  onPressed: _fastNetBusy ? null : () => _runFastNet('quick'),
                  child: const Text('快速体检'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: p.OutlinedButton(
                  onPressed: _fastNetBusy ? null : () => _runFastNet('nat'),
                  child: const Text('NAT'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: p.OutlinedButton(
                  onPressed: _fastNetBusy ? null : () => _runFastNet('ipv6'),
                  child: const Text('IPv6'),
                ),
              ),
            ],
          ),
          if (_fastNetBusy) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                const p.ActivityIndicator(size: 18),
                const SizedBox(width: 10),
                Text(
                  '正在执行${_fastNetLabel ?? '检测'}…',
                  style: p.AppTextStyle.footnote.of(context),
                ),
              ],
            ),
          ],
          if (result != null) ...[
            const SizedBox(height: 12),
            if (ping != null)
              ILinkKeyValue(
                '延迟',
                jitter != null ? '$ping ms（抖动 $jitter ms）' : '$ping ms',
                tabular: true,
              ),
            if (down != null)
              ILinkKeyValue('下载', '${formatBytes(down / 8)}/s', tabular: true),
            if (up != null)
              ILinkKeyValue('上传', '${formatBytes(up / 8)}/s', tabular: true),
            for (final entry in summary.entries)
              if (!const {
                'pingMs',
                'jitterMs',
                'downloadBps',
                'uploadBps',
              }.contains(entry.key))
                ILinkKeyValue(_summaryLabel(entry.key), '${entry.value}'),
            if (recentLogs.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: ShapeDecoration(
                  color: p.SurfaceLevel.inset.colorOf(scheme),
                  shape: p.AppShape.all(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final line in recentLogs)
                      Text(
                        line,
                        style: p.AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final slice = ref.watch(
      iLinkProvider.select(
        (s) => (release: s.data?.release ?? '', refreshing: s.refreshing),
      ),
    );
    final scheme = p.Theme.of(context).colorScheme;
    return ILinkPage(
      title: '工具',
      refreshing: slice.refreshing,
      onRefresh: () => ref.read(iLinkProvider).refresh(resetTransport: true),
      children: [
        ILinkSettingsBar(onTap: () => openSettings(context)),
        const ILinkSectionTitle('终端'),
        ILinkTerminalTile(onTap: _openTerminal),
        const ILinkSectionTitle('运维与诊断'),
        ILinkCard(
          onTap: _openLogs,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('系统日志', style: p.AppTextStyle.headline.of(context)),
                    const SizedBox(height: 2),
                    Text(
                      '按服务过滤 logread 日志，支持一键复制排查',
                      style: p.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              icons.GlyphIcon(
                ILinkGlyphs.chevronForward,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
        ILinkCard(
          onTap: _openPorts,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '端口转发与唤醒 (WoL)',
                      style: p.AppTextStyle.headline.of(context),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '查看防火墙转发、UPnP 动态映射与发送网络唤醒包',
                      style: p.AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              icons.GlyphIcon(
                ILinkGlyphs.chevronForward,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
        const ILinkSectionTitle('下载'),
        ILinkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              p.TextFormField(
                controller: _link,
                decoration: const p.InputDecoration(
                  hintText: '粘贴视频链接、m3u8、磁链或 .torrent',
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: p.FilledButton(
                      onPressed: _downloading ? null : _submitLink,
                      child: Text(_downloading ? '提交中…' : '发送下载'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  p.OutlinedButton(
                    onPressed: _refreshJobs,
                    child: const Text('刷新'),
                  ),
                ],
              ),
              if (_downloadNote != null) ...[
                const SizedBox(height: 8),
                Text(
                  _downloadNote!,
                  style: p.AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (_jobs.isNotEmpty) const SizedBox(height: 10),
              for (final job in _jobs)
                ILinkInsetRow(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              job.name.isEmpty ? job.id : job.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: p.AppTextStyle.footnote.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                          ),
                          p.TextButton(
                            onPressed: _removingJobId == job.id
                                ? null
                                : () => _removeJob(job),
                            child: Text(
                              _removingJobId == job.id ? '移除中' : '移除',
                            ),
                          ),
                        ],
                      ),
                      p.LinearProgressIndicator(
                        value: job.progress.clamp(0, 1),
                        minHeight: 4,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                      if (job.detail.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${job.state} · ${job.detail}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: p.AppTextStyle.caption1
                              .of(context)
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
        const ILinkSectionTitle('网络体检'),
        _fastNetCard(),
        const ILinkSectionTitle('固件与应用更新'),
        ILinkCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '系统固件',
                      style: p.AppTextStyle.headline.of(context),
                    ),
                  ),
                  Text(
                    _firmware?.release ?? slice.release,
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: p.OutlinedButton(
                      onPressed: _checkingFirmware ? null : _checkFirmware,
                      child: Text(_checkingFirmware ? '检查中…' : '检查固件更新'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: p.OutlinedButton(
                      onPressed: _openLuCiFlash,
                      child: const Text('打开固件升级'),
                    ),
                  ),
                ],
              ),
              if (_firmwareNote != null)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _firmwareNote!,
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                '刷写固件在系统浏览器中完成；应用只检查系统组件版本。',
                style: p.AppTextStyle.caption1
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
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
                      '软件包更新',
                      style: p.AppTextStyle.headline.of(context),
                    ),
                  ),
                  Text(
                    !_updatesChecked
                        ? '尚未检查'
                        : _updates.isNotEmpty
                        ? '${_updates.length} 个可更新'
                        : _pinnedUpdates > 0
                        ? '已是最新（$_pinnedUpdates 个系统锁定）'
                        : '已是最新',
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: p.OutlinedButton(
                      onPressed: _checkingUpdates || _upgrading
                          ? null
                          : _checkUpdates,
                      child: Text(_checkingUpdates ? '检查中…' : '检查更新'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: p.FilledButton(
                      onPressed: _upgrading || _updates.isEmpty
                          ? null
                          : _startUpgrade,
                      child: Text(_upgrading ? '更新中…' : '一键更新'),
                    ),
                  ),
                ],
              ),
              if (_updateError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _updateError!,
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.error),
                  ),
                ),
              if (_updates.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final pkg in _updates.take(16))
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: ShapeDecoration(
                          color: scheme.surfaceContainerHighest.withValues(
                            alpha: 0.6,
                          ),
                          shape: p.AppShape.full,
                        ),
                        child: Text(
                          pkg,
                          style: p.AppTextStyle.caption2.of(context),
                        ),
                      ),
                    if (_updates.length > 16)
                      Text(
                        '等共 ${_updates.length} 个',
                        style: p.AppTextStyle.caption2
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                  ],
                ),
              ],
              if (_upgrading || _upgradeState != 'idle')
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    switch (_upgradeState) {
                      'done' => '更新完成',
                      'error' => '更新失败，请查看路由器日志',
                      'running' => '正在更新，请勿断电',
                      _ => '准备中',
                    },
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(
                          color: _upgradeState == 'error'
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              if (_upgradeLog.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _upgradeLog.last,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: p.AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
