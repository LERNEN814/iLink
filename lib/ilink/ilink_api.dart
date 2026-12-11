import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';

class ILinkApiException implements Exception {
  const ILinkApiException(this.message, [this.statusCode]);

  final String message;
  final int? statusCode;
  bool get isAuthentication => statusCode == 401 || statusCode == 403;

  @override
  String toString() => message;
}

typedef _Endpoint = ({String url, String transport});

class ILinkGatewayClient {
  static const _dashboardPath = '/v1/dashboard';
  static const _statusPath = '/v1/status';
  static const _clientsPath = '/v1/clients';
  static const _networkPath = '/v1/network';

  static const _lanConnectTimeout = Duration(milliseconds: 1800);
  static const _remoteConnectTimeout = Duration(seconds: 8);
  static const _lanCooldown = Duration(seconds: 60);

  static const _nonIdempotentRoutes = <String>{
    'v1/files/mkdir',
    'v1/files/rename',
    'v1/files/remove',
    'v1/files/copy',
    'v1/files/move',
    'v1/files/upload',
    'v1/files/upload-raw',
    'v1/alist/mkdir',
    'v1/alist/rename',
    'v1/alist/remove',
    'v1/alist/upload',
    'v1/downloader/submit',
    'v1/downloader/remove',
    'v1/openclash/service',
    'v1/openclash/switch-config',
    'v1/system/exec',
    'v1/system/upgrade',
    'v1/system/network-restore',
  };

  ILinkProfile? _profile;
  String _lastTransport = 'DDNSTO';
  DateTime? _lanDeadUntil;

  final Map<String, Dio> _pool = {};

  String get lastTransport => _lastTransport;

  void configure(ILinkProfile profile) {
    final prev = _profile;
    _profile = profile;
    if (prev == null ||
        prev.lanUrl != profile.lanUrl ||
        prev.remoteUrl != profile.remoteUrl ||
        prev.token != profile.token ||
        prev.certificateSha256 != profile.certificateSha256) {
      _closePool();
      _lanDeadUntil = null;
    }
  }

  void clear() {
    _profile = null;
    _lanDeadUntil = null;
    _lastTransport = 'DDNSTO';
    _closePool();
  }

  void resetTransportPreference() {
    _lanDeadUntil = null;
  }

  void dispose() => _closePool();

  void _closePool() {
    for (final dio in _pool.values) {
      dio.close(force: false);
    }
    _pool.clear();
  }

