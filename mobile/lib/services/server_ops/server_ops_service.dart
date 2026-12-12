/// Sunucu merkezi toplayıcıları: açık bir [SSHClient] üzerinde betikleri çalıştırır,
/// çıktıyı ayrıştırır ve zaman çizelgesine kayıt düşer. Masaüstü
/// `server-ops-service.ts` + `server-ops-extended-service.ts` portu.
library;

import 'dart:async';

import 'package:dartssh2/dartssh2.dart';

import '../../i18n/catalog.dart';
import '../../i18n/i18n.dart';
import '../../models/server_profile.dart';
import 'context_suggestions.dart';
import 'operational_timeline_store.dart';
import 'server_ops_models.dart';
import 'server_ops_parsers.dart';
import 'server_ops_scripts.dart';
import 'ssh_exec.dart';

class ServerOpsService {
  ServerOpsService({required this.client, required this.profile, OperationalTimelineStore? timeline})
      : timeline = timeline ?? OperationalTimelineStore.instance;

  final SSHClient client;
  final ServerProfile profile;
  final OperationalTimelineStore timeline;

  static const _intelligenceTimeout = Duration(seconds: 25);
  static const _processTimeout = Duration(seconds: 15);
  static const _endpointTimeout = Duration(seconds: 30);
  static const _incidentTimeout = Duration(seconds: 20);
  static const _lineTimeout = Duration(seconds: 12);

  String get host => profile.host;

  String get serverKey => buildServerKey(
        host: profile.host,
        port: profile.port,
        username: profile.username,
        profileId: profile.id,
      );

  /// Hata fırlatmadan tek satırlık yedek komut çalıştırır (başarısızsa boş metin).
  Future<String> _execLine(String command) async {
    try {
      final result = await sshExec(client, command, timeout: _lineTimeout);
      return result.merged;
    } catch (_) {
      return '';
    }
  }

  /// Ana komutu çalıştırır; kısmi çıktı / kesilme durumlarını [warnings]'e ekler.
  Future<String> _execCollect(
    String command,
    Duration timeout,
    List<String> warnings,
  ) async {
    final result = await sshExec(client, command, timeout: timeout);
    if (result.timedOut) {
      warnings.add(tr('Komut zaman aşımına uğradı ({seconds} sn); kısmi çıktı kullanıldı.', {'seconds': timeout.inSeconds}));
    }
    if (result.truncated) {
      warnings.add(tr('Komut çıktısı çok büyük olduğu için kesildi.'));
    }
    return result.merged;
  }

  List<ContextCommandSuggestion> suggestionsFor(ServerIntelligenceSnapshot? snapshot) =>
      buildContextSuggestions(snapshot);

  // -------------------------------------------------------------------------
  // Server Intelligence
  // -------------------------------------------------------------------------

  Future<String> _collectIntelligenceFallback() async {
    final chunks = <String>[];
    for (final (section, commands) in intelligenceFallbackCommands) {
      final outputs = <String>[];
      for (final command in commands) {
        final out = await _execLine(command);
        if (out.isNotEmpty) outputs.add(out);
      }
      chunks
        ..add('===$section===')
        ..add(outputs.join('\n'));
    }
    return chunks.join('\n');
  }

