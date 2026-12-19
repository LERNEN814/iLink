import 'package:luci_mobile/ilink/ilink_models.dart';

class ProxyNode {
  const ProxyNode({
    required this.name,
    required this.type,
    required this.alive,
    required this.delay,
  });

  final String name;
  final String type;
  final bool alive;
  final int delay;

  factory ProxyNode.fromJson(Map<String, dynamic> json) => ProxyNode(
    name: json['name']?.toString() ?? '',
    type: json['type']?.toString() ?? '',
    alive: json['alive'] == true,
    delay: (json['delay'] as num?)?.toInt() ?? 0,
  );
}

class ProxyGroup {
  const ProxyGroup({
    required this.name,
    required this.type,
    required this.now,
    required this.nodes,
  });

  final String name;
  final String type;
  final String now;
  final List<ProxyNode> nodes;

  factory ProxyGroup.fromJson(Map<String, dynamic> json) => ProxyGroup(
    name: json['name']?.toString() ?? '',
    type: json['type']?.toString() ?? '',
    now: json['now']?.toString() ?? '',
    nodes: (json['nodes'] as List? ?? const [])
        .whereType<Map>()
        .map((item) => ProxyNode.fromJson(Map<String, dynamic>.from(item)))
        .toList(),
  );
}

class ProxyConnection {
  const ProxyConnection({
    required this.id,
    required this.host,
    required this.chain,
    required this.rule,
    required this.upload,
    required this.download,
  });

  final String id;
  final String host;
  final List<String> chain;
  final String rule;
  final int upload;
  final int download;

  factory ProxyConnection.fromJson(Map<String, dynamic> json) {
    final metadata = json['metadata'] as Map? ?? const {};
    return ProxyConnection(
      id: json['id']?.toString() ?? '',
      host: [
        metadata['host']?.toString() ??
            metadata['destinationIP']?.toString() ??
            '',
        metadata['destinationPort']?.toString() ?? '',
      ].where((item) => item.isNotEmpty).join(':'),
      chain: (json['chains'] as List? ?? const [])
          .map((item) => '$item')
          .toList(),
      rule: '${json['rule'] ?? ''} ${json['rulePayload'] ?? ''}'.trim(),
      upload: (json['upload'] as num?)?.toInt() ?? 0,
      download: (json['download'] as num?)?.toInt() ?? 0,
    );
  }
}

class OpenClashData {
  const OpenClashData({
    required this.running,
    required this.version,
    required this.mode,
    required this.config,
    required this.mixedPort,
    required this.groups,
    required this.connections,
    this.connectionTotal = 0,
    required this.upload,
    required this.download,
    required this.uploadTotal,
    required this.downloadTotal,
    this.backend = '',
    this.coreType = '',
    this.runningCore = '',
    this.installedCores = const [],
  });

  final bool running;
  final String version;
  final String mode;
  final String config;
  final int mixedPort;
  final List<ProxyGroup> groups;
  final List<ProxyConnection> connections;

  /// Live connections reported by the kernel; the list loads on demand.
  final int connectionTotal;
  final int upload;
  final int download;
  final int uploadTotal;
  final int downloadTotal;
  final String backend;
  final String coreType;
  final String runningCore;
  final List<String> installedCores;

  String get configName => config.split('/').last;
  String get backendLabel =>
      backend.toLowerCase() == 'retuor' ? 'Retuor' : 'OpenClash';
  String get activeCore =>
      runningCore.isNotEmpty ? runningCore.toLowerCase() : coreType.toLowerCase();
  String get coreDisplayName => switch (activeCore) {
    'concord' => 'Concord',
    'mihomo' => 'Mihomo',
    _ => '',
  };
  String get coreVersionLabel {
    if (coreDisplayName.isEmpty) return version;
    if (version.isEmpty) return coreDisplayName;
    return '$coreDisplayName $version';
  }
  bool get supportsCoreSwitch =>
      backend.toLowerCase() == 'retuor' &&
      installedCores.contains('mihomo') &&
      installedCores.contains('concord');

