/// Sunucu merkezi çıktı ayrıştırıcıları. Masaüstü `shared/server-ops/*` ve
/// `server-intelligence-collector.ts` içindeki ayrıştırma mantığının Dart portu.
library;

import '../../i18n/i18n.dart';
import 'server_ops_models.dart';

/// `===NAME===` ile başlayan bölümü, sonraki `\n===` satırına kadar döndürür.
String extractOpsSection(String raw, String name) {
  final marker = '===$name===';
  final start = raw.indexOf(marker);
  if (start < 0) return '';

  var from = start + marker.length;
  if (from < raw.length && raw[from] == '\r') from += 1;
  if (from < raw.length && raw[from] == '\n') from += 1;

  final next = raw.indexOf('\n===', from);
  return (next < 0 ? raw.substring(from) : raw.substring(from, next)).trim();
}

List<String> _nonEmptyTrimmedLines(String text) =>
    text.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

String _stripQuotes(String value) => value.replaceAll(RegExp(r'^"|"$'), '');

// ---------------------------------------------------------------------------
// Server Intelligence
// ---------------------------------------------------------------------------

bool intelligenceHasPayload(ServerIntelligenceSnapshot s) {
  return s.hostname != null && s.hostname!.isNotEmpty ||
      s.kernel != null && s.kernel!.isNotEmpty ||
      s.osName != null && s.osName!.isNotEmpty ||
      s.uptime != null && s.uptime!.isNotEmpty ||
      s.memory != null ||
      s.disks.isNotEmpty ||
      s.detectedTools.isNotEmpty ||
      s.runningServices.isNotEmpty;
}

({String? osName, String? osVersion}) _parseOsRelease(String sectionText) {
  String? osName;
  String? osVersion;
  for (final line in sectionText.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.startsWith('PRETTY_NAME=')) {
      osName = _stripQuotes(trimmed.replaceFirst(RegExp(r'^PRETTY_NAME='), ''));
    }
    if (trimmed.startsWith('VERSION_ID=')) {
      osVersion = _stripQuotes(trimmed.replaceFirst(RegExp(r'^VERSION_ID='), ''));
    }
  }
  return (osName: osName, osVersion: osVersion);
}

ServerMemorySnapshot? _parseMemory(String sectionText) {
  final lines = _nonEmptyTrimmedLines(sectionText);
  final memRe = RegExp(r'^mem:', caseSensitive: false);

  String? memLine;
  for (final line in lines) {
    if (memRe.hasMatch(line) && RegExp(r'\d').hasMatch(line)) {
      memLine = line;
      break;
    }
  }
  memLine ??= lines.cast<String?>().firstWhere((l) => memRe.hasMatch(l!), orElse: () => null);
  if (memLine == null) return null;

  final parts = memLine.split(RegExp(r'\s+'));
  if (parts.length < 4) return null;

  if (parts.length < 7) {
    final humanSummary =
        RegExp(r'[0-9]').hasMatch(parts[1] + parts[2]) ? '${parts[2]} / ${parts[1]}' : null;
    return ServerMemorySnapshot(summary: humanSummary);
  }

  int? toNumber(String v) => int.tryParse(v);
  return ServerMemorySnapshot(
    totalBytes: toNumber(parts[1]),
    usedBytes: toNumber(parts[2]),
    availableBytes: toNumber(parts[6]),
  );
}

List<ServerDiskSnapshot> _parseDisks(String sectionText) {
  final lines = _nonEmptyTrimmedLines(sectionText);
  if (lines.length < 2) return const [];

  final disks = <ServerDiskSnapshot>[];
  for (final line in lines.skip(1)) {
    final parts = line.split(RegExp(r'\s+'));
    if (parts.length < 6) continue;
    disks.add(ServerDiskSnapshot(
      filesystem: parts[0],
      size: parts[1],
      used: parts[2],
      available: parts[3],
      usePercent: parts[4],
      mountpoint: parts.sublist(5).join(' '),
    ));
  }
  return disks;
}

({String? uptime, String? loadAverage}) _parseUptime(String sectionText) {
  final line = sectionText.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
  final loadMatch = RegExp(r'load average[s]?:\s*(.+)$', caseSensitive: false).firstMatch(line);
  return (
    uptime: line.isEmpty ? null : line,
    loadAverage: loadMatch?.group(1)?.trim(),
  );
}

