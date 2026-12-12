/// Operasyon zaman çizelgesi: shared_preferences üzerinde yerel kalıcılık, 3 gün saklama
/// (masaüstü `operational-timeline-store.ts` + `shared/constants/timeline.ts` portu).
library;

import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'server_ops_models.dart';

const int operationalTimelineRetentionDays = 3;
const Duration operationalTimelineRetention = Duration(days: operationalTimelineRetentionDays);

/// Disk şişmesini önlemek için tüm sunucular toplamında tutulacak üst sınır (masaüstünde yok).
const int _maxStoredEvents = 1000;

/// Masaüstü `buildServerKey` ile aynı anahtar biçimi.
String buildServerKey({
  required String host,
  required int port,
  required String username,
  String? profileId,
}) {
  if (profileId != null && profileId.isNotEmpty) return 'profile:$profileId';
  return 'host:$host:$port:$username';
}

class OperationalTimelineStore {
  OperationalTimelineStore._();
  static final OperationalTimelineStore instance = OperationalTimelineStore._();

  static const _prefsKey = 'sist_operational_timeline_v1';
  static final _random = Random();

  /// Okuma-değiştirme-yazma işlemlerini sıraya sokar (yarış durumlarını önler).
  Future<void> _queue = Future.value();

  Future<T> _synchronized<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  String _newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_random.nextInt(1 << 32).toRadixString(36)}';

  String _cutoffIso() => DateTime.now().toUtc().subtract(operationalTimelineRetention).toIso8601String();

  Future<List<OperationalTimelineEvent>> _read(SharedPreferences prefs) async {
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.map(OperationalTimelineEvent.tryFromJson).whereType<OperationalTimelineEvent>().toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(SharedPreferences prefs, List<OperationalTimelineEvent> events) {
    return prefs.setString(_prefsKey, jsonEncode(events.map((e) => e.toJson()).toList()));
  }

  bool _isFresh(OperationalTimelineEvent e, String cutoff) => e.createdAt.compareTo(cutoff) >= 0;

  /// Süresi dolan kayıtları kalıcı depodan siler; kalan olay sayısını döner.
  Future<int> purgeExpired() => _synchronized(() async {
        final prefs = await SharedPreferences.getInstance();
        final events = await _read(prefs);
        final cutoff = _cutoffIso();
        final kept = events.where((e) => _isFresh(e, cutoff)).toList();
        if (kept.length != events.length) await _write(prefs, kept);
        return kept.length;
      });

  Future<OperationalTimelineEvent> append({
    required String serverKey,
    required String host,
    String? profileId,
    String? profileName,
    required OperationalTimelineEventType type,
    required String summary,
    String? detail,
  }) =>
      _synchronized(() async {
        final trimmed = detail?.trim();
        final event = OperationalTimelineEvent(
          id: _newId(),
          serverKey: serverKey,
          host: host,
          profileId: profileId,
          profileName: profileName,
          type: type,
          summary: summary,
          detail: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
          createdAt: DateTime.now().toUtc().toIso8601String(),
        );

        final prefs = await SharedPreferences.getInstance();
        final cutoff = _cutoffIso();
        var next = [...(await _read(prefs)).where((e) => _isFresh(e, cutoff)), event];
        if (next.length > _maxStoredEvents) next = next.sublist(next.length - _maxStoredEvents);
        await _write(prefs, next);
        return event;
      });

  /// [serverKey] için en yeni olaylar (en yeni başta).
  Future<List<OperationalTimelineEvent>> list(String serverKey, {int limit = 80}) async {
    await purgeExpired();
    final prefs = await SharedPreferences.getInstance();
    final cutoff = _cutoffIso();
    final events = (await _read(prefs))
        .where((e) => e.serverKey == serverKey && _isFresh(e, cutoff))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return events.take(limit).toList();
  }
}
