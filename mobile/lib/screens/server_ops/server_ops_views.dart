import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../services/server_ops/operational_timeline_store.dart';
import '../../services/server_ops/server_ops_models.dart';
import '../../services/server_ops/server_ops_parsers.dart';
import '../../theme/app_theme.dart';
import 'ops_widgets.dart';

/// Her modül görünümü kaydırılabilir bir [ListView] döner; üstteki [RefreshIndicator] ekran
/// tarafından sarılır.
const _listPadding = EdgeInsets.fromLTRB(16, 14, 16, 32);

Widget _gap([double h = 12]) => SizedBox(height: h);

// ---------------------------------------------------------------------------
// Server Intelligence
// ---------------------------------------------------------------------------

class ServerIntelligenceView extends StatelessWidget {
  const ServerIntelligenceView({
    super.key,
    required this.snapshot,
    required this.loading,
    required this.error,
    required this.onCollect,
  });

  final ServerIntelligenceSnapshot? snapshot;
  final bool loading;
  final String? error;
  final VoidCallback onCollect;

  String _memoryText(ServerMemorySnapshot? m) {
    if (m == null) return '—';
    if (m.totalBytes != null && m.totalBytes != 0 && m.usedBytes != null) {
      return '${formatBytes(m.usedBytes!)} / ${formatBytes(m.totalBytes!)}';
    }
    if (m.summary != null && m.summary!.isNotEmpty) return m.summary!;
    return '—';
  }

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      children: [
        OpsModuleHeader(
          title: 'Server Intelligence',
          subtitle: tr('SSH üzerinden canlı sistem verisi (salt okunur tarama).'),
          actionLabel: s == null ? tr('Tara') : tr('Yenile'),
          loading: loading,
          onAction: onCollect,
        ),
        _gap(),
        if (error != null) ...[OpsNotice(messages: [error!], color: AppColors.danger), _gap()],
        if (s == null)
          loading
              ? const _LoadingHint()
              : OpsEmptyHint(tr('Henüz tarama yapılmadı. “Tara” ile gerçek sunucu verisini toplayın.'))
        else ...[
          if (!s.hasMetrics) ...[
            OpsNotice(
              messages: [
                tr('Tarama tamamlandı ama alanlar boş. SSH exec kapalı olabilir; bağlantıyı kontrol edip Yenile deneyin.'),
              ],
              color: AppColors.danger,
            ),
            _gap(),
          ],
          _MetricGrid(items: [
            (tr('Ana makine'), s.hostname ?? '—'),
            (
              tr('İşletim sistemi'),
              s.osName != null ? [s.osName, s.osVersion].whereType<String>().join(' ') : '—',
            ),
            (tr('Çekirdek'), s.kernel ?? '—'),
            (tr('Bellek'), _memoryText(s.memory)),
          ]),
          if (s.uptime != null) ...[
            _gap(),
            OpsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Çalışma süresi'),
                      style: TextStyle(color: AppColors.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  OpsMono(s.uptime!, size: 12),
                  if (s.loadAverage != null) ...[
                    const SizedBox(height: 4),
                    Text(tr('Yük: {load}', {'load': s.loadAverage}), style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
                  ],
                ],
              ),
            ),
          ],
          if (s.disks.isNotEmpty) ...[
            _gap(16),
            OpsSectionLabel(tr('Diskler')),
            for (final disk in s.disks) _DiskTile(disk: disk),
          ],
          if (s.detectedTools.isNotEmpty) ...[
            _gap(16),
            OpsSectionLabel(tr('Algılanan araçlar')),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final t in s.detectedTools) OpsChip(t)]),
          ],
          if (s.runningServices.isNotEmpty) ...[
            _gap(16),
            OpsSectionLabel(tr('Aktif servisler (systemd)')),
            OpsCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final service in s.runningServices)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: OpsMono(service, size: 11, muted: true, maxLines: 1),
                    ),
                ],
              ),
            ),
          ],
          if (s.warnings.isNotEmpty) ...[
            _gap(16),
            OpsNotice(messages: s.warnings, color: s.hasMetrics ? kOpsWarning : AppColors.danger),
          ],
          _gap(12),
          Text(tr('Son tarama: {time}', {'time': formatDateTime(s.collectedAt)}),
              style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ],
      ],
    );
  }
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.items});
  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      const gap = 8.0;
      final width = (constraints.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final (label, value) in items)
            SizedBox(
              width: width,
              child: OpsCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label.toUpperCase(),
                        style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.5)),
                    const SizedBox(height: 4),
                    Text(value,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
            ),
        ],
      );
    });
  }
}

