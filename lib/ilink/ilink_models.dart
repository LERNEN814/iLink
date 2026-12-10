enum ConnectionType { wired, wireless, unknown }

class Client {
  const Client({
    required this.ipAddress,
    required this.macAddress,
    required this.hostname,
    this.vendor,
    this.connectionType = ConnectionType.unknown,
    this.ipv6Addresses,
    this.isOnline,
  });

  final String ipAddress;
  final String macAddress;
  final String hostname;
  final String? vendor;
  final ConnectionType connectionType;
  final List<String>? ipv6Addresses;
  final bool? isOnline;

  static ConnectionType _determineConnectionType(Map<String, dynamic> lease) {
    if (lease['signal'] != null || lease['noise'] != null) {
      return ConnectionType.wireless;
    }
    if (lease['port'] != null ||
        lease['ifname']?.toString().startsWith('eth') == true) {
      return ConnectionType.wired;
    }
    final hostname = (lease['hostname'] ?? '').toString().toLowerCase();
    if (hostname.contains('android') ||
        hostname.contains('iphone') ||
        hostname.contains('ipad') ||
        hostname.contains('wireless') ||
        hostname.contains('wifi')) {
      return ConnectionType.wireless;
    }
    return ConnectionType.unknown;
  }

  factory Client.fromLease(Map<String, dynamic> lease) {
    List<String>? ipv6Addresses;
    final rawV6 = lease['ipv6addrs'] ?? lease['ipv6addr'];
    if (rawV6 is List) {
      ipv6Addresses = rawV6
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList();
    } else if (rawV6 is String && rawV6.isNotEmpty) {
      ipv6Addresses = rawV6
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
    return Client(
      ipAddress: lease['ipaddr']?.toString() ?? 'N/A',
      macAddress: lease['macaddr']?.toString() ?? 'N/A',
      hostname:
          lease['hostname']?.toString() ?? lease['name']?.toString() ?? '未知设备',
      vendor: lease['vendor']?.toString(),
      connectionType: _determineConnectionType(lease),
      ipv6Addresses: ipv6Addresses,
      isOnline: lease['online'] is bool ? lease['online'] as bool : null,
    );
  }

  String get connectionLabel {
    if (isOnline == false) return '离线';
    return switch (connectionType) {
      ConnectionType.wireless => 'Wi-Fi',
      ConnectionType.wired => '有线',
      ConnectionType.unknown => '在线',
    };
  }
}

class NetworkInterface {
  const NetworkInterface({
    required this.name,
    required this.isUp,
    required this.protocol,
    required this.uptime,
    required this.device,
    this.ipAddress,
    this.netmask,
    this.gateway,
    required this.dnsServers,
    required this.stats,
    this.ipv6Addresses,
  });

  final String name;
  final bool isUp;
  final String protocol;
  final int uptime;
  final String device;
  final String? ipAddress;
  final String? netmask;
  final String? gateway;
  final List<String> dnsServers;
  final Map<String, dynamic> stats;
  final List<String>? ipv6Addresses;