  Future<ServerIntelligenceSnapshot> collectIntelligence() async {
    final warnings = <String>[];
    var raw = '';

    try {
      raw = await _execCollect(buildIntelligenceCommand(), _intelligenceTimeout, warnings);
    } catch (error) {
      warnings.add(_errorMessage(error, tr('Toplama başarısız.')));
    }

    var snapshot = parseIntelligenceOutput(host, raw, [...warnings]);

    if (!intelligenceHasPayload(snapshot)) {
      final fallbackRaw = await _collectIntelligenceFallback();
      // Yedek çıktı yalnızca bölüm başlıklarından ibaretse boş sayılır.
      final hasAnyContent = fallbackRaw.split('\n').any((l) => l.trim().isNotEmpty && !l.startsWith('==='));
      if (hasAnyContent) {
        final fallbackWarnings = <String>[];
        snapshot = parseIntelligenceOutput(host, fallbackRaw, fallbackWarnings);
        if (intelligenceHasPayload(snapshot)) {
          snapshot = snapshot.copyWith(warnings: fallbackWarnings);
        } else {
          warnings.add(tr('Birleşik tarama boş döndü; tekil SSH komutları da yetersiz kaldı.'));
          snapshot = snapshot.copyWith(warnings: [...warnings, ...fallbackWarnings]);
        }
      } else {
        warnings.add(tr('Birleşik tarama boş döndü; tekil SSH komutları denenemedi.'));
        snapshot = snapshot.copyWith(warnings: [...snapshot.warnings, ...warnings]);
      }
    }

    if (!intelligenceHasPayload(snapshot)) {
      snapshot = snapshot.copyWith(warnings: [
        ...snapshot.warnings,
        tr('Sunucudan sistem verisi alınamadı. SSH exec devre dışı olabilir (ör. SFTP-only hesap) veya oturum henüz hazır değil.'),
      ]);
    }

    await _record(
      OperationalTimelineEventType.intelligence,
      'Sunucu bilgisi yenilendi',
      snapshot.hostname ?? snapshot.kernel,
    );

    return snapshot;
  }

  // -------------------------------------------------------------------------
  // Process Explorer
  // -------------------------------------------------------------------------

  Future<ProcessExplorerSnapshot> collectProcesses() async {
    final warnings = <String>[];
    var raw = '';

    try {
      raw = await _execCollect(buildProcessExplorerCommand(), _processTimeout, warnings);
    } catch (error) {
      warnings.add(_errorMessage(error, tr('İşlem listesi alınamadı.')));
    }

    var snapshot = parseProcessExplorerOutput(host, raw, warnings);

    if (!processExplorerHasPayload(snapshot)) {
      final fallback = await _execLine(processExplorerPlainFallbackCommand);
      snapshot = parseProcessExplorerOutput(host, '===PROCESSES===\n$fallback', warnings);
    }

    if (!processExplorerHasPayload(snapshot)) {
      snapshot = snapshot.copyWith(warnings: [
        ...snapshot.warnings,
        tr('İşlem ağacı boş. ps komutu engellenmiş veya oturum hazır değil.'),
      ]);
    }

    await _record(
      OperationalTimelineEventType.intelligence,
      'İşlem gezgini yenilendi',
      '${snapshot.flatCount} işlem',
    );

    return snapshot;
  }

  // -------------------------------------------------------------------------
  // Endpoint Monitor
  // -------------------------------------------------------------------------

  Future<EndpointMonitorSnapshot> collectEndpointMonitor() async {
    final warnings = <String>[];
    var raw = '';

    try {
      raw = await _execCollect(buildEndpointMonitorCommand(), _endpointTimeout, warnings);
    } catch (error) {
      warnings.add(_errorMessage(error, tr('Endpoint taraması başarısız.')));
    }

    var snapshot = parseEndpointMonitorOutput(host, raw, warnings);

    final needsListenerFallback = !endpointMonitorHasPayload(snapshot);
    final needsHttpAugment = !snapshot.probes.any((p) => p.kind == EndpointProbeKind.http);

    if (needsListenerFallback || needsHttpAugment) {
      if (needsListenerFallback) {
        final listeners = await _execLine(buildEndpointListenersCommand());
        raw = '$raw\n===LISTENERS===\n$listeners';
        snapshot = parseEndpointMonitorOutput(host, raw, warnings);
      }

      final probeLines = <String>[];

      Future<void> probe(String url) async {
        final line = await _execLine(buildEndpointProbeCommand(url));
        final last = line.trim().split('\n').last.trim();
        if (last.isNotEmpty) probeLines.add(last);
      }

      for (final port in httpProbePortsForSnapshot(snapshot)) {
        final urls = port == 443
            ? ['https://127.0.0.1:$port/']
            : ['http://127.0.0.1:$port/', if (port == 80) 'http://127.0.0.1/'];
        for (final url in urls) {
          await probe(url);
        }
      }

      if (probeLines.isEmpty) {
        for (final url in endpointProbeUrls.take(6)) {
          await probe(url);
        }
      }

      if (probeLines.isNotEmpty) {
        raw = '$raw\n===PROBE_RESULTS===\n${probeLines.join('\n')}';
        snapshot = parseEndpointMonitorOutput(host, raw, warnings);
      }
    }

    if (!endpointMonitorHasPayload(snapshot)) {
      snapshot = snapshot.copyWith(warnings: [
        ...snapshot.warnings,
        tr('HTTP yanıtı veya dinleyici listesi alınamadı. Sunucuda curl/ss kurulu ve 127.0.0.1 erişimi açık olmalı.'),
      ]);
    }

    return snapshot;
  }