ServerIntelligenceSnapshot parseIntelligenceOutput(
  String host,
  String raw, [
  List<String> warnings = const [],
]) {
  final outWarnings = [...warnings];
  final metaLines = _nonEmptyTrimmedLines(extractOpsSection(raw, 'META'));
  final kernel = metaLines.isNotEmpty ? metaLines[0] : null;
  final hostname = metaLines.length > 1 ? metaLines[1] : null;

  final uptime = _parseUptime(extractOpsSection(raw, 'UPTIME'));
  final memory = _parseMemory(extractOpsSection(raw, 'MEM'));
  final disks = _parseDisks(extractOpsSection(raw, 'DISK'));
  final os = _parseOsRelease(extractOpsSection(raw, 'OS'));

  final runningServices = _nonEmptyTrimmedLines(extractOpsSection(raw, 'SERVICES'));
  final detectedTools = _nonEmptyTrimmedLines(extractOpsSection(raw, 'TOOLS'));

  final hasCoreMetrics = (hostname != null && hostname.isNotEmpty) ||
      (kernel != null && kernel.isNotEmpty) ||
      (uptime.uptime != null) ||
      (memory?.summary != null && memory!.summary!.isNotEmpty) ||
      (memory?.totalBytes != null && memory!.totalBytes != 0) ||
      disks.isNotEmpty ||
      detectedTools.isNotEmpty ||
      runningServices.isNotEmpty;

  if (!hasCoreMetrics) {
    outWarnings.add(tr('Sistem çıktısı sınırlı; sunucu komutları kısıtlı olabilir.'));
  }

  return ServerIntelligenceSnapshot(
    collectedAt: DateTime.now(),
    host: host,
    hostname: hostname,
    osName: os.osName,
    osVersion: os.osVersion,
    kernel: kernel,
    uptime: uptime.uptime,
    loadAverage: uptime.loadAverage,
    memory: memory,
    disks: disks,
    runningServices: runningServices,
    detectedTools: detectedTools,
    warnings: outWarnings,
  );
}

// ---------------------------------------------------------------------------
// Process Explorer
// ---------------------------------------------------------------------------

typedef FlatProcessRow = ({int pid, int ppid, double cpuPercent, double memPercent, int rssKb, String command});

double _toDouble(String value) => double.tryParse(value.replaceAll(',', '.')) ?? 0;

List<FlatProcessRow> parseFlatProcessLines(String sectionText) {
  final rows = <FlatProcessRow>[];
  final re = RegExp(r'^(\d+)\s+(\d+)\s+([\d.,]+)\s+([\d.,]+)\s+(\d+)\s*(.+)$');

  for (final line in sectionText.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final m = re.firstMatch(trimmed);
    if (m == null) continue;
    rows.add((
      pid: int.parse(m.group(1)!),
      ppid: int.parse(m.group(2)!),
      cpuPercent: _toDouble(m.group(3)!),
      memPercent: _toDouble(m.group(4)!),
      rssKb: int.parse(m.group(5)!),
      command: m.group(6)!.trim(),
    ));
  }
  return rows;
}

List<ProcessTreeNode> buildProcessTree(List<FlatProcessRow> flat) {
  final byPid = <int, ProcessTreeNode>{};
  for (final row in flat) {
    byPid[row.pid] = ProcessTreeNode(
      pid: row.pid,
      ppid: row.ppid,
      cpuPercent: row.cpuPercent,
      memPercent: row.memPercent,
      rssKb: row.rssKb,
      command: row.command,
    );
  }

  final roots = <ProcessTreeNode>[];
  for (final node in byPid.values) {
    final parent = byPid[node.ppid];
    if (parent != null && parent.pid != node.pid) {
      parent.children.add(node);
    } else {
      roots.add(node);
    }
  }

  int compare(ProcessTreeNode a, ProcessTreeNode b) {
    final c = b.cpuPercent.compareTo(a.cpuPercent);
    return c != 0 ? c : a.pid.compareTo(b.pid);
  }

  void sortTree(List<ProcessTreeNode> nodes) {
    nodes.sort(compare);
    for (final child in nodes) {
      sortTree(child.children);
    }
  }

  sortTree(roots);
  return roots;
}

