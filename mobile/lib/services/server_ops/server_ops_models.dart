/// Sunucu merkezi (server ops) veri modelleri. Masaüstü `shared/contracts/server-ops.ts`
/// ve `shared/server-ops/*` tipleriyle birebir uyumludur.
library;

enum OperationalTimelineEventType { connect, disconnect, command, intelligence, suggestion }

class OperationalTimelineEvent {
  const OperationalTimelineEvent({
    required this.id,
    required this.serverKey,
    required this.host,
    required this.profileId,
    required this.profileName,
    required this.type,
    required this.summary,
    required this.detail,
    required this.createdAt,
  });

  final String id;
  final String serverKey;
  final String host;
  final String? profileId;
  final String? profileName;
  final OperationalTimelineEventType type;
  final String summary;
  final String? detail;

  /// ISO-8601 (UTC).
  final String createdAt;

  DateTime? get createdAtTime => DateTime.tryParse(createdAt);

  Map<String, dynamic> toJson() => {
        'id': id,
        'serverKey': serverKey,
        'host': host,
        'profileId': profileId,
        'profileName': profileName,
        'type': type.name,
        'summary': summary,
        'detail': detail,
        'createdAt': createdAt,
      };

  static OperationalTimelineEvent? tryFromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final serverKey = json['serverKey'];
    final summary = json['summary'];
    final createdAt = json['createdAt'];
    final typeName = json['type'];
    if (id is! String || serverKey is! String || summary is! String || createdAt is! String) {
      return null;
    }
    final type = OperationalTimelineEventType.values.where((t) => t.name == typeName);
    if (type.isEmpty) return null;
    return OperationalTimelineEvent(
      id: id,
      serverKey: serverKey,
      host: json['host'] as String? ?? '',
      profileId: json['profileId'] as String?,
      profileName: json['profileName'] as String?,
      type: type.first,
      summary: summary,
      detail: json['detail'] as String?,
      createdAt: createdAt,
    );
  }
}

class ServerMemorySnapshot {
  const ServerMemorySnapshot({this.totalBytes, this.usedBytes, this.availableBytes, this.summary});

  final int? totalBytes;
  final int? usedBytes;
  final int? availableBytes;

  /// `free -h` benzeri çıktılarda ham özet.
  final String? summary;
}

class ServerDiskSnapshot {
  const ServerDiskSnapshot({
    required this.filesystem,
    required this.size,
    required this.used,
    required this.available,
    required this.usePercent,
    required this.mountpoint,
  });

  final String filesystem;
  final String size;
  final String used;
  final String available;
  final String usePercent;
  final String mountpoint;
}

class ServerIntelligenceSnapshot {
  const ServerIntelligenceSnapshot({
    required this.collectedAt,
    required this.host,
    this.hostname,
    this.osName,
    this.osVersion,
    this.kernel,
    this.uptime,
    this.loadAverage,
    this.memory,
    this.disks = const [],
    this.runningServices = const [],
    this.detectedTools = const [],
    this.warnings = const [],
  });

  final DateTime collectedAt;
  final String host;
  final String? hostname;
  final String? osName;
  final String? osVersion;
  final String? kernel;
  final String? uptime;
  final String? loadAverage;
  final ServerMemorySnapshot? memory;
  final List<ServerDiskSnapshot> disks;
  final List<String> runningServices;
  final List<String> detectedTools;
  final List<String> warnings;

  ServerIntelligenceSnapshot copyWith({List<String>? warnings}) => ServerIntelligenceSnapshot(
        collectedAt: collectedAt,
        host: host,
        hostname: hostname,
        osName: osName,
        osVersion: osVersion,
        kernel: kernel,
        uptime: uptime,
        loadAverage: loadAverage,
        memory: memory,
        disks: disks,
        runningServices: runningServices,
        detectedTools: detectedTools,
        warnings: warnings ?? this.warnings,
      );

  /// Görünüm tarafında "alanlar boş mu" kontrolü (masaüstü `snapshotHasMetrics`).
  bool get hasMetrics =>
      hostname != null ||
      kernel != null ||
      osName != null ||
      uptime != null ||
      (memory?.totalBytes != null && memory!.totalBytes != 0) ||
      (memory?.summary != null && memory!.summary!.isNotEmpty) ||
      disks.isNotEmpty;
}