  // -------------------------------------------------------------------------
  // Incident Analyzer
  // -------------------------------------------------------------------------

  Future<IncidentAnalyzerSnapshot> collectIncidentAnalyzer() async {
    final warnings = <String>[];
    var raw = '';

    try {
      raw = await _execCollect(buildIncidentAnalyzerCommand(), _incidentTimeout, warnings);
    } catch (error) {
      warnings.add(_errorMessage(error, tr('Olay analizi başarısız.')));
    }

    final cutoff = DateTime.now().subtract(const Duration(hours: 3));
    final events = await timeline.list(serverKey, limit: 120);
    final summaries = events
        .where((e) {
          final at = e.createdAtTime;
          return at != null && !at.isBefore(cutoff);
        })
        .map((e) => TimelineSummary(
              summary: e.summary,
              detail: e.detail,
              createdAt: e.createdAt,
              type: e.type,
            ))
        .toList();

    var snapshot = buildIncidentAnalyzerSnapshot(
      host: host,
      raw: raw,
      timelineSummaries: summaries,
      warnings: warnings,
    );

    if (!incidentAnalyzerHasPayload(snapshot)) {
      snapshot = snapshot.copyWith(warnings: [
        ...snapshot.warnings,
        tr('Olay sinyali bulunamadı; zaman aralığını genişletmeyi deneyin.'),
      ]);
    }

    return snapshot;
  }

  // -------------------------------------------------------------------------
  // Timeline
  // -------------------------------------------------------------------------

  Future<List<OperationalTimelineEvent>> listTimeline({int limit = 100}) =>
      timeline.list(serverKey, limit: limit);

  Future<void> recordSuggestion(ContextCommandSuggestion suggestion) => _record(
        OperationalTimelineEventType.suggestion,
        'Öneri onaylandı: ${_turkishSource(suggestion.label)}',
        suggestion.command,
      );

  Future<void> _record(OperationalTimelineEventType type, String summary, String? detail) async {
    try {
      await timeline.append(
        serverKey: serverKey,
        host: profile.host,
        profileId: profile.id,
        profileName: profile.name,
        type: type,
        summary: summary,
        detail: detail,
      );
    } catch (_) {
      // Kayıt hatası taramayı bozmamalı.
    }
  }

  /// Zaman çizelgesi kayıtları kararlı (Türkçe) metinle saklanır; gösterimde çevrilir. Etiket
  /// geçerli dilde üretildiyse Türkçe kaynağı katalogdan geri bulunur.
  String _turkishSource(String text) {
    if (LocaleController.instance.locale == AppLocale.tr) return text;
    for (final entry in englishCatalog.entries) {
      if (entry.value == text) return entry.key;
    }
    return text;
  }

  String _errorMessage(Object error, String fallback) {
    if (error is TimeoutException) return tr('SSH komutu zaman aşımına uğradı.');
    final text = error.toString().replaceFirst('Exception: ', '').trim();
    return text.isEmpty ? fallback : text;
  }
}