bool processExplorerHasPayload(ProcessExplorerSnapshot s) => s.flatCount > 0;

ProcessExplorerSnapshot parseProcessExplorerOutput(
  String host,
  String raw, [
  List<String> warnings = const [],
]) {
  final outWarnings = [...warnings];
  final flat = parseFlatProcessLines(extractOpsSection(raw, 'PROCESSES'));
  final roots = buildProcessTree(flat);

  if (flat.isEmpty) {
    outWarnings.add(tr('İşlem listesi boş; ps komutu çalışmamış veya yetki yetersiz olabilir.'));
  }

  return ProcessExplorerSnapshot(
    collectedAt: DateTime.now(),
    host: host,
    roots: roots,
    flatCount: flat.length,
    warnings: outWarnings,
  );
}

// ---------------------------------------------------------------------------
// Endpoint Monitor
// ---------------------------------------------------------------------------

const _wellKnownPortLabels = <int, String>{
  22: 'SSH',
  53: 'DNS',
  80: 'HTTP',
  443: 'HTTPS',
  3005: 'Uygulama',
  3306: 'MySQL',
  33060: 'MySQL X',
  6379: 'Redis',
  8080: 'HTTP alt',
  8090: 'HTTP alt',
  8787: 'API',
};

const _nonHttpPorts = <int>{22, 53, 3306, 33060, 6379, 5432, 27017};

String labelForListenerPort(int port) {
  final label = _wellKnownPortLabels[port];
  if (label == null) return 'TCP :$port';
  // Yalnızca Türkçe kaynaklı etiketler çevrilir; SSH, DNS, MySQL vb. aynen kalır.
  return (label == 'Uygulama' || label == 'HTTP alt') ? tr(label) : label;
}

bool isLikelyHttpProbePort(int port) {
  if (_nonHttpPorts.contains(port)) return false;
  if (port == 80 || port == 443 || port == 8080 || port == 8443) return true;
  return port >= 1024 && port <= 65535;
}

int? portFromProbeUrl(String url) {
  final httpMatch = RegExp(r'^https?://127\.0\.0\.1:(\d+)').firstMatch(url);
  if (httpMatch != null) return int.parse(httpMatch.group(1)!);

  final tcpMatch = RegExp(r'^tcp://127\.0\.0\.1:(\d+)').firstMatch(url);
  if (tcpMatch != null) return int.parse(tcpMatch.group(1)!);

  if (RegExp(r'^https?://127\.0\.0\.1(?:/|$)').hasMatch(url)) {
    return url.startsWith('https') ? 443 : 80;
  }
  return null;
}

EndpointCheckStatus _statusFrom(int? httpStatus, double? responseMs) {
  if (httpStatus == null) return EndpointCheckStatus.unknown;
  if (httpStatus >= 500 || httpStatus == 0) return EndpointCheckStatus.down;
  if (httpStatus >= 400 || (responseMs != null && responseMs > 2500)) {
    return EndpointCheckStatus.degraded;
  }
  return EndpointCheckStatus.ok;
}

EndpointProbeResult? _parseProbeLine(String line) {
  final trimmed = line.replaceAll(RegExp(r'\r$'), '').trim();
  if (trimmed.isEmpty || trimmed.startsWith('===')) return null;

  final parts = trimmed.split('|');
  if (parts.length < 4) return null;

  final statusToken = parts[0];
  final timeToken = parts[1];
  final sslToken = parts[2];
  final url = parts.sublist(3).join('|');

  final httpStatus = (statusToken == '-' || statusToken.isEmpty) ? null : int.tryParse(statusToken);
  final seconds = (timeToken == '-' || timeToken.isEmpty) ? null : double.tryParse(timeToken);
  final responseMs = seconds == null ? null : seconds * 1000;
  final sslOk = sslToken == '1'
      ? true
      : sslToken == '0'
          ? false
          : null;

  final port = portFromProbeUrl(url);

  return EndpointProbeResult(
    url: url,
    kind: EndpointProbeKind.http,
    label: port != null ? labelForListenerPort(port) : null,
    httpStatus: httpStatus,
    responseMs: responseMs,
    sslOk: sslOk,
    status: _statusFrom(httpStatus, responseMs),
    detail: (httpStatus == null || httpStatus == 0) ? tr('HTTP yanıtı alınamadı') : null,
  );
}

