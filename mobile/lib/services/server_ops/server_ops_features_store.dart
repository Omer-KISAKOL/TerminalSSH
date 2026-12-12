/// Modül başına aç/kapat ayarları (masaüstü `server-ops-features-storage.ts` portu).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum ServerOpsFeature { intelligence, timeline, context, processExplorer, endpointMonitor, incidentAnalyzer }

class ServerOpsFeatureFlags {
  const ServerOpsFeatureFlags({
    this.intelligence = true,
    this.timeline = true,
    this.context = true,
    this.processExplorer = true,
    this.endpointMonitor = true,
    this.incidentAnalyzer = true,
  });

  final bool intelligence;
  final bool timeline;
  final bool context;
  final bool processExplorer;
  final bool endpointMonitor;
  final bool incidentAnalyzer;

  static const all = ServerOpsFeatureFlags();
  static const none = ServerOpsFeatureFlags(
    intelligence: false,
    timeline: false,
    context: false,
    processExplorer: false,
    endpointMonitor: false,
    incidentAnalyzer: false,
  );

  bool isEnabled(ServerOpsFeature feature) => switch (feature) {
        ServerOpsFeature.intelligence => intelligence,
        ServerOpsFeature.timeline => timeline,
        ServerOpsFeature.context => context,
        ServerOpsFeature.processExplorer => processExplorer,
        ServerOpsFeature.endpointMonitor => endpointMonitor,
        ServerOpsFeature.incidentAnalyzer => incidentAnalyzer,
      };

  ServerOpsFeatureFlags withFeature(ServerOpsFeature feature, bool enabled) => ServerOpsFeatureFlags(
        intelligence: feature == ServerOpsFeature.intelligence ? enabled : intelligence,
        timeline: feature == ServerOpsFeature.timeline ? enabled : timeline,
        context: feature == ServerOpsFeature.context ? enabled : context,
        processExplorer: feature == ServerOpsFeature.processExplorer ? enabled : processExplorer,
        endpointMonitor: feature == ServerOpsFeature.endpointMonitor ? enabled : endpointMonitor,
        incidentAnalyzer: feature == ServerOpsFeature.incidentAnalyzer ? enabled : incidentAnalyzer,
      );

  /// Etkin özellikler, masaüstündeki sekme sırasıyla.
  List<ServerOpsFeature> get enabledFeatures =>
      ServerOpsFeature.values.where(isEnabled).toList();

  Map<String, dynamic> toJson() => {for (final f in ServerOpsFeature.values) f.name: isEnabled(f)};

  factory ServerOpsFeatureFlags.fromJson(Map<String, dynamic>? json) {
    bool read(ServerOpsFeature f) {
      final v = json?[f.name];
      return v is bool ? v : true;
    }

    return ServerOpsFeatureFlags(
      intelligence: read(ServerOpsFeature.intelligence),
      timeline: read(ServerOpsFeature.timeline),
      context: read(ServerOpsFeature.context),
      processExplorer: read(ServerOpsFeature.processExplorer),
      endpointMonitor: read(ServerOpsFeature.endpointMonitor),
      incidentAnalyzer: read(ServerOpsFeature.incidentAnalyzer),
    );
  }
}

/// Özellik bayraklarının tek kaynağı. Değişiklikte dinleyicileri (ayar bölümü, sunucu merkezi
/// ekranı) bilgilendirir. Kullanmadan önce [load] çağrılmalıdır (widget'lar bunu kendileri yapar).
class ServerOpsFeaturesStore extends ChangeNotifier {
  ServerOpsFeaturesStore._();
  static final ServerOpsFeaturesStore instance = ServerOpsFeaturesStore._();

  static const _prefsKey = 'sist_server_ops_features_v1';

  ServerOpsFeatureFlags _flags = ServerOpsFeatureFlags.all;
  bool _loaded = false;

  ServerOpsFeatureFlags get flags => _flags;
  bool get isLoaded => _loaded;

  Future<ServerOpsFeatureFlags> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        _flags = ServerOpsFeatureFlags.fromJson(decoded is Map<String, dynamic> ? decoded : null);
      } else {
        _flags = ServerOpsFeatureFlags.all;
      }
    } catch (_) {
      _flags = ServerOpsFeatureFlags.all;
    }
    _loaded = true;
    notifyListeners();
    return _flags;
  }

  Future<void> _save(ServerOpsFeatureFlags next) async {
    _flags = next;
    _loaded = true;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(next.toJson()));
    } catch (_) {
      // sessizce geç
    }
  }

  Future<void> setEnabled(ServerOpsFeature feature, bool enabled) => _save(_flags.withFeature(feature, enabled));

  Future<void> enableAll() => _save(ServerOpsFeatureFlags.all);

  Future<void> disableAll() => _save(ServerOpsFeatureFlags.none);
}