class _DiskTile extends StatelessWidget {
  const _DiskTile({required this.disk});
  final ServerDiskSnapshot disk;

  @override
  Widget build(BuildContext context) {
    final percent = int.tryParse(disk.usePercent.replaceAll('%', ''));
    final color = percent == null
        ? AppColors.green
        : percent >= 90
            ? AppColors.danger
            : percent >= 75
                ? kOpsWarning
                : AppColors.green;
    return OpsCard(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(disk.mountpoint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              ),
              Text(disk.usePercent, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
            ],
          ),
          if (percent != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (percent / 100).clamp(0.0, 1.0),
                minHeight: 5,
                color: color,
                backgroundColor: AppColors.cardMuted,
              ),
            ),
          ],
          const SizedBox(height: 6),
          OpsMono('${disk.used} / ${disk.size}  ·  ${disk.filesystem}', size: 11, muted: true, maxLines: 1),
        ],
      ),
    );
  }
}

class _LoadingHint extends StatelessWidget {
  const _LoadingHint();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Center(child: CircularProgressIndicator(color: AppColors.green)),
    );
  }
}

// ---------------------------------------------------------------------------
// Operational Timeline
// ---------------------------------------------------------------------------

class OperationalTimelineView extends StatelessWidget {
  const OperationalTimelineView({
    super.key,
    required this.events,
    required this.loading,
    required this.onRefresh,
  });

  final List<OperationalTimelineEvent> events;
  final bool loading;
  final VoidCallback onRefresh;

  static String typeLabel(OperationalTimelineEventType t) => switch (t) {
        OperationalTimelineEventType.connect => tr('Bağlantı'),
        OperationalTimelineEventType.disconnect => tr('Kapanış'),
        OperationalTimelineEventType.command => tr('Komut'),
        OperationalTimelineEventType.intelligence => tr('Tarama'),
        OperationalTimelineEventType.suggestion => tr('Öneri'),
      };

  Color _typeColor(OperationalTimelineEventType t) => switch (t) {
        OperationalTimelineEventType.connect => AppColors.statusConnected,
        OperationalTimelineEventType.disconnect => AppColors.textMuted,
        OperationalTimelineEventType.command => AppColors.green,
        OperationalTimelineEventType.intelligence => AppColors.greenSoft,
        OperationalTimelineEventType.suggestion => AppColors.text,
      };

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      children: [
        OpsModuleHeader(
          title: 'Operational Timeline',
          subtitle: tr(
            'Kayıtlar en fazla {days} gün tutulur; süresi dolanlar silinir.',
            {'days': operationalTimelineRetentionDays},
          ),
          actionLabel: tr('Yenile'),
          loading: loading,
          onAction: onRefresh,
        ),
        _gap(),
        if (events.isEmpty)
          OpsEmptyHint(tr('Bu sunucu için son {days} günde kayıt yok.', {'days': operationalTimelineRetentionDays}))
        else
          for (final event in events)
            OpsCard(
              margin: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(localizeTimelineSummary(event.summary),
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 8),
                      OpsChip(typeLabel(event.type), color: _typeColor(event.type)),
                    ],
                  ),
                  if (event.detail != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 96),
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.terminalBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: SingleChildScrollView(child: OpsMono(localizeTimelineDetail(event.detail!), size: 11, muted: true)),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    event.createdAtTime != null ? formatDateTime(event.createdAtTime!) : event.createdAt,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Context suggestions
// ---------------------------------------------------------------------------

class ContextSuggestionsView extends StatelessWidget {
  const ContextSuggestionsView({
    super.key,
    required this.suggestions,
    required this.hasSnapshot,
    required this.onReview,
  });