  factory OpenClashData.fromJson(Map<String, dynamic> json) {
    // The gateway reports the live count in /status and the rows only in
    // /connections, so accept either shape here.
    final rawConnections = json['connections'];
    final rows = rawConnections is List ? rawConnections : const [];
    return OpenClashData(
      running: json['running'] == true,
      version: json['version']?.toString() ?? '',
      mode: json['mode']?.toString() ?? 'rule',
      config: json['config']?.toString() ?? '',
      mixedPort: (json['mixedPort'] as num?)?.toInt() ?? 0,
      connectionTotal: (rawConnections is num
          ? rawConnections.toInt()
          : rows.length),
      groups: (json['groups'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => ProxyGroup.fromJson(Map<String, dynamic>.from(item)))
          .toList(),
      connections: rows
          .whereType<Map>()
          .map(
            (item) => ProxyConnection.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      upload: (json['upload'] as num?)?.toInt() ?? 0,
      download: (json['download'] as num?)?.toInt() ?? 0,
      uploadTotal: (json['uploadTotal'] as num?)?.toInt() ?? 0,
      downloadTotal: (json['downloadTotal'] as num?)?.toInt() ?? 0,
      backend: json['backend']?.toString() ?? '',
      coreType: json['coreType']?.toString() ?? '',
      runningCore: json['runningCore']?.toString() ?? '',
      installedCores: (json['installedCores'] as List? ?? const [])
          .map((item) => '$item'.toLowerCase())
          .toList(),
    );
  }
}

class ServiceState {
  const ServiceState({
    required this.id,
    required this.label,
    required this.running,
  });

  final String id;
  final String label;
  final bool running;

  factory ServiceState.fromJson(Map<String, dynamic> json) => ServiceState(
    id: json['id']?.toString() ?? '',
    label: json['label']?.toString() ?? '',
    running: json['running'] == true,
  );
}

class DownloadJob {
  const DownloadJob({
    required this.id,
    required this.name,
    required this.kind,
    required this.progress,
    required this.state,
    required this.detail,
  });

  final String id;
  final String name;
  final String kind;
  final double progress;
  final String state;
  final String detail;

  factory DownloadJob.fromTorrent(Map<String, dynamic> json) {
    final speed = json['speed'] as num?;
    return DownloadJob(
      id: json['hash']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      kind: 'torrent',
      progress: (json['progress'] as num?)?.toDouble() ?? 0,
      state: json['state']?.toString() ?? '',
      detail: speed != null ? '${formatBytes(speed)}/s' : '',
    );
  }

  factory DownloadJob.fromVideo(Map<String, dynamic> json) {
    final tail = (json['tail'] as List? ?? const []).join(' ');
    return DownloadJob(
      id: json['id']?.toString() ?? '',
      name: json['url']?.toString() ?? '',
      kind: 'video',
      progress: (double.tryParse('${json['progress'] ?? ''}') ?? 0) / 100,
      state: json['status']?.toString() ?? '',
      detail: tail.length > 160 ? tail.substring(tail.length - 160) : tail,
    );
  }
}

class ConfigEntry {
  const ConfigEntry({
    required this.name,
    required this.active,
    required this.size,
    this.remaining,
    this.expire,
  });

  final String name;
  final bool active;
  final int size;
  final String? remaining;
  final String? expire;

  factory ConfigEntry.fromJson(Map<String, dynamic> json) => ConfigEntry(
    name: json['name']?.toString() ?? '',
    active: json['active'] == true,
    size: (json['size'] as num?)?.toInt() ?? 0,
    remaining: json['remaining']?.toString(),
    expire: json['expire']?.toString(),
  );
}

class SubscriptionUsage {
  const SubscriptionUsage({
    required this.used,
    required this.total,
    required this.expire,
  });

  final int used;
  final int total;
  final int expire;

  double? get percent => total > 0 ? (used / total).clamp(0, 1) : null;

  factory SubscriptionUsage.fromJson(Map<String, dynamic> json) =>
      SubscriptionUsage(
        used: (json['used'] as num?)?.toInt() ?? 0,
        total: (json['total'] as num?)?.toInt() ?? 0,
        expire: (json['expire'] as num?)?.toInt() ?? 0,
      );
}

class FastNetResult {
  const FastNetResult({required this.summary, required this.logs});

  final Map<String, dynamic> summary;
  final List<String> logs;

  bool get failed => summary['error'] != null;

  factory FastNetResult.fromJson(Map<String, dynamic> json) => FastNetResult(
    summary: Map<String, dynamic>.from(
      json['summary'] as Map? ?? const <String, dynamic>{},
    ),
    logs: (json['logs'] as List? ?? const []).map((item) => '$item').toList(),
  );
}

class FilePreview {
  const FilePreview({required this.kind, this.content, this.base64, this.mime});

  final String kind;
  final String? content;
  final String? base64;
  final String? mime;

  factory FilePreview.fromJson(Map<String, dynamic> json) => FilePreview(
    kind: json['kind']?.toString() ?? 'binary',
    content: json['content']?.toString(),
    base64: json['base64']?.toString(),
    mime: json['mime']?.toString(),
  );
}

class FileEntry {
  const FileEntry({
    required this.name,
    required this.path,
    required this.directory,
    required this.size,
    required this.modified,
  });

  final String name;
  final String path;
  final bool directory;
  final int size;
  final int modified;

  factory FileEntry.fromJson(Map<String, dynamic> json) => FileEntry(
    name: json['name']?.toString() ?? '',
    path: json['path']?.toString() ?? '',
    directory: json['directory'] == true,
    size: (json['size'] as num?)?.toInt() ?? 0,
    modified: (json['modified'] as num?)?.toInt() ?? 0,
  );
}

/// Orders proxy groups for the tab strip: `最终出口` first, then the two
/// everyday selectors, `GLOBAL` last, everything else in the gateway's order.
List<ProxyGroup> orderedProxyGroups(List<ProxyGroup> groups) {
  int rank(ProxyGroup group) {
    final name = group.name.toUpperCase();
    if (group.name.contains('最终出口')) return 0;
    if (group.name.contains('节点选择')) return 1;
    if (group.name.contains('自动选择')) return 2;
    if (name.contains('GLOBAL')) return 4;
    return 3;
  }

  final indexed = groups.indexed.toList()
    ..sort((a, b) {
      final byRank = rank(a.$2).compareTo(rank(b.$2));
      return byRank != 0 ? byRank : a.$1.compareTo(b.$1);
    });
  return [for (final entry in indexed) entry.$2];
}

/// Raw WAN counters; rates are derived from two samples.
class TrafficSample {
  const TrafficSample({
    required this.device,
    required this.rx,
    required this.tx,
    required this.at,
  });

  final String device;
  final double rx;
  final double tx;
  final double at;
}

class UpdateCheck {
  const UpdateCheck({required this.packages, required this.pinned});

  final List<String> packages;

  /// Packages the vendor pins with `hold`: opkg never upgrades them.
  final int pinned;
}

class FirmwareInfo {
  const FirmwareInfo({
    required this.release,
    required this.target,
    required this.kernel,
    required this.available,
  });

  final String release;
  final String target;
  final String kernel;
  final List<String> available;
}

class ExecResult {
  const ExecResult({
    required this.output,
    required this.code,
    this.truncated = false,
  });

  final String output;
  final int code;

  /// The gateway keeps at most 64 KB of output.
  final bool truncated;
}

/// Exit address and reputation, mirroring FlClash's `IpQuality` model.
class IpQuality {
  const IpQuality({
    required this.ip,
    required this.type,
    required this.country,
    required this.city,
    required this.organization,
    required this.asn,
    required this.isProxy,
    required this.isVpn,
    required this.isTor,
    required this.isAbuser,
    required this.source,
  });

  factory IpQuality.fromJson(Map<String, dynamic> json) => IpQuality(
    ip: json['ip']?.toString() ?? '',
    type: json['type']?.toString() ?? 'residential',
    country: json['country']?.toString() ?? '',
    city: json['city']?.toString() ?? '',
    organization: json['organization']?.toString() ?? '',
    asn: (json['asn'] as num?)?.toInt(),
    isProxy: json['isProxy'] == true,
    isVpn: json['isVpn'] == true,
    isTor: json['isTor'] == true,
    isAbuser: json['isAbuser'] == true,
    source: json['source']?.toString() ?? '',
  );

  final String ip;

  /// residential, mobile, business or hosting.
  final String type;
  final String country;
  final String city;
  final String organization;
  final int? asn;
  final bool isProxy;
  final bool isVpn;
  final bool isTor;
  final bool isAbuser;
  final String source;

  /// FlClash's rule: Tor or abuse reports make an address risky, hosting is
  /// only acceptable, everything else counts as clean.
  String get level => isTor || isAbuser
      ? 'risky'
      : type == 'hosting'
      ? 'normal'
      : 'good';

  String get typeLabel => switch (type) {
    'mobile' => '移动网络',
    'business' => '商业宽带',
    'hosting' => '机房 IP',
    _ => '原生家宽',
  };

  String get levelLabel => switch (level) {
    'risky' => '风险',
    'normal' => '一般',
    _ => '良好',
  };

  /// iLink's own 0-100 reading of the same facts; FlClash only shows a level.
  int get score {
    var value = switch (type) {
      'residential' => 90,
      'mobile' => 85,
      'business' => 75,
      _ => 45,
    };
    if (isProxy) value -= 10;
    if (isVpn) value -= 10;
    if (isTor) value -= 30;
    if (isAbuser) value -= 20;
    return value.clamp(0, 100);
  }

  List<String> get flags => [
    if (isProxy) '代理标记',
    if (isVpn) 'VPN 标记',
    if (isTor) 'Tor 出口',
    if (isAbuser) '滥用记录',
  ];
}

/// Whether the shared disk is actually mounted. A detached USB disk leaves the
/// bare mount point on the router's flash, so listing it would show leftovers.
class StorageState {
  const StorageState({
    required this.mounted,
    required this.root,
    this.device = '',
    this.total = 0,
    this.available = 0,
  });

  factory StorageState.fromJson(Map<String, dynamic> json) => StorageState(
    mounted: json['mounted'] == true,
    root: json['root']?.toString() ?? '',
    device: json['device']?.toString() ?? '',
    total: (json['total'] as num?)?.toInt() ?? 0,
    available: (json['available'] as num?)?.toInt() ?? 0,
  );

  final bool mounted;
  final String root;
  final String device;
  final int total;
  final int available;
}

class ClientPolicy {
  const ClientPolicy({
    required this.ip,
    this.mac = '',
    required this.policy,
    this.limitMbps = 0,
  });

  factory ClientPolicy.fromJson(Map<String, dynamic> json) => ClientPolicy(
    ip: json['ip']?.toString() ?? '',
    mac: json['mac']?.toString() ?? '',
    policy: json['policy']?.toString() ?? 'default',
    limitMbps: (json['limitMbps'] as num?)?.toInt() ?? 0,
  );

  final String ip;
  final String mac;
  final String policy;
  final int limitMbps;

  String get policyLabel => switch (policy) {
    'direct' => '强制直连',
    'proxy' => '强制代理',
    'block' => '已断网',
    _ => '默认',
  };

  String get badgeText {
    final parts = <String>[
      if (policy != 'default') policyLabel,
      if (limitMbps > 0 && policy != 'block') '限速 ${limitMbps}M',
    ];
    return parts.join(' · ');
  }
}

class OpenClashRule {
  const OpenClashRule({
    required this.target,
    required this.kind,
    required this.action,
    this.group,
  });

  factory OpenClashRule.fromJson(Map<String, dynamic> json) => OpenClashRule(
    target: json['target']?.toString() ?? '',
    kind: json['kind']?.toString() ?? 'domain',
    action: json['action']?.toString() ?? 'direct',
    group: json['group']?.toString(),
  );

  final String target;
  final String kind;
  final String action;
  final String? group;

  String get actionLabel => switch (action) {
    'direct' => '直连',
    'reject' => '阻断',
    _ => group?.isNotEmpty == true ? group! : '走代理',
  };
}

class FailoverResult {
  const FailoverResult({
    required this.checked,
    required this.switched,
    required this.group,
    this.current = '',
    this.from = '',
    this.to = '',
    this.delay = 0,
    this.message,
  });

  factory FailoverResult.fromJson(Map<String, dynamic> json) => FailoverResult(
    checked: json['checked'] == true,
    switched: json['switched'] == true,
    group: json['group']?.toString() ?? '',
    current: json['current']?.toString() ?? '',
    from: json['from']?.toString() ?? '',
    to: json['to']?.toString() ?? '',
    delay: (json['delay'] as num?)?.toInt() ?? 0,
    message: json['message']?.toString(),
  );

  final bool checked;
  final bool switched;
  final String group;
  final String current;
  final String from;
  final String to;
  final int delay;
  final String? message;
}

class WatchdogStatus {
  const WatchdogStatus({
    required this.enabled,
    required this.group,
    required this.history,
  });

  factory WatchdogStatus.fromJson(Map<String, dynamic> json) => WatchdogStatus(
    enabled: json['enabled'] == true,
    group: json['group']?.toString() ?? '🎯 最终出口',
    history: (json['history'] as List? ?? const []).map((e) => '$e').toList(),
  );

  final bool enabled;
  final String group;
  final List<String> history;
}

class DiskHealth {
  const DiskHealth({
    required this.mounted,
    required this.root,
    this.device = '',
    this.blockDevice = '',
    this.fsType = '',
    this.readOnly = false,
    this.model = '',
    this.rotational,
    this.capacityBytes = 0,
    this.total = 0,
    this.available = 0,
    this.reads = 0,
    this.writes = 0,
    this.bytesRead = 0,
    this.bytesWritten = 0,
    this.smartSupported = false,
    this.health = 'UNSUPPORTED',
    this.temperature,
    this.powerOnHours,
    this.smartNote,
  });

  factory DiskHealth.fromJson(Map<String, dynamic> json) {
    final io = json['io'] as Map? ?? const {};
    return DiskHealth(
      mounted: json['mounted'] == true,
      root: json['root']?.toString() ?? '/mnt/data_sdb1',
      device: json['device']?.toString() ?? '',
      blockDevice: json['blockDevice']?.toString() ?? '',
      fsType: json['fsType']?.toString() ?? '',
      readOnly: json['readOnly'] == true,
      model: json['model']?.toString() ?? '',
      rotational: json['rotational'] as bool?,
      capacityBytes: (json['capacityBytes'] as num?)?.toInt() ?? 0,
      total: (json['total'] as num?)?.toInt() ?? 0,
      available: (json['available'] as num?)?.toInt() ?? 0,
      reads: (io['reads'] as num?)?.toInt() ?? 0,
      writes: (io['writes'] as num?)?.toInt() ?? 0,
      bytesRead: (io['bytesRead'] as num?)?.toInt() ?? 0,
      bytesWritten: (io['bytesWritten'] as num?)?.toInt() ?? 0,
      smartSupported: json['smartSupported'] == true,
      health: json['health']?.toString() ?? 'UNSUPPORTED',
      temperature: (json['temperature'] as num?)?.toInt(),
      powerOnHours: (json['powerOnHours'] as num?)?.toInt(),
      smartNote: json['smartNote']?.toString(),
    );
  }

  final bool mounted;
  final String root;
  final String device;
  final String blockDevice;
  final String fsType;
  final bool readOnly;
  final String model;
  final bool? rotational;
  final int capacityBytes;
  final int total;
  final int available;
  final int reads;
  final int writes;
  final int bytesRead;
  final int bytesWritten;
  final bool smartSupported;
  final String health;
  final int? temperature;
  final int? powerOnHours;
  final String? smartNote;
}

class PortRedirect {
  const PortRedirect({
    required this.name,
    required this.proto,
    this.srcPort = '',
    this.destIp = '',
    this.destPort = '',
    this.enabled = true,
  });

  factory PortRedirect.fromJson(Map<String, dynamic> json) => PortRedirect(
    name: json['name']?.toString() ?? '',
    proto: json['proto']?.toString() ?? 'tcp+udp',
    srcPort: json['srcPort']?.toString() ?? '',
    destIp: json['destIp']?.toString() ?? '',
    destPort: json['destPort']?.toString() ?? '',
    enabled: json['enabled'] != false,
  );

  final String name;
  final String proto;
  final String srcPort;
  final String destIp;
  final String destPort;
  final bool enabled;
}

class UpnpLease {
  const UpnpLease({
    required this.proto,
    required this.extPort,
    required this.destIp,
    required this.intPort,
    this.desc = '',
  });

  factory UpnpLease.fromJson(Map<String, dynamic> json) => UpnpLease(
    proto: json['proto']?.toString() ?? '',
    extPort: json['extPort']?.toString() ?? '',
    destIp: json['destIp']?.toString() ?? '',
    intPort: json['intPort']?.toString() ?? '',
    desc: json['desc']?.toString() ?? '',
  );

  final String proto;
  final String extPort;
  final String destIp;
  final String intPort;
  final String desc;
}

class PortsOverview {
  const PortsOverview({required this.redirects, required this.upnp});

  factory PortsOverview.fromJson(Map<String, dynamic> json) => PortsOverview(
    redirects: (json['redirects'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => PortRedirect.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
    upnp: (json['upnp'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => UpnpLease.fromJson(Map<String, dynamic>.from(e)))
        .toList(),
  );

  final List<PortRedirect> redirects;
  final List<UpnpLease> upnp;
}

class TunnelCertStatus {
  const TunnelCertStatus({
    required this.ddnstoRunning,
    required this.ddnstoEnabled,
    this.ddnstoAddress = '',
    this.ddnstoRouterId = '',
    this.certSubject = '',
    this.certNotBefore = '',
    this.certNotAfter = '',
    this.certDaysRemaining,
    this.certFingerprint = '',
    this.certLanUrl = '',
  });

  factory TunnelCertStatus.fromJson(Map<String, dynamic> json) {
    final d = json['ddnsto'] as Map? ?? const {};
    final c = json['cert'] as Map? ?? const {};
    return TunnelCertStatus(
      ddnstoRunning: d['running'] == true,
      ddnstoEnabled: d['enabled'] == true,
      ddnstoAddress: d['address']?.toString() ?? '',
      ddnstoRouterId: d['routerId']?.toString() ?? '',
      certSubject: c['subject']?.toString() ?? '',
      certNotBefore: c['notBefore']?.toString() ?? '',
      certNotAfter: c['notAfter']?.toString() ?? '',
      certDaysRemaining: (c['daysRemaining'] as num?)?.toInt(),
      certFingerprint: c['fingerprint']?.toString() ?? '',
      certLanUrl: c['lanUrl']?.toString() ?? '',
    );
  }

  final bool ddnstoRunning;
  final bool ddnstoEnabled;
  final String ddnstoAddress;
  final String ddnstoRouterId;
  final String certSubject;
  final String certNotBefore;
  final String certNotAfter;
  final int? certDaysRemaining;
  final String certFingerprint;
  final String certLanUrl;
}