List<EndpointProbeResult> _parseListenerLines(String sectionText) {
  final probes = <EndpointProbeResult>[];
  final seen = <String>{};

  for (final line in sectionText.split('\n')) {
    final trimmed = line.replaceAll(RegExp(r'\r$'), '').trim();
    if (trimmed.isEmpty || RegExp(r'^state', caseSensitive: false).hasMatch(trimmed)) continue;

    final portMatch = RegExp(r':(\d+)(?:\s|$)').firstMatch(trimmed);
    if (portMatch == null) continue;

    final port = int.parse(portMatch.group(1)!);
    final url = 'tcp://127.0.0.1:$port';
    if (!seen.add(url)) continue;

    probes.add(EndpointProbeResult(
      url: url,
      kind: EndpointProbeKind.listener,
      label: labelForListenerPort(port),
      httpStatus: null,
      responseMs: null,
      sslOk: null,
      status: EndpointCheckStatus.listening,
      detail: null,
    ));
  }
  return probes;
}

List<EndpointProbeResult> _dedupeProbes(List<EndpointProbeResult> probes) {
  final httpPorts = probes
      .where((p) => p.kind == EndpointProbeKind.http)
      .map((p) => portFromProbeUrl(p.url))
      .whereType<int>()
      .toSet();

  final httpUrls = probes.where((p) => p.kind == EndpointProbeKind.http).map((p) => p.url).toSet();
  final ordered = <EndpointProbeResult>[];

  for (final probe in probes) {
    if (probe.kind == EndpointProbeKind.http) {
      if (!httpUrls.contains(probe.url)) continue;
      httpUrls.remove(probe.url);
      ordered.add(probe);
      continue;
    }

    final port = portFromProbeUrl(probe.url);
    if (port != null && httpPorts.contains(port)) continue;
    ordered.add(probe);
  }

  // Dart'ın sort'u kararlı değildir; JS davranışı için dizin ile bağları çözüyoruz.
  final indexed = [for (var i = 0; i < ordered.length; i++) (i, ordered[i])];
  indexed.sort((a, b) {
    final pa = a.$2;
    final pb = b.$2;
    if (pa.kind != pb.kind) return pa.kind == EndpointProbeKind.http ? -1 : 1;
    final portA = portFromProbeUrl(pa.url) ?? 0;
    final portB = portFromProbeUrl(pb.url) ?? 0;
    final c = portA.compareTo(portB);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

EndpointMonitorSnapshot parseEndpointMonitorOutput(
  String host,
  String raw, [
  List<String> extraWarnings = const [],
]) {
  final probes = <EndpointProbeResult>[];
  final seenUrls = <String>{};

  final probeSection = extractOpsSection(raw, 'PROBE_RESULTS');
  final probeScan = probeSection.isNotEmpty ? probeSection : raw;

  for (final line in probeScan.split('\n')) {
    final probe = _parseProbeLine(line);
    if (probe == null || seenUrls.contains(probe.url)) continue;
    seenUrls.add(probe.url);
    probes.add(probe);
  }

  for (final probe in _parseListenerLines(extractOpsSection(raw, 'LISTENERS'))) {
    if (seenUrls.contains(probe.url)) continue;
    seenUrls.add(probe.url);
    probes.add(probe);
  }

  return EndpointMonitorSnapshot(
    collectedAt: DateTime.now(),
    host: host,
    probes: _dedupeProbes(probes),
    warnings: [...extraWarnings],
  );
}

bool endpointMonitorHasPayload(EndpointMonitorSnapshot s) => s.probes.isNotEmpty;

List<int> httpProbePortsForSnapshot(EndpointMonitorSnapshot snapshot) {
  final fromListeners = snapshot.probes
      .where((p) => p.kind == EndpointProbeKind.listener)
      .map((p) => portFromProbeUrl(p.url))
      .whereType<int>()
      .where(isLikelyHttpProbePort);

  const defaults = [80, 443, 3005, 8090, 8787, 8080, 3000];
  final merged = <int>[];
  for (final port in [...defaults, ...fromListeners]) {
    if (!merged.contains(port)) merged.add(port);
  }
  return merged.take(10).toList();
}

// ---------------------------------------------------------------------------
// Incident Analyzer
// ---------------------------------------------------------------------------

List<IncidentSignal> parseIncidentJournalSection(String sectionText) {
  final signals = <IncidentSignal>[];
  var index = 0;

  for (final line in sectionText.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;

    final lower = trimmed.toLowerCase();
    final severity = (lower.contains('fatal') || lower.contains('critical') || lower.contains('failed'))
        ? IncidentSeverity.high
        : (lower.contains('error') || lower.contains('denied'))
            ? IncidentSeverity.medium
            : IncidentSeverity.low;

    signals.add(IncidentSignal(
      id: 'journal-${index++}',
      category: IncidentSignalCategory.journal,
      severity: severity,
      summary: trimmed.length > 120 ? trimmed.substring(0, 120) : trimmed,
      detail: trimmed.length > 120 ? trimmed : null,
      at: null,
    ));
  }

  return signals.take(20).toList();
}

List<IncidentSignal> parseIncidentResourceSection(String sectionText) {
  final line = sectionText.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
  if (line.isEmpty) return const [];

  final loadMatch = RegExp(r'load average[s]?:\s*(.+)$', caseSensitive: false).firstMatch(line);
  final severity = loadMatch != null && RegExp(r'[3-9]\.').hasMatch(loadMatch.group(1)!)
      ? IncidentSeverity.high
      : IncidentSeverity.medium;

  return [
    IncidentSignal(
      id: 'resource-load',
      category: IncidentSignalCategory.resource,
      severity: severity,
      summary: tr('Kaynak kullanımı'),
      detail: line,
      at: null,
    ),
  ];
}

IncidentAnalyzerSnapshot buildIncidentAnalyzerSnapshot({
  required String host,
  required String raw,
  required List<TimelineSummary> timelineSummaries,
  List<String> warnings = const [],
}) {
  final signals = <IncidentSignal>[
    ...parseIncidentJournalSection(extractOpsSection(raw, 'JOURNAL_ERRORS')),
    ...parseIncidentResourceSection(extractOpsSection(raw, 'RESOURCE')),
  ];

  for (var i = 0; i < timelineSummaries.length; i++) {
    final event = timelineSummaries[i];
    signals.add(IncidentSignal(
      id: 'timeline-$i',
      category: event.type == OperationalTimelineEventType.command
          ? IncidentSignalCategory.command
          : IncidentSignalCategory.service,
      severity: event.summary.toLowerCase().contains('hata') ? IncidentSeverity.high : IncidentSeverity.low,
      summary: event.summary,
      detail: event.detail,
      at: event.createdAt,
    ));
  }

  final likelyCauses = <String>[];
  final high = signals.where((s) => s.severity == IncidentSeverity.high);
  if (high.any((s) => s.category == IncidentSignalCategory.journal)) {
    likelyCauses.add(tr('Sistem günlüğünde yüksek öncelikli hata kayıtları var.'));
  }
  if (high.any((s) => s.category == IncidentSignalCategory.resource)) {
    likelyCauses.add(tr('CPU/ yük ortalaması yükselmiş olabilir.'));
  }
  if (signals.any((s) => s.category == IncidentSignalCategory.command)) {
    likelyCauses.add(tr('Terminal geçmişinde ilgili zaman aralığında komut aktivitesi bulundu.'));
  }
  if (likelyCauses.isEmpty) {
    likelyCauses.add(tr('Belirgin tek bir kök neden çıkarılamadı; sinyalleri birlikte inceleyin.'));
  }

  return IncidentAnalyzerSnapshot(
    collectedAt: DateTime.now(),
    host: host,
    windowLabel: tr('Son ~3 saat'),
    signals: signals.take(35).toList(),
    likelyCauses: likelyCauses,
    warnings: [...warnings],
  );
}

bool incidentAnalyzerHasPayload(IncidentAnalyzerSnapshot s) => s.signals.isNotEmpty;
