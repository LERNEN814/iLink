import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:luci_mobile/ilink/ilink_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';

class OpenClashService {
  OpenClashService(this.client) : _fakeData = null;

  /// In-memory data for widget tests; the gateway is not contacted.
  OpenClashService.fake(OpenClashData data) : client = null, _fakeData = data;

  final ILinkGatewayClient? client;
  final OpenClashData? _fakeData;

  Future<OpenClashData> load() async {
    final fake = _fakeData;
    if (fake != null) return fake;
    final gateway = client!;
    try {
      // v0.4 gateway: status and groups in one round trip.
      return OpenClashData.fromJson(
        await gateway.json('GET', 'openclash/overview'),
      );
    } on ILinkApiException catch (error) {
      // Older gateway: fall back to the two-request path.
      if (error.statusCode != 404) rethrow;
    }
    final results = await Future.wait([
      gateway.json('GET', 'openclash/status'),
      gateway.json('GET', 'openclash/groups'),
    ]);
    return OpenClashData.fromJson({...results[0], ...results[1]});
  }

  Future<IpQuality> ipCheck() async =>
      IpQuality.fromJson(await client!.json('GET', 'openclash/ipcheck'));

  Future<List<ProxyConnection>> connectionList() async {
    final fake = _fakeData;
    if (fake != null) return fake.connections;
    final result = await client!.json('GET', 'openclash/connections');
    return (result['connectionList'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) => ProxyConnection.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList();
  }

  Future<void> select(String group, String proxy) async {
    if (_fakeData != null) return;
    await client!.json('POST', 'openclash/select', {
      'group': group,
      'proxy': proxy,
    });
  }

  /// Tests every node of a group with one core call; failures come back as -1.
  Future<Map<String, int>> testGroupDelay(String group) async {
    final fake = _fakeData;
    if (fake != null) return const {};
    final result = await client!.json('POST', 'openclash/group-delay', {
      'group': group,
    });
    return (result['delays'] as Map? ?? const {}).map(
      (key, value) => MapEntry('$key', value is int ? value : -1),
    );
  }

  Future<int> testDelay(String proxy) async {
    if (_fakeData != null) return 88;
    final result = await client!.json('POST', 'openclash/test-delay', {
      'proxy': proxy,
    });
    return (result['delay'] as num?)?.toInt() ?? 0;
  }

  Future<({List<String> configs, String current, List<ConfigEntry> entries})>
  loadConfigs() async {
    final fake = _fakeData;
    if (fake != null) {
      return (
        configs: const <String>[],
        current: fake.configName,
        entries: const <ConfigEntry>[],
      );
    }
    final result = await client!.json('GET', 'openclash/configs');
    return (
      configs: (result['configs'] as List? ?? const [])
          .map((item) => '$item')
          .toList(),
      current: result['current']?.toString() ?? '',
      entries: (result['entries'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => ConfigEntry.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
    );
  }

  Future<({List<String> configs, String current})> configs() async {
    final loaded = await loadConfigs();
    return (configs: loaded.configs, current: loaded.current);
  }

  Future<List<ConfigEntry>> configEntries() async =>
      (await loadConfigs()).entries;

  Future<SubscriptionUsage> subscription(String name) async {
    if (_fakeData != null) {
      return const SubscriptionUsage(used: 0, total: 0, expire: 0);
    }
    return SubscriptionUsage.fromJson(
      await client!.json('POST', 'openclash/subscription', {'name': name}),
    );
  }

  Future<void> setMode(String mode) async {
    if (_fakeData != null) return;
    await client!.json('POST', 'openclash/mode', {'mode': mode});
  }

  Future<void> service(String op) async {
    if (_fakeData != null) return;
    await client!.json('POST', 'openclash/service', {'op': op});
  }

  Future<void> switchConfig(String name) async {
    if (_fakeData != null) return;
    await client!.json('POST', 'openclash/switch-config', {'name': name});
  }

  Future<void> switchCore(String core) async {
    if (_fakeData != null) return;
    await client!.json('POST', 'openclash/core', {'core': core});
  }

  Future<void> close(String id) async {
    if (_fakeData != null) return;
    await client!.json('POST', 'openclash/close', {'id': id});
  }

  Future<List<OpenClashRule>> rules() async {
    if (_fakeData != null) return const [];
    final result = await client!.json('GET', 'openclash/rules');
    return (result['rules'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => OpenClashRule.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<({List<OpenClashRule> rules, bool reloadRecommended})> ruleAction({
    required String target,
    required String action,
    String group = '🎯 最终出口',
    bool reload = false,
  }) async {
    if (_fakeData != null) {
      return (rules: const <OpenClashRule>[], reloadRecommended: false);
    }
    final result = await client!.json('POST', 'openclash/rule-action', {
      'target': target,
      'action': action,
      'group': group,
      if (reload) 'reload': true,
    });
    return (
      rules: (result['rules'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (item) => OpenClashRule.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      reloadRecommended: result['reloadRecommended'] == true,
    );
  }

  Future<void> importConfig({
    required String name,
    required String url,
    bool autoUpdate = false,
  }) async {
    if (_fakeData != null) return;
    final res = await client!.json('POST', 'openclash/import-config', {
      'name': name,
      'url': url,
      'autoUpdate': autoUpdate,
    });
    if (res['error'] != null) {
      throw ILinkApiException(res['error'].toString());
    }
  }

  Future<void> deleteConfig(String name) async {
    if (_fakeData != null) return;
    final res = await client!.json('POST', 'openclash/delete-config', {
      'name': name,
    });
    if (res['error'] != null) {
      throw ILinkApiException(res['error'].toString());
    }
  }

  Future<List<String>> logs({int lines = 60}) async {
    if (_fakeData != null) return const [];
    final result = await client!.json('GET', 'openclash/logs');
    return (result['lines'] as List? ?? const []).map((e) => '$e').toList();
  }

  Future<FailoverResult> failover({String? group}) async {
    if (_fakeData != null) {
      return FailoverResult(
        checked: true,
        switched: false,
        group: group ?? '',
        current: 'Node',
        delay: 60,
      );
    }
    return FailoverResult.fromJson(
      await client!.json('POST', 'openclash/failover', {
        // ignore: use_null_aware_elements
        if (group != null) 'group': group,
      }),
    );
  }

  Future<WatchdogStatus> watchdogStatus() async {
    if (_fakeData != null) {
      return const WatchdogStatus(
        enabled: false,
        group: '🎯 最终出口',
        history: [],
      );
    }
    return WatchdogStatus.fromJson(
      await client!.json('GET', 'openclash/watchdog'),
    );
  }

  Future<WatchdogStatus> setWatchdog({
    required bool enabled,
    String group = '🎯 最终出口',
  }) async {
    if (_fakeData != null) {
      return WatchdogStatus(enabled: enabled, group: group, history: const []);
    }
    return WatchdogStatus.fromJson(
      await client!.json('POST', 'openclash/watchdog-set', {
        'enabled': enabled,
        'group': group,
      }),
    );
  }
}

class FastNetService {
  FastNetService(this.client) : _fake = null;

  /// In-memory result for widget tests.
  FastNetService.fake(FastNetResult result) : client = null, _fake = result;

  final ILinkGatewayClient? client;
  final FastNetResult? _fake;

  Future<FastNetResult> quick() => _run('fastnet/quick');
  Future<FastNetResult> nat() => _run('fastnet/nat');
  Future<FastNetResult> ipv6() => _run('fastnet/ipv6');

  Future<FastNetResult> _run(String path) async {
    final fake = _fake;
    if (fake != null) return fake;
    return FastNetResult.fromJson(await client!.json('GET', path));
  }
}

class DownloaderService {
  DownloaderService(this.client);

  final ILinkGatewayClient client;

  Future<String> submit(String url) async {
    final result = await client.json('POST', 'downloader/submit', {'url': url});
    return result['kind']?.toString() ?? 'unknown';
  }

  Future<List<DownloadJob>> jobs() async {
    final result = await client.json('GET', 'downloader/jobs');
    final torrents = (result['torrents'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (item) => DownloadJob.fromTorrent(Map<String, dynamic>.from(item)),
        );
    final videos = (result['videos'] as List? ?? const []).whereType<Map>().map(
      (item) => DownloadJob.fromVideo(Map<String, dynamic>.from(item)),
    );
    return [...torrents, ...videos];
  }

  Future<void> remove(DownloadJob job) => client.json(
    'POST',
    'downloader/remove',
    {'kind': job.kind, 'id': job.id},
  );
}

class SystemInfoService {
  SystemInfoService(this.client);

  final ILinkGatewayClient client;

  Future<List<ServiceState>> services() async {
    final result = await client.json('GET', 'system/services');
    return (result['services'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => ServiceState.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> startUpgrade() =>
      client.json('POST', 'system/upgrade', {'confirm': true});

  Future<({String state, List<String> tail})> upgradeStatus() async {
    final result = await client.json('GET', 'system/upgrade-status');
    return (
      state: result['state']?.toString() ?? 'idle',
      tail: (result['tail'] as List? ?? const []).map((e) => '$e').toList(),
    );
  }

  Future<UpdateCheck> updates() async {
    final result = await client.json('GET', 'system/updates');
    return UpdateCheck(
      packages: (result['packages'] as List? ?? const [])
          .map((item) => '$item')
          .toList(),
      pinned: (result['pinned'] as num?)?.toInt() ?? 0,
    );
  }

  Future<TrafficSample> traffic() async {
    final result = await client.json('GET', 'system/traffic');
    return TrafficSample(
      device: result['device']?.toString() ?? '',
      rx: (result['rx'] as num?)?.toDouble() ?? 0,
      tx: (result['tx'] as num?)?.toDouble() ?? 0,
      at: (result['ts'] as num?)?.toDouble() ?? 0,
    );
  }

  Future<FirmwareInfo> firmware() async {
    final result = await client.json('GET', 'system/firmware');
    return FirmwareInfo(
      release: result['release']?.toString() ?? '',
      target: result['target']?.toString() ?? '',
      kernel: result['kernel']?.toString() ?? '',
      available: (result['available'] as List? ?? const [])
          .map((item) => '$item')
          .toList(),
    );
  }

  Future<void> networkSnapshot() =>
      client.json('POST', 'system/network-snapshot');

  Future<({List<({String name, DateTime modified})> backups, int window})>
  networkBackups() async {
    final result = await client.json('GET', 'system/network-backups');
    final rows = (result['backups'] as List? ?? const [])
        .whereType<Map>()
        .map(
          (row) => (
            name: row['name']?.toString() ?? '',
            modified: DateTime.fromMillisecondsSinceEpoch(
              ((row['modified'] as num?)?.toInt() ?? 0) * 1000,
            ),
          ),
        )
        .where((row) => row.name.isNotEmpty)
        .toList();
    return (backups: rows, window: (result['window'] as num?)?.toInt() ?? 120);
  }

  Future<void> networkRestore(String snapshot) =>
      client.json('POST', 'system/network-restore', {'snapshot': snapshot});

  Future<void> networkConfirm() =>
      client.json('POST', 'system/network-confirm');

  Future<ExecResult> exec(String command) async {
    final result = await client.json('POST', 'system/exec', {
      'command': command,
    });
    return ExecResult(
      output: result['output']?.toString() ?? '',
      code: (result['code'] as num?)?.toInt() ?? 0,
      truncated: result['truncated'] == true,
    );
  }

  Future<bool> serviceControl(String id, String op) async {
    final result = await client.json('POST', 'system/service-control', {
      'id': id,
      'op': op,
    });
    if (result['error'] != null) {
      throw ILinkApiException(result['error'].toString());
    }
    return result['running'] == true;
  }

  Future<List<String>> logs({String filter = 'all', int lines = 80}) async {
    final result = await client.json('POST', 'system/logs', {
      'filter': filter,
      'lines': lines,
    });
    return (result['lines'] as List? ?? const []).map((e) => '$e').toList();
  }

  Future<({bool sent, String output})> wol(
    String mac, {
    String iface = 'br-lan',
  }) async {
    final result = await client.json('POST', 'system/wol', {
      'mac': mac,
      'iface': iface,
    });
    if (result['error'] != null) {
      throw ILinkApiException(result['error'].toString());
    }
    return (
      sent: result['sent'] == true,
      output: result['output']?.toString() ?? '',
    );
  }

  Future<PortsOverview> ports() async =>
      PortsOverview.fromJson(await client.json('GET', 'system/ports'));

  Future<TunnelCertStatus> tunnelCert() async =>
      TunnelCertStatus.fromJson(await client.json('GET', 'system/tunnel-cert'));

  Future<List<ClientPolicy>> clientPolicies() async {
    final result = await client.json('GET', 'system/client-policies');
    return (result['policies'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => ClientPolicy.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<({List<ClientPolicy> policies, bool reloadRecommended})>
  setClientPolicy({
    required String ip,
    String mac = '',
    required String policy,
    int limitMbps = 0,
  }) async {
    final result = await client.json('POST', 'system/client-policy', {
      'ip': ip,
      'mac': mac,
      'policy': policy,
      'limitMbps': limitMbps,
    });
    if (result['error'] != null) {
      throw ILinkApiException(result['error'].toString());
    }
    return (
      policies: (result['policies'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ClientPolicy.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      reloadRecommended: result['reloadRecommended'] == true,
    );
  }
}

class AlistService {
  AlistService(this.client) : _fake = null;

  /// In-memory listing for widget tests.
  AlistService.fake(List<FileEntry> entries) : client = null, _fake = entries;

  final ILinkGatewayClient? client;
  final List<FileEntry>? _fake;

  Future<List<FileEntry>> list(String path) async {
    final fake = _fake;
    if (fake != null) return fake;
    final result = await client!.json('POST', 'alist/list', {'path': path});
    return (result['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => FileEntry.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> mkdir(String dir, String name) async {
    if (_fake != null) return;
    await client!.json('POST', 'alist/mkdir', {'dir': dir, 'name': name});
  }

  Future<void> rename(String path, String name) async {
    if (_fake != null) return;
    await client!.json('POST', 'alist/rename', {'path': path, 'name': name});
  }

  Future<void> remove(String dir, List<String> names) async {
    if (_fake != null) return;
    await client!.json('POST', 'alist/remove', {'dir': dir, 'names': names});
  }

  Future<int> upload(String dir, String name, String base64) async {
    if (_fake != null) return 0;
    final result = await client!.json('POST', 'alist/upload', {
      'dir': dir,
      'name': name,
      'base64': base64,
    });
    return (result['size'] as num?)?.toInt() ?? 0;
  }

  Future<Uint8List> download(String path) async {
    if (_fake != null) return Uint8List(0);
    final result = await client!.json('POST', 'alist/download', {'path': path});
    return base64Decode(result['base64'] as String);
  }
}

class FileService {
  FileService(this.client) : _fakeEntries = null;

  /// In-memory listing for widget tests; the gateway is not contacted.
  FileService.fake(List<FileEntry> entries)
    : client = null,
      _fakeEntries = entries;

  final ILinkGatewayClient? client;
  final List<FileEntry>? _fakeEntries;

  /// Reports whether the shared disk is mounted, without touching files.
  Future<StorageState> storage() async {
    if (_fakeEntries != null) {
      return const StorageState(mounted: true, root: '/mnt/data_sdb1');
    }
    return StorageState.fromJson(await client!.json('GET', 'files/storage'));
  }

  Future<List<FileEntry>> list(String path) async {
    final fake = _fakeEntries;
    if (fake != null) return fake;
    final result = await client!.json('POST', 'files/list', {'path': path});
    return (result['entries'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => FileEntry.fromJson(Map<String, dynamic>.from(item)))
        .toList();
  }

  Future<void> mkdir(String path, String name) async {
    if (_fakeEntries != null) return;
    await client!.json('POST', 'files/mkdir', {'path': path, 'name': name});
  }

  Future<void> rename(String path, String name) async {
    if (_fakeEntries != null) return;
    await client!.json('POST', 'files/rename', {'path': path, 'name': name});
  }

  Future<void> remove(String path) async {
    if (_fakeEntries != null) return;
    await client!.json('POST', 'files/remove', {'path': path});
  }

  Future<void> copy(String path, String destination, {String? name}) async {
    if (_fakeEntries != null) return;
    await client!.json('POST', 'files/copy', {
      'path': path,
      'destination': destination,
      // ignore: use_null_aware_elements
      if (name != null) 'name': name,
    });
  }

  Future<void> move(String path, String destination, {String? name}) async {
    if (_fakeEntries != null) return;
    await client!.json('POST', 'files/move', {
      'path': path,
      'destination': destination,
      // ignore: use_null_aware_elements
      if (name != null) 'name': name,
    });
  }

  Future<int> upload(
    String path,
    String name,
    String base64, {
    bool overwrite = false,
  }) async {
    if (_fakeEntries != null) return 0;
    final result = await client!.json('POST', 'files/upload', {
      'path': path,
      'name': name,
      'base64': base64,
      if (overwrite) 'overwrite': true,
    });
    return (result['size'] as num?)?.toInt() ?? 0;
  }

  Future<FilePreview> preview(String path) async {
    if (_fakeEntries != null) {
      return const FilePreview(kind: 'text', content: 'preview');
    }
    final result = await client!.json('POST', 'files/preview', {'path': path});
    return FilePreview.fromJson(result);
  }

  Future<Uint8List> download(String path) async {
    if (_fakeEntries != null) return Uint8List(0);
    final result = await client!.json('POST', 'files/download', {'path': path});
    return base64Decode(result['base64'] as String);
  }

  /// Streams a router file to [savePath] with no size cap.
  Future<void> downloadTo(
    String path,
    String savePath, {
    void Function(int received, int total)? onProgress,
  }) async {
    if (_fakeEntries != null) {
      // The fake never touches the network or the platform channel.
      File(savePath).writeAsBytesSync(List<int>.generate(64, (i) => i));
      return;
    }
    await client!.downloadFile(
      '/v1/files/stream',
      {'path': path},
      savePath,
      onProgress: onProgress,
    );
  }

  /// Streams a local file to the shared directory; no 32 MB ceiling.
  Future<void> uploadFrom(
    String dir,
    String name,
    String filePath, {
    bool overwrite = false,
    void Function(int sent, int total)? onProgress,
  }) async {
    if (_fakeEntries != null) return;
    await client!.uploadFile(
      dir,
      name,
      filePath,
      overwrite: overwrite,
      onProgress: onProgress,
    );
  }

  /// A ticketed mpv URL for the built-in video player.
  Future<({String url, bool verifyTls})> videoStream(String path) async {
    if (_fakeEntries != null) {
      throw UnsupportedError('视频预览在演示数据下不可用');
    }
    return client!.videoStreamUrl(path);
  }

  Future<DiskHealth> diskHealth() async {
    if (_fakeEntries != null) {
      final state = await storage();
      return DiskHealth(
        mounted: state.mounted,
        root: state.root,
        device: state.device,
        total: state.total,
        available: state.available,
      );
    }
    return DiskHealth.fromJson(await client!.json('GET', 'files/disk-health'));
  }

  Future<({bool ok, bool mounted, String message})> diskAction(
    String op,
  ) async {
    if (_fakeEntries != null) {
      return (ok: true, mounted: op != 'unmount', message: '操作已完成');
    }
    final res = await client!.json('POST', 'files/disk-action', {'op': op});
    if (res['error'] != null) {
      throw ILinkApiException(res['error'].toString());
    }
    return (
      ok: res['ok'] == true,
      mounted: res['mounted'] == true,
      message: res['message']?.toString() ?? '',
    );
  }
}