  final List<ContextCommandSuggestion> suggestions;
  final bool hasSnapshot;
  final void Function(ContextCommandSuggestion suggestion) onReview;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      children: [
        OpsModuleHeader(
          title: 'Context-Aware Terminal',
          subtitle:
              tr('Sunucuya göre önerilen komutlar. Onaylamadan hiçbiri çalıştırılmaz; yalnızca terminale eklenir.'),
        ),
        _gap(),
        if (!hasSnapshot) ...[
          OpsNotice(
            messages: [tr('Daha isabetli öneriler için önce Durum sekmesinden tarama yapın.')],
            color: kOpsWarning,
          ),
          _gap(),
        ],
        if (suggestions.isEmpty)
          OpsEmptyHint(tr('Öneri için önce Durum sekmesinden tarama yapın.'))
        else
          for (final s in suggestions)
            OpsCard(
              margin: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(s.description, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () => onReview(s),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        child: Text(tr('İncele')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.terminalBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: OpsMono(s.command, size: 11, muted: true, maxLines: 3),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Process Explorer
// ---------------------------------------------------------------------------

class ProcessExplorerView extends StatefulWidget {
  const ProcessExplorerView({
    super.key,
    required this.snapshot,
    required this.loading,
    required this.error,
    required this.onCollect,
  });

  final ProcessExplorerSnapshot? snapshot;
  final bool loading;
  final String? error;
  final VoidCallback onCollect;

  @override
  State<ProcessExplorerView> createState() => _ProcessExplorerViewState();
}

class _ProcessExplorerViewState extends State<ProcessExplorerView> {
  final Set<int> _collapsed = {};

  List<(ProcessTreeNode, int)> _flatten(List<ProcessTreeNode> roots) {
    final out = <(ProcessTreeNode, int)>[];
    void walk(ProcessTreeNode node, int depth) {
      out.add((node, depth));
      if (_collapsed.contains(node.pid)) return;
      for (final child in node.children) {
        walk(child, depth + 1);
      }
    }

    for (final root in roots) {
      walk(root, 0);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.snapshot;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      children: [
        OpsModuleHeader(
          title: 'Process Explorer',
          subtitle: tr('İşlem ağacı — CPU, bellek ve RSS (salt okunur).'),
          actionLabel: s == null ? tr('Tara') : tr('Yenile'),
          loading: widget.loading,
          onAction: widget.onCollect,
        ),
        _gap(),
        if (widget.error != null) ...[OpsNotice(messages: [widget.error!], color: AppColors.danger), _gap()],
        if (s == null)
          widget.loading ? const _LoadingHint() : OpsEmptyHint(tr('Listeyi almak için Tara’ya basın.'))
        else ...[
          if (s.warnings.isNotEmpty) ...[OpsNotice(messages: s.warnings, color: kOpsWarning), _gap()],
          if (s.flatCount == 0)
            OpsEmptyHint(tr('İşlem listesi boş. ps komutu veya SSH exec kontrol edin.'))
          else
            OpsCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final (node, depth) in _flatten(s.roots)) _processRow(node, depth),
                ],
              ),
            ),
          _gap(10),
          Text(tr('{count} işlem · Son tarama: {time}', {'count': s.flatCount, 'time': formatDateTime(s.collectedAt)}),
              style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ],
      ],
    );
  }

  Widget _processRow(ProcessTreeNode node, int depth) {
    final hasChildren = node.children.isNotEmpty;
    final collapsed = _collapsed.contains(node.pid);
    final indent = (depth.clamp(0, 8)) * 14.0;
    final cpuColor = node.cpuPercent >= 50
        ? AppColors.danger
        : node.cpuPercent >= 15
            ? kOpsWarning
            : AppColors.text;

    return InkWell(
      onTap: hasChildren
          ? () => setState(() {
                if (collapsed) {
                  _collapsed.remove(node.pid);
                } else {
                  _collapsed.add(node.pid);
                }
              })
          : null,
      child: Padding(
        padding: EdgeInsets.fromLTRB(8 + indent, 6, 10, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 20,
              child: hasChildren
                  ? Icon(collapsed ? Icons.chevron_right : Icons.expand_more, size: 18, color: AppColors.textMuted)
                  : null,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasChildren && collapsed ? '${node.command}  (+${_descendantCount(node)})' : node.command,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'PID ${node.pid}  ·  RSS ${formatBytes(node.rssKb * 1024)}  ·  MEM ${node.memPercent.toStringAsFixed(1)}%',
                    style: TextStyle(color: AppColors.textMuted, fontSize: 11),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${node.cpuPercent.toStringAsFixed(1)}%',
              style: TextStyle(color: cpuColor, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }

  int _descendantCount(ProcessTreeNode node) {
    var count = 0;
    for (final c in node.children) {
      count += 1 + _descendantCount(c);
    }
    return count;
  }
}

// ---------------------------------------------------------------------------
// Endpoint Monitor
// ---------------------------------------------------------------------------

class EndpointMonitorView extends StatelessWidget {
  const EndpointMonitorView({
    super.key,
    required this.snapshot,
    required this.loading,
    required this.error,
    required this.onCollect,
  });

  final EndpointMonitorSnapshot? snapshot;
  final bool loading;
  final String? error;
  final VoidCallback onCollect;

  Color _statusColor(EndpointCheckStatus status) => switch (status) {
        EndpointCheckStatus.ok => kOpsSuccess,
        EndpointCheckStatus.degraded || EndpointCheckStatus.unknown => kOpsWarning,
        EndpointCheckStatus.listening => AppColors.textMuted,
        EndpointCheckStatus.down => AppColors.danger,
      };

  String _statusLabel(EndpointCheckStatus status) =>
      status == EndpointCheckStatus.listening ? tr('Dinliyor') : status.name;

  Widget _probeTile(EndpointProbeResult probe) {
    final isHttp = probe.kind == EndpointProbeKind.http;
    return OpsCard(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_statusLabel(probe.status),
              style: TextStyle(color: _statusColor(probe.status), fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 2),
          Text(
            isHttp ? '${probe.label != null ? '${probe.label} · ' : ''}${probe.url}' : (probe.label ?? probe.url),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 2),
          Text(
            isHttp
                ? 'HTTP ${probe.httpStatus ?? '—'} · ${probe.responseMs != null ? '${probe.responseMs!.toStringAsFixed(0)} ms' : '—'}'
                    '${probe.sslOk != null && probe.url.startsWith('https') ? ' · SSL ${probe.sslOk! ? tr('geçerli') : tr('doğrulanamadı')}' : ''}'
                : probe.url,
            style: TextStyle(color: AppColors.textMuted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final http = s?.probes.where((p) => p.kind == EndpointProbeKind.http).toList() ?? const [];
    final listeners = s?.probes.where((p) => p.kind == EndpointProbeKind.listener).toList() ?? const [];

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      children: [
        OpsModuleHeader(
          title: 'Endpoint Monitor',
          subtitle: tr('HTTP kodu, yanıt süresi ve SSL doğrulama özeti.'),
          actionLabel: s == null ? tr('Tara') : tr('Yenile'),
          loading: loading,
          onAction: onCollect,
        ),
        _gap(),
        if (error != null) ...[OpsNotice(messages: [error!], color: AppColors.danger), _gap()],
        if (s == null)
          loading ? const _LoadingHint() : OpsEmptyHint(tr('Yerel endpoint kontrolü için Tara’ya basın.'))
        else ...[
          if (s.warnings.isNotEmpty) ...[OpsNotice(messages: s.warnings, color: kOpsWarning), _gap()],
          if (!endpointMonitorHasPayload(s))
            OpsEmptyHint(
              tr('Tarama tamamlandı ama sunucudan veri gelmedi. SFTP-only hesap, SSH exec kısıtı veya curl yetkisi olabilir. “Yenile” ile tekrar deneyin.'),
            )
          else ...[
            if (http.isNotEmpty) ...[
              OpsSectionLabel(tr('HTTP yanıtları')),
              for (final p in http) _probeTile(p),
            ] else
              Text(
                tr('HTTP kodu alınamadı; altta dinleyen portlar listeleniyor. curl yüklü değilse yalnızca portlar görünür.'),
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            if (listeners.isNotEmpty) ...[
              _gap(14),
              OpsSectionLabel(tr('Açık portlar')),
              for (final p in listeners) _probeTile(p),
            ],
          ],
          _gap(10),
          Text(tr('Son tarama: {time}', {'time': formatDateTime(s.collectedAt)}),
              style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Incident Analyzer
// ---------------------------------------------------------------------------

class IncidentAnalyzerView extends StatelessWidget {
  const IncidentAnalyzerView({
    super.key,
    required this.snapshot,
    required this.loading,
    required this.error,
    required this.onCollect,
  });

  final IncidentAnalyzerSnapshot? snapshot;
  final bool loading;
  final String? error;
  final VoidCallback onCollect;

  static String _categoryLabel(IncidentSignalCategory c) => switch (c) {
        IncidentSignalCategory.service => tr('servis'),
        IncidentSignalCategory.resource => tr('kaynak'),
        IncidentSignalCategory.command => tr('komut'),
        IncidentSignalCategory.journal => tr('günlük'),
      };

  Color _severityColor(IncidentSeverity s) => switch (s) {
        IncidentSeverity.high => AppColors.danger,
        IncidentSeverity.medium => kOpsWarning,
        IncidentSeverity.low => AppColors.textMuted,
      };

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      children: [
        OpsModuleHeader(
          title: 'Incident Analyzer',
          subtitle: tr('Son saatlerdeki hatalar, kaynak ve terminal sinyalleri.'),
          actionLabel: s == null ? tr('Tara') : tr('Yenile'),
          loading: loading,
          onAction: onCollect,
        ),
        _gap(),
        if (error != null) ...[OpsNotice(messages: [error!], color: AppColors.danger), _gap()],
        if (s == null)
          loading ? const _LoadingHint() : OpsEmptyHint(tr('Olay analizi için Tara’ya basın.'))
        else ...[
          if (s.warnings.isNotEmpty) ...[OpsNotice(messages: s.warnings, color: kOpsWarning), _gap()],
          if (!incidentAnalyzerHasPayload(s))
            OpsEmptyHint(
              tr('Tarama tamamlandı ama sunucudan veri gelmedi. SSH exec kısıtı veya günlük okuma yetkisi olabilir. “Yenile” ile tekrar deneyin.'),
            )
          else ...[
            OpsSectionLabel(tr('Olası nedenler')),
            for (final cause in s.likelyCauses)
              OpsCard(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text(cause, style: const TextStyle(fontSize: 12.5, height: 1.35)),
              ),
            _gap(14),
            OpsSectionLabel(tr('Sinyaller · {window}', {'window': s.windowLabel})),
            for (final signal in s.signals.take(12))
              OpsCard(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(color: _severityColor(signal.severity), shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Text(_categoryLabel(signal.category),
                            style: TextStyle(color: AppColors.textMuted, fontSize: 11.5)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                        signal.category == IncidentSignalCategory.journal
                            ? signal.summary
                            : localizeTimelineSummary(signal.summary),
                        style: const TextStyle(fontSize: 12.5)),
                    if (signal.detail != null && signal.category != IncidentSignalCategory.journal) ...[
                      const SizedBox(height: 3),
                      Text(localizeTimelineDetail(signal.detail!),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: AppColors.textMuted, fontSize: 11.5)),
                    ],
                  ],
                ),
              ),
          ],
          _gap(10),
          Text(tr('Son tarama: {time}', {'time': formatDateTime(s.collectedAt)}),
              style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
        ],
      ],
    );
  }
}