enum ContextSuggestionCategory { diagnostics, service, logs, docker, network }

class ContextCommandSuggestion {
  const ContextCommandSuggestion({
    required this.id,
    required this.label,
    required this.command,
    required this.description,
    required this.category,
  });

  final String id;
  final String label;
  final String command;
  final String description;
  final ContextSuggestionCategory category;
}

class ProcessTreeNode {
  ProcessTreeNode({
    required this.pid,
    required this.ppid,
    required this.cpuPercent,
    required this.memPercent,
    required this.rssKb,
    required this.command,
    List<ProcessTreeNode>? children,
  }) : children = children ?? [];

  final int pid;
  final int ppid;
  final double cpuPercent;
  final double memPercent;
  final int rssKb;
  final String command;
  final List<ProcessTreeNode> children;
}

class ProcessExplorerSnapshot {
  const ProcessExplorerSnapshot({
    required this.collectedAt,
    required this.host,
    required this.roots,
    required this.flatCount,
    required this.warnings,
  });

  final DateTime collectedAt;
  final String host;
  final List<ProcessTreeNode> roots;
  final int flatCount;
  final List<String> warnings;

  ProcessExplorerSnapshot copyWith({List<String>? warnings}) => ProcessExplorerSnapshot(
        collectedAt: collectedAt,
        host: host,
        roots: roots,
        flatCount: flatCount,
        warnings: warnings ?? this.warnings,
      );
}

enum EndpointCheckStatus { ok, degraded, down, unknown, listening }

enum EndpointProbeKind { http, listener }

class EndpointProbeResult {
  const EndpointProbeResult({
    required this.url,
    required this.kind,
    required this.label,
    required this.httpStatus,
    required this.responseMs,
    required this.sslOk,
    required this.status,
    required this.detail,
  });

  final String url;
  final EndpointProbeKind kind;
  final String? label;
  final int? httpStatus;
  final double? responseMs;
  final bool? sslOk;
  final EndpointCheckStatus status;
  final String? detail;
}

class EndpointMonitorSnapshot {
  const EndpointMonitorSnapshot({
    required this.collectedAt,
    required this.host,
    required this.probes,
    required this.warnings,
  });

  final DateTime collectedAt;
  final String host;
  final List<EndpointProbeResult> probes;
  final List<String> warnings;

  EndpointMonitorSnapshot copyWith({List<String>? warnings}) => EndpointMonitorSnapshot(
        collectedAt: collectedAt,
        host: host,
        probes: probes,
        warnings: warnings ?? this.warnings,
      );
}

enum IncidentSignalCategory { service, resource, command, journal }

enum IncidentSeverity { high, medium, low }

class IncidentSignal {
  const IncidentSignal({
    required this.id,
    required this.category,
    required this.severity,
    required this.summary,
    required this.detail,
    required this.at,
  });

  final String id;
  final IncidentSignalCategory category;
  final IncidentSeverity severity;
  final String summary;
  final String? detail;
  final String? at;
}

class IncidentAnalyzerSnapshot {
  const IncidentAnalyzerSnapshot({
    required this.collectedAt,
    required this.host,
    required this.windowLabel,
    required this.signals,
    required this.likelyCauses,
    required this.warnings,
  });

  final DateTime collectedAt;
  final String host;
  final String windowLabel;
  final List<IncidentSignal> signals;
  final List<String> likelyCauses;
  final List<String> warnings;

  IncidentAnalyzerSnapshot copyWith({List<String>? warnings}) => IncidentAnalyzerSnapshot(
        collectedAt: collectedAt,
        host: host,
        windowLabel: windowLabel,
        signals: signals,
        likelyCauses: likelyCauses,
        warnings: warnings ?? this.warnings,
      );
}

/// Zaman çizelgesinden olay analizine geçirilen özet.
class TimelineSummary {
  const TimelineSummary({
    required this.summary,
    required this.detail,
    required this.createdAt,
    required this.type,
  });

  final String summary;
  final String? detail;
  final String createdAt;
  final OperationalTimelineEventType type;
}