  factory NetworkInterface.fromJson(Map<String, dynamic> json) {
    final ipv4List = json['ipv4-address'];
    Map<String, dynamic>? ipv4;
    if (ipv4List is List && ipv4List.isNotEmpty && ipv4List.first is Map) {
      ipv4 = Map<String, dynamic>.from(ipv4List.first as Map);
    }

    final routeList = json['route'];
    Map<String, dynamic>? route;
    if (routeList is List && routeList.isNotEmpty && routeList.first is Map) {
      route = Map<String, dynamic>.from(routeList.first as Map);
    }

    String? gatewayIp;
    final nexthop = route?['nexthop']?.toString();
    if (nexthop != null && nexthop.isNotEmpty && nexthop != '0.0.0.0') {
      gatewayIp = nexthop;
    }

    final dnsList = json['dns-server'];
    final dnsServers = dnsList is List
        ? dnsList.map((e) => e.toString()).toList()
        : const <String>[];

    final statsMap = json['stats'];
    final stats = statsMap is Map
        ? Map<String, dynamic>.from(statsMap)
        : const <String, dynamic>{};

    final ipv6List = json['ipv6-address'];
    List<String>? ipv6Addresses;
    if (ipv6List is List && ipv6List.isNotEmpty) {
      ipv6Addresses = ipv6List
          .whereType<Map>()
          .map((e) => e['address']?.toString())
          .whereType<String>()
          .where((e) => e.isNotEmpty)
          .toList();
    }

    return NetworkInterface(
      name: json['interface']?.toString() ?? '未知',
      isUp: json['up'] == true,
      protocol: json['proto']?.toString() ?? 'N/A',
      uptime: (json['uptime'] as num?)?.toInt() ?? 0,
      device:
          json['device']?.toString() ?? json['l3_device']?.toString() ?? 'N/A',
      ipAddress: ipv4?['address']?.toString(),
      netmask: ipv4?['mask']?.toString(),
      gateway: gatewayIp,
      dnsServers: dnsServers,
      stats: stats,
      ipv6Addresses: ipv6Addresses,
    );
  }
}

class ILinkProfile {
  const ILinkProfile({
    required this.remoteUrl,
    required this.token,
    this.lanUrl = '',
    this.certificateSha256 = '',
  });

  final String remoteUrl;
  final String token;
  final String lanUrl;
  final String certificateSha256;

  Map<String, dynamic> toJson() => {
    'remoteUrl': remoteUrl,
    'token': token,
    'lanUrl': lanUrl,
    'certificateSha256': certificateSha256,
  };

  factory ILinkProfile.fromJson(Map<String, dynamic> json) => ILinkProfile(
    remoteUrl: json['remoteUrl'] as String? ?? '',
    token: json['token'] as String? ?? '',
    lanUrl: json['lanUrl'] as String? ?? '',
    certificateSha256: json['certificateSha256'] as String? ?? '',
  );
}

class ILinkData {
  const ILinkData({
    required this.status,
    required this.clients,
    required this.interfaces,
    required this.transport,
    required this.fetchedAt,
    this.services = const [],
  });

  final Map<String, dynamic> status;
  final List<Client> clients;
  final List<NetworkInterface> interfaces;
  final String transport;
  final DateTime fetchedAt;
  final List<Map<String, dynamic>> services;

  String get hostname => status['hostname']?.toString() ?? 'iStoreOS';
  String get model => status['model']?.toString() ?? 'OpenWrt';
  String get release => status['release']?.toString() ?? '';
  String get kernel => status['kernel']?.toString() ?? '';
  int get uptime => (status['uptime'] as num?)?.toInt() ?? 0;
  List<double> get load => (status['load'] as List? ?? const [])
      .map((value) => (value as num).toDouble())
      .toList();
  Map<String, dynamic> get memory =>
      status['memory'] as Map<String, dynamic>? ?? const {};

  double get memoryUsage {
    final total = (memory['total'] as num?)?.toDouble() ?? 0;
    final available = (memory['available'] as num?)?.toDouble() ?? 0;
    return total <= 0 ? 0 : ((total - available) / total).clamp(0, 1);
  }

  int get onlineInterfaces => interfaces.where((item) => item.isUp).length;
}

String formatUptime(int seconds) {
  final duration = Duration(seconds: seconds);
  final days = duration.inDays;
  final hours = duration.inHours.remainder(24);
  final minutes = duration.inMinutes.remainder(60);
  if (days > 0) return '$days 天 $hours 小时';
  if (hours > 0) return '$hours 小时 $minutes 分钟';
  return '$minutes 分钟';
}

String formatBytes(num? value) {
  if (value == null) return '—';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = value.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  return '${size.toStringAsFixed(size >= 100 || unit == 0 ? 0 : 1)} ${units[unit]}';
}