  static String? validateBaseUrl(String value, {required bool remote}) {
    final input = value.trim();
    if (input.isEmpty) return remote ? '请填写 DDNSTO 地址' : null;
    final uri = Uri.tryParse(input);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.userInfo.isNotEmpty ||
        (uri.path.isNotEmpty && uri.path != '/')) {
      return '请输入不带路径的有效 HTTPS 地址';
    }
    return null;
  }

  static String normalizeFingerprint(String value) =>
      value.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();

  static String? validateConfiguration(ILinkProfile profile) {
    final hasLan = profile.lanUrl.trim().isNotEmpty;
    final hasRemote = profile.remoteUrl.trim().isNotEmpty;
    if (!hasLan && !hasRemote) return '请至少填写 DDNSTO 地址或局域网地址';
    final lanError = validateBaseUrl(profile.lanUrl, remote: false);
    if (lanError != null) return '局域网地址：$lanError';
    final remoteError = validateBaseUrl(profile.remoteUrl, remote: false);
    if (remoteError != null) return remoteError;
    if (!RegExp(r'^[0-9A-Fa-f]{64}$').hasMatch(profile.token.trim())) {
      return '设备凭据应为 64 位十六进制 token';
    }
    if (profile.lanUrl.isNotEmpty) {
      final fingerprint = normalizeFingerprint(profile.certificateSha256);
      if (!RegExp(r'^[0-9A-F]{64}$').hasMatch(fingerprint)) {
        return '使用局域网 HTTPS 时需要 64 位证书 SHA-256 指纹';
      }
    }
    return null;
  }

  Dio _dioFor(_Endpoint endpoint, ILinkProfile profile) {
    final fingerprint = endpoint.transport == 'LAN'
        ? normalizeFingerprint(profile.certificateSha256)
        : '';
    final key = '${endpoint.url}|${profile.token.trim()}|$fingerprint';
    final existing = _pool[key];
    if (existing != null) return existing;

    final dio = Dio(
      BaseOptions(
        baseUrl: endpoint.url,
        connectTimeout: endpoint.transport == 'LAN'
            ? _lanConnectTimeout
            : _remoteConnectTimeout,
        receiveTimeout: const Duration(seconds: 15),
        sendTimeout: const Duration(seconds: 10),
        responseType: ResponseType.json,
        followRedirects: false,
        headers: {'Authorization': 'Bearer ${profile.token.trim()}'},
        validateStatus: (_) => true,
      ),
    );
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()
          ..idleTimeout = const Duration(seconds: 30)
          ..maxConnectionsPerHost = 6;
        if (fingerprint.isNotEmpty) {
          client.badCertificateCallback = (cert, host, port) {
            final now = DateTime.now();
            final actual = sha256.convert(cert.der).toString().toUpperCase();
            return fingerprint == actual &&
                now.isAfter(cert.startValidity) &&
                now.isBefore(cert.endValidity);
          };
        }
        return client;
      },
    );
    _pool[key] = dio;
    return dio;
  }

  List<_Endpoint> _endpoints(ILinkProfile profile) {
    final lan = profile.lanUrl.trim();
    final remote = profile.remoteUrl.trim();
    final lanCoolingDown =
        _lanDeadUntil != null && DateTime.now().isBefore(_lanDeadUntil!);
    final endpoints = <_Endpoint>[];
    if (lan.isNotEmpty && !lanCoolingDown) {
      endpoints.add((url: lan, transport: 'LAN'));
    }
    if (remote.isNotEmpty) {
      endpoints.add((url: remote, transport: 'DDNSTO'));
    }
    if (lan.isNotEmpty && lanCoolingDown) {
      endpoints.add((url: lan, transport: 'LAN'));
    }
    return endpoints;
  }

  bool _isConnectionFailure(DioException error) {
    if (error.response != null) return false;
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.connectionError ||
      DioExceptionType.unknown => true,
      DioExceptionType.sendTimeout || DioExceptionType.receiveTimeout => false,
      _ => false,
    };
  }

  Future<T> _runAcrossEndpoints<T>(
    ILinkProfile profile,
    Future<T> Function(Dio dio, _Endpoint endpoint) action, {
    bool allowRetryAfterConnect = true,
    String failure = '无法连接网关，请检查 DDNSTO、地址和证书指纹',
  }) async {
    final validation = validateConfiguration(profile);
    if (validation != null) throw ILinkApiException(validation);
    final endpoints = _endpoints(profile);
    Object? lastError;

    for (var i = 0; i < endpoints.length; i++) {
      final endpoint = endpoints[i];
      final isLast = i == endpoints.length - 1;
      final dio = _dioFor(endpoint, profile);
      try {
        final result = await action(dio, endpoint);
        if (endpoint.transport == 'LAN') {
          _lanDeadUntil = null;
        }
        _lastTransport = endpoint.transport;
        return result;
      } on ILinkApiException {
        // Server responded with an HTTP/protocol error (401/404/429/503 etc.):
        // never replay or fail over to another endpoint.
        rethrow;
      } on DioException catch (error) {
        final code = error.response?.statusCode;
        if (code == 401 || code == 403) {
          throw ILinkApiException('设备凭据无效或已被撤销', code);
        }
        if (endpoint.transport == 'LAN' && _isConnectionFailure(error)) {
          _lanDeadUntil = DateTime.now().add(_lanCooldown);
        }
        lastError = ILinkApiException(_dioMessage(error), code);
        final canFailover =
            !isLast &&
            (_isConnectionFailure(error) ||
                (allowRetryAfterConnect &&
                    (error.type == DioExceptionType.receiveTimeout ||
                        error.type == DioExceptionType.sendTimeout)));
        if (!canFailover) {
          throw lastError;
        }
      } on HandshakeException {
        if (endpoint.transport == 'LAN') {
          _lanDeadUntil = DateTime.now().add(_lanCooldown);
        }
        lastError = const ILinkApiException('证书校验失败，请核对 LAN 证书 SHA-256 指纹');
        if (isLast) throw lastError;
      } on SocketException catch (error) {
        if (endpoint.transport == 'LAN') {
          _lanDeadUntil = DateTime.now().add(_lanCooldown);
        }
        lastError = ILinkApiException('网络连接失败：${error.message}');
        if (isLast) throw lastError;
      }
    }

    if (lastError is ILinkApiException) throw lastError;
    throw ILinkApiException(failure);
  }

  Future<Map<String, dynamic>> _parse(Response<dynamic> response) async {
    final code = response.statusCode ?? 0;
    if (code == 401 || code == 403) {
      throw ILinkApiException('设备凭据无效或已被撤销', code);
    }
    if (code == 429) {
      throw const ILinkApiException('请求过于频繁，请稍后重试', 429);
    }
    if (code != 200) {
      throw ILinkApiException('网关返回错误（$code）', code);
    }
    final body = response.data;
    Map<String, dynamic> map;
    if (body is Map<String, dynamic>) {
      map = body;
    } else if (body is Map) {
      map = Map<String, dynamic>.from(body);
    } else if (body is String) {
      try {
        final decoded = jsonDecode(body);
        if (decoded is! Map) {
          throw const ILinkApiException('网关返回了无效数据格式');
        }
        map = Map<String, dynamic>.from(decoded);
      } on FormatException {
        throw const ILinkApiException('网关响应解析失败，请检查 DDNSTO 状态');
      }
    } else {
      throw const ILinkApiException('网关协议不兼容，请升级路由器端组件');
    }
    if (map['apiVersion'] != 1 || map['data'] is! Map) {
      throw const ILinkApiException('网关协议不兼容，请升级路由器端组件');
    }
    return Map<String, dynamic>.from(map['data'] as Map);
  }

  Future<Map<String, dynamic>> _get(Dio dio, String path) async =>
      _parse(await dio.get<dynamic>(path));

  Future<Map<String, dynamic>> json(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    var route = path.trim().replaceFirst(RegExp(r'^/+'), '');
    if (!route.startsWith('v1/')) route = 'v1/$route';
    if (route.contains('..') ||
        route.contains(RegExp(r'[?#\\]')) ||
        !RegExp(r'^v1/[a-z0-9/-]+$').hasMatch(route)) {
      throw const ILinkApiException('无效网关路径');
    }
    final profile = _profile;
    if (profile == null) throw const ILinkApiException('尚未配置连接');
    final isSafeRetry =
        method.toUpperCase() == 'GET' && !_nonIdempotentRoutes.contains(route);
    return _runAcrossEndpoints(
      profile,
      (dio, _) async => _parse(
        await dio.request<dynamic>(
          '/$route',
          data: body,
          options: Options(
            method: method,
            receiveTimeout: route == 'v1/files/download'
                ? const Duration(minutes: 5)
                : route.startsWith('v1/fastnet/')
                ? const Duration(minutes: 3)
                : route == 'v1/system/updates'
                ? const Duration(seconds: 60)
                : route == 'v1/openclash/ipcheck' ||
                      route == 'v1/openclash/group-delay' ||
                      route == 'v1/openclash/import-config' ||
                      route == 'v1/openclash/failover' ||
                      route == 'v1/files/disk-health' ||
                      route == 'v1/files/disk-action' ||
                      route == 'v1/system/service-control' ||
                      route == 'v1/system/exec'
                ? const Duration(seconds: 35)
                : const Duration(seconds: 15),
          ),
        ),
      ),
      allowRetryAfterConnect: isSafeRetry,
    );
  }

  /// Play URL for the built-in mpv player using a short-lived path ticket.
  /// Both LAN (:8443) and DDNSTO (:8089) now proxy through `uhttpd -F` to
  /// `ilinkd.lua`, preserving HTTP Range headers for seeking.
  Future<({String url, bool verifyTls})> videoStreamUrl(String path) async {
    final profile = _profile;
    if (profile == null) throw const ILinkApiException('尚未配置连接');
    return _runAcrossEndpoints(profile, (dio, endpoint) async {
      final response = await dio.request<dynamic>(
        '/v1/files/stream-ticket',
        data: {'path': path},
        options: Options(method: 'POST'),
      );
      final data = await _parse(response);
      final ticket = data['ticket']?.toString() ?? '';
      if (ticket.isEmpty) throw const ILinkApiException('无法创建流媒体凭据');
      final base = Uri.parse(endpoint.url);
      final prefix = base.path.endsWith('/')
          ? base.path.substring(0, base.path.length - 1)
          : base.path;
      final target = base.replace(
        path: '$prefix/v1/files/stream',
        queryParameters: {'ticket': ticket},
      );
      return (url: target.toString(), verifyTls: endpoint.transport != 'LAN');
    }, failure: '无法创建流媒体凭据');
  }

  /// Streams a raw gateway file to disk; no size cap.
  Future<void> downloadFile(
    String route,
    Map<String, String> query,
    String savePath, {
    void Function(int received, int total)? onProgress,
  }) async {
    final profile = _profile;
    if (profile == null) throw const ILinkApiException('尚未配置连接');
    await _runAcrossEndpoints<void>(
      profile,
      (dio, _) async {
        final response = await dio.get<ResponseBody>(
          route,
          queryParameters: query,
          options: Options(
            responseType: ResponseType.stream,
            receiveTimeout: const Duration(minutes: 30),
          ),
        );
        final code = response.statusCode ?? 0;
        if (code == 401 || code == 403) {
          throw ILinkApiException('设备凭据无效或已被撤销', code);
        }
        if (code != 200 && code != 206) {
          throw ILinkApiException('下载失败（HTTP $code）', code);
        }
        final total =
            int.tryParse(
              response.headers.value(HttpHeaders.contentLengthHeader) ?? '',
            ) ??
            0;
        final sink = File(savePath).openWrite();
        var received = 0;
        try {
          await for (final chunk in response.data!.stream) {
            received += chunk.length;
            sink.add(chunk);
            if (onProgress != null && total > 0) onProgress(received, total);
          }
        } finally {
          await sink.close();
        }
      },
      allowRetryAfterConnect: false,
      failure: '下载失败',
    );
  }

  /// Streams a local file to the gateway as a raw request body.
  Future<Map<String, dynamic>> uploadFile(
    String path,
    String name,
    String filePath, {
    bool overwrite = false,
    void Function(int sent, int total)? onProgress,
  }) async {
    final profile = _profile;
    if (profile == null) throw const ILinkApiException('尚未配置连接');
    final file = File(filePath);
    final total = await file.length();
    return _runAcrossEndpoints(
      profile,
      (dio, _) async {
        final response = await dio.post<dynamic>(
          '/v1/files/upload-raw',
          queryParameters: {
            'path': path,
            'name': name,
            if (overwrite) 'overwrite': '1',
          },
          data: file.openRead(),
          options: Options(
            headers: {HttpHeaders.contentLengthHeader: total},
            sendTimeout: const Duration(minutes: 30),
            receiveTimeout: const Duration(minutes: 30),
          ),
          onSendProgress: onProgress,
        );
        return _parse(response);
      },
      allowRetryAfterConnect: false,
      failure: '上传失败',
    );
  }

  /// Validates [candidate] using an isolated client so failed edits never
  /// corrupt the currently active profile or connection pool.
  Future<ILinkData> testAndLoad(ILinkProfile candidate) async {
    final probe = ILinkGatewayClient();
    try {
      final result = await probe.load(candidate);
      configure(candidate);
      _lastTransport = probe._lastTransport;
      _lanDeadUntil = probe._lanDeadUntil;
      return result;
    } finally {
      probe.dispose();
    }
  }

  Future<ILinkData> load(ILinkProfile profile) async {
    configure(profile);
    final payload = await _runAcrossEndpoints(profile, (dio, _) async {
      try {
        final dash = await _get(dio, _dashboardPath);
        return (
          status: Map<String, dynamic>.from(dash['status'] as Map? ?? const {}),
          clients: dash['clients'] as List? ?? const [],
          interfaces: dash['interfaces'] as List? ?? const [],
          services: (dash['services'] as List? ?? const [])
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList(),
        );
      } on ILinkApiException catch (error) {
        if (error.statusCode != 404) rethrow;
      }
      final responses = await Future.wait([
        _get(dio, _statusPath),
        _get(dio, _clientsPath),
        _get(dio, _networkPath),
      ]);
      return (
        status: responses[0],
        clients: responses[1]['clients'] as List? ?? const [],
        interfaces: responses[2]['interfaces'] as List? ?? const [],
        services: const <Map<String, dynamic>>[],
      );
    });

    return ILinkData(
      status: payload.status,
      clients: payload.clients
          .whereType<Map>()
          .map((row) => Client.fromLease(Map<String, dynamic>.from(row)))
          .toList(),
      interfaces: payload.interfaces
          .whereType<Map>()
          .map(
            (row) => NetworkInterface.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList(),
      transport: _lastTransport,
      fetchedAt: DateTime.now(),
      services: payload.services,
    );
  }

  String _dioMessage(DioException error) {
    final code = error.response?.statusCode;
    if (code != null) return '网关连接失败（HTTP $code）';
    if (error.error is HandshakeException ||
        error.error is CertificateException) {
      return '证书校验失败，请核对 LAN 证书 SHA-256 指纹';
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.sendTimeout => '连接网关超时',
      _ => '无法连接网关，请检查网络与 DDNSTO 状态',
    };
  }
}
