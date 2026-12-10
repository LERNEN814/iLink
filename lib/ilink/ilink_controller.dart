import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:luci_mobile/ilink/ilink_api.dart';
import 'package:luci_mobile/ilink/ilink_feature_models.dart';
import 'package:luci_mobile/ilink/ilink_models.dart';

final iLinkProvider = ChangeNotifierProvider<ILinkController>(
  (ref) => ILinkController(),
);

class ILinkController extends ChangeNotifier {
  ILinkController({ILinkGatewayClient? client})
    : _client = client ?? ILinkGatewayClient();

  static const _profileKey = 'ilink.profile.v1';
  static const _themeKey = 'ilink.theme.v1';
  static const _glassKey = 'ilink.glass.v1';
  static const _storage = FlutterSecureStorage();

  final ILinkGatewayClient _client;
  ILinkGatewayClient get client => _client;

  final ValueNotifier<int> activeTab = ValueNotifier<int>(0);
  int _generation = 0;

  // Page data outlives the page: switching tabs must not refetch everything.
  OpenClashData? openClash;
  DateTime? openClashAt;
  List<ProxyConnection>? connections;
  DateTime? connectionsAt;

  /// Last fetched subscription usage per config, kept until refreshed again.
  final Map<String, SubscriptionUsage> quota = {};
  DateTime? quotaAt;

  void cacheQuota(String name, SubscriptionUsage usage) {
    quota[name] = usage;
    quotaAt = DateTime.now();
  }

  bool isFresh(DateTime? at, Duration ttl) =>
      at != null && DateTime.now().difference(at) < ttl;

  void cacheOpenClash(OpenClashData value) {
    openClash = value;
    openClashAt = DateTime.now();
  }

  void cacheConnections(List<ProxyConnection> value) {
    connections = value;
    connectionsAt = DateTime.now();
  }

  ILinkProfile? profile;
  ILinkData? data;
  bool initialized = false;
  bool loading = false;
  bool refreshing = false;
  bool editing = false;
  String? error;

  /// Theme index: 0 = system, 1 = light, 2 = dark.
  int themeIndex = 0;
  bool glassEnabled = true;

  @override
  void dispose() {
    activeTab.dispose();
    _client.dispose();
    super.dispose();
  }

  Future<void> initialize() async {
    try {
      themeIndex =
          int.tryParse(await _storage.read(key: _themeKey) ?? '0') ?? 0;
      if (themeIndex < 0 || themeIndex > 2) themeIndex = 0;
      glassEnabled = await _storage.read(key: _glassKey) != 'false';
      final raw = await _storage.read(key: _profileKey);
      if (raw != null) {
        final loaded = ILinkProfile.fromJson(
          Map<String, dynamic>.from(jsonDecode(raw) as Map),
        );
        profile = loaded;
        _client.configure(loaded);
      }
    } catch (exception) {
      error = exception.toString();
    } finally {
      initialized = true;
      notifyListeners();
    }
    if (profile != null) unawaited(refresh());
  }

  Future<bool> save(ILinkProfile value) async {
    loading = true;
    error = null;
    notifyListeners();
    final gen = _generation;
    try {
      _client.resetTransportPreference();
      final result = await _client.testAndLoad(value);
      if (gen != _generation) return false;
      await _storage.write(key: _profileKey, value: jsonEncode(value.toJson()));
      profile = value;
      data = result;
      editing = false;
      return true;
    } catch (exception) {
      error = exception.toString();
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refresh({
    bool silent = false,
    bool resetTransport = false,
  }) async {
    final current = profile;
    if (current == null || refreshing) return;
    final gen = _generation;
    refreshing = true;
    if (resetTransport) _client.resetTransportPreference();
    if (!silent) {
      loading = true;
      error = null;
    }
    notifyListeners();
    try {
      final loaded = await _client.load(current);
      if (gen != _generation) return;
      data = loaded;
      error = null;
    } catch (exception) {
      if (gen != _generation) return;
      error = exception.toString();
    } finally {
      refreshing = false;
      loading = false;
      notifyListeners();
    }
  }

  void startEditing() {
    editing = true;
    error = null;
    notifyListeners();
  }

  void cancelEditing() {
    editing = false;
    error = null;
    notifyListeners();
  }

  Future<void> clear() async {
    _generation++;
    await _storage.delete(key: _profileKey);
    _client.clear();
    profile = null;
    data = null;
    openClash = null;
    openClashAt = null;
    connections = null;
    connectionsAt = null;
    quota.clear();
    quotaAt = null;
    error = null;
    editing = false;
    loading = false;
    refreshing = false;
    notifyListeners();
  }

  String get themeMode => switch (themeIndex) {
    1 => 'light',
    2 => 'dark',
    _ => 'system',
  };

  Future<void> setThemeMode(String mode) async {
    themeIndex = switch (mode) {
      'light' => 1,
      'dark' => 2,
      _ => 0,
    };
    await _storage.write(key: _themeKey, value: '$themeIndex');
    notifyListeners();
  }

  Future<void> setGlass(bool enabled) async {
    glassEnabled = enabled;
    await _storage.write(key: _glassKey, value: '$enabled');
    notifyListeners();
  }
}
