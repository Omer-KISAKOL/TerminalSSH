import 'dart:async';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../i18n/i18n.dart';
import '../../models/server_profile.dart';
import '../../services/server_ops/server_ops_features_store.dart';
import '../../services/server_ops/server_ops_models.dart';
import '../../services/server_ops/server_ops_service.dart';
import '../../services/ssh_connector.dart';
import '../../theme/app_theme.dart';
import 'context_command_confirm_dialog.dart';
import 'server_ops_views.dart';

/// Tek bir modülün (Durum, İşlemler, API, Olay) tarama durumu.
class _ModuleState<T> {
  T? data;
  bool loading = false;
  String? error;
}

/// Sunucu merkezi: kendi SSH bağlantısını açar; Durum, Geçmiş, Öneriler, İşlemler, API ve Olay
/// modüllerini sekmelerle sunar. Önerilen bir komut onaylanırsa [onRunCommand] çağrılır ve
/// ekran kendini kapatır.
class ServerOpsScreen extends StatefulWidget {
  const ServerOpsScreen({super.key, required this.profile, this.onRunCommand});

  final ServerProfile profile;
  final void Function(String command)? onRunCommand;

  @override
  State<ServerOpsScreen> createState() => _ServerOpsScreenState();
}

class _ServerOpsScreenState extends State<ServerOpsScreen> {
  final _features = ServerOpsFeaturesStore.instance;

  SSHClient? _client;
  ServerOpsService? _service;
  bool _connecting = true;
  String? _connectError;
  bool _disposed = false;
  int _connectAttempt = 0;

  ServerOpsFeature? _tab;

  final _intel = _ModuleState<ServerIntelligenceSnapshot>();
  final _processes = _ModuleState<ProcessExplorerSnapshot>();
  final _endpoints = _ModuleState<EndpointMonitorSnapshot>();
  final _incident = _ModuleState<IncidentAnalyzerSnapshot>();
  List<OperationalTimelineEvent> _timeline = const [];
  bool _timelineLoading = false;

  Map<ServerOpsFeature, String> get _tabLabels => {
        ServerOpsFeature.intelligence: tr('Durum'),
        ServerOpsFeature.timeline: tr('Geçmiş'),
        ServerOpsFeature.context: tr('Öneriler'),
        ServerOpsFeature.processExplorer: tr('İşlemler'),
        ServerOpsFeature.endpointMonitor: 'API',
        ServerOpsFeature.incidentAnalyzer: tr('Olay'),
      };

  static const _tabIcons = <ServerOpsFeature, IconData>{
    ServerOpsFeature.intelligence: Icons.monitor_heart_outlined,
    ServerOpsFeature.timeline: Icons.history,
    ServerOpsFeature.context: Icons.lightbulb_outline,
    ServerOpsFeature.processExplorer: Icons.account_tree_outlined,
    ServerOpsFeature.endpointMonitor: Icons.network_check,
    ServerOpsFeature.incidentAnalyzer: Icons.report_problem_outlined,
  };

  @override
  void initState() {
    super.initState();
    _features.addListener(_onFeaturesChanged);
    unawaited(_features.load());
    unawaited(_connect());
  }

  @override
  void dispose() {
    _disposed = true;
    _features.removeListener(_onFeaturesChanged);
    _client?.close();
    _client = null;
    super.dispose();
  }

  // -------------------------------------------------------------------------
  // Bağlantı
  // -------------------------------------------------------------------------

  Future<void> _connect() async {
    final attempt = ++_connectAttempt;
    _client?.close();
    _client = null;
    _service = null;

    setState(() {
      _connecting = true;
      _connectError = null;
    });

    SSHClient? client;
    try {
      client = await SshConnector.connect(widget.profile).timeout(const Duration(seconds: 45));
      await _features.load();
    } on SshConnectException catch (e) {
      _failConnect(attempt, e.message);
      return;
    } on TimeoutException {
      _failConnect(attempt, tr('Bağlantı zaman aşımına uğradı.'));
      return;
    } catch (e) {
      _failConnect(
        attempt,
        tr('Bağlantı kurulamadı: {error}', {'error': e.toString().replaceFirst('Exception: ', '')}),
      );
      return;
    }

    if (_disposed || attempt != _connectAttempt) {
      client.close();
      return;
    }

    _client = client;
    _service = ServerOpsService(client: client, profile: widget.profile);
    unawaited(client.done.then<void>((_) => _onConnectionLost(client!), onError: (_) => _onConnectionLost(client!)));

    setState(() {
      _connecting = false;
      _connectError = null;
      _ensureTab();
    });
    _maybeAutoCollect();
  }

  void _failConnect(int attempt, String message) {
    if (_disposed || attempt != _connectAttempt || !mounted) return;
    setState(() {
      _connecting = false;
      _connectError = message;
    });
  }

  void _onConnectionLost(SSHClient client) {
    if (_disposed || !mounted || !identical(client, _client)) return;
    _client = null;
    _service = null;
    setState(() {
      _connectError = tr('Bağlantı koptu.');
    });
  }

  // -------------------------------------------------------------------------
  // Özellik bayrakları / sekmeler
  // -------------------------------------------------------------------------

  void _onFeaturesChanged() {
    if (_disposed || !mounted) return;
    setState(_ensureTab);
    _maybeAutoCollect();
  }

  List<ServerOpsFeature> get _tabs => _features.flags.enabledFeatures;

  void _ensureTab() {
    final tabs = _tabs;
    if (tabs.isEmpty) {
      _tab = null;
    } else if (_tab == null || !tabs.contains(_tab)) {
      _tab = tabs.first;
    }
  }

  void _selectTab(ServerOpsFeature tab) {
    setState(() => _tab = tab);
    _maybeAutoCollect();
  }

  /// Sekme ilk açıldığında verisi yoksa taramayı başlatır (masaüstü ServerOpsPanel davranışı).
  void _maybeAutoCollect() {
    if (_service == null || _tab == null) return;
    switch (_tab!) {
      case ServerOpsFeature.intelligence:
        if (_intel.data == null && !_intel.loading && _intel.error == null) unawaited(_collectIntelligence());
      case ServerOpsFeature.timeline:
        unawaited(_loadTimeline());
      case ServerOpsFeature.context:
        break;
      case ServerOpsFeature.processExplorer:
        if (_processes.data == null && !_processes.loading && _processes.error == null) {
          unawaited(_collectProcesses());
        }
      case ServerOpsFeature.endpointMonitor:
        if (_endpoints.data == null && !_endpoints.loading && _endpoints.error == null) {
          unawaited(_collectEndpoints());
        }
      case ServerOpsFeature.incidentAnalyzer:
        if (_incident.data == null && !_incident.loading && _incident.error == null) {
          unawaited(_collectIncident());
        }
    }
  }

  // -------------------------------------------------------------------------
  // Toplayıcılar
  // -------------------------------------------------------------------------

  Future<void> _run<T>(_ModuleState<T> module, Future<T> Function(ServerOpsService s) task, String failure) async {
    final service = _service;
    if (service == null || module.loading) return;
    setState(() {
      module.loading = true;
      module.error = null;
    });
    try {
      final result = await task(service);
      if (_disposed || !mounted) return;
      setState(() {
        module.data = result;
        module.loading = false;
      });
    } catch (e) {
      if (_disposed || !mounted) return;
      final text = e.toString().replaceFirst('Exception: ', '').trim();
      setState(() {
        module.loading = false;
        module.error = text.isEmpty ? failure : text;
      });
    }
  }

  Future<void> _collectIntelligence() async {
    await _run(_intel, (s) => s.collectIntelligence(), tr('Sunucu taraması başarısız.'));
    unawaited(_loadTimeline(silent: true));
  }

  Future<void> _collectProcesses() async {
    await _run(_processes, (s) => s.collectProcesses(), tr('İşlem listesi alınamadı.'));
    unawaited(_loadTimeline(silent: true));
  }

  Future<void> _collectEndpoints() =>
      _run(_endpoints, (s) => s.collectEndpointMonitor(), tr('Endpoint taraması başarısız.'));

  Future<void> _collectIncident() => _run(_incident, (s) => s.collectIncidentAnalyzer(), tr('Olay analizi başarısız.'));

  Future<void> _loadTimeline({bool silent = false}) async {
    final service = _service;
    if (service == null || _timelineLoading) return;
    if (!silent) setState(() => _timelineLoading = true);
    try {
      final events = await service.listTimeline(limit: 100);
      if (_disposed || !mounted) return;
      setState(() {
        _timeline = events;
        _timelineLoading = false;
      });
    } catch (_) {
      if (_disposed || !mounted) return;
      setState(() => _timelineLoading = false);
    }
  }

  Future<void> _refreshCurrent() {
    switch (_tab) {
      case ServerOpsFeature.intelligence:
        return _collectIntelligence();
      case ServerOpsFeature.timeline:
        return _loadTimeline();
      case ServerOpsFeature.context:
        return _collectIntelligence();
      case ServerOpsFeature.processExplorer:
        return _collectProcesses();
      case ServerOpsFeature.endpointMonitor:
        return _collectEndpoints();
      case ServerOpsFeature.incidentAnalyzer:
        return _collectIncident();
      case null:
        return Future.value();
    }
  }

  // -------------------------------------------------------------------------
  // Öneri onayı
  // -------------------------------------------------------------------------

  Future<void> _reviewSuggestion(ContextCommandSuggestion suggestion) async {
    final confirmed = await showContextCommandConfirmDialog(context, suggestion);
    if (!confirmed || !mounted) return;

    try {
      await _service?.recordSuggestion(suggestion);
    } catch (_) {}
    if (!mounted) return;

    final onRun = widget.onRunCommand;
    if (onRun != null) {
      onRun(suggestion.command);
      if (mounted) Navigator.of(context).maybePop();
    } else {
      await Clipboard.setData(ClipboardData(text: suggestion.command));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Komut panoya kopyalandı.'))),
      );
      unawaited(_loadTimeline(silent: true));
    }
  }

  // -------------------------------------------------------------------------
  // Arayüz
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final connected = _service != null;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Sunucu merkezi'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
            Text(
              '${widget.profile.name} · ${widget.profile.host}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: AppColors.textMuted, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: [
          if (connected && _tab != null)
            IconButton(
              tooltip: tr('Yenile'),
              icon: const Icon(Icons.refresh),
              onPressed: () => unawaited(_refreshCurrent()),
            ),
        ],
      ),
      body: SafeArea(child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_connecting) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: AppColors.green),
            const SizedBox(height: 16),
            Text(tr('{host} sunucusuna bağlanılıyor…', {'host': widget.profile.host}),
                style: TextStyle(color: AppColors.textMuted)),
          ],
        ),
      );
    }

    if (_service == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_off_outlined, size: 40, color: AppColors.textMuted),
              const SizedBox(height: 12),
              Text(_connectError ?? tr('Bağlantı kurulamadı.'), textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => unawaited(_connect()),
                icon: const Icon(Icons.refresh),
                label: Text(tr('Tekrar dene')),
              ),
            ],
          ),
        ),
      );
    }

    final tabs = _tabs;
    if (tabs.isEmpty || _tab == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr('Tüm sunucu modülleri kapalı. Ayarlar → Sunucu araçlarından açabilirsiniz.'),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return Column(
      children: [
        _TabNav(
          tabs: tabs,
          active: _tab!,
          labels: _tabLabels,
          icons: _tabIcons,
          onChanged: _selectTab,
        ),
        Divider(height: 1, color: AppColors.border),
        Expanded(
          child: RefreshIndicator(
            color: AppColors.green,
            backgroundColor: AppColors.card,
            onRefresh: _refreshCurrent,
            child: _buildTab(_tab!),
          ),
        ),
      ],
    );
  }

  Widget _buildTab(ServerOpsFeature tab) {
    switch (tab) {
      case ServerOpsFeature.intelligence:
        return ServerIntelligenceView(
          snapshot: _intel.data,
          loading: _intel.loading,
          error: _intel.error,
          onCollect: () => unawaited(_collectIntelligence()),
        );
      case ServerOpsFeature.timeline:
        return OperationalTimelineView(
          events: _timeline,
          loading: _timelineLoading,
          onRefresh: () => unawaited(_loadTimeline()),
        );
      case ServerOpsFeature.context:
        return ContextSuggestionsView(
          suggestions: _service!.suggestionsFor(_intel.data),
          hasSnapshot: _intel.data != null,
          onReview: (s) => unawaited(_reviewSuggestion(s)),
        );
      case ServerOpsFeature.processExplorer:
        return ProcessExplorerView(
          snapshot: _processes.data,
          loading: _processes.loading,
          error: _processes.error,
          onCollect: () => unawaited(_collectProcesses()),
        );
      case ServerOpsFeature.endpointMonitor:
        return EndpointMonitorView(
          snapshot: _endpoints.data,
          loading: _endpoints.loading,
          error: _endpoints.error,
          onCollect: () => unawaited(_collectEndpoints()),
        );
      case ServerOpsFeature.incidentAnalyzer:
        return IncidentAnalyzerView(
          snapshot: _incident.data,
          loading: _incident.loading,
          error: _incident.error,
          onCollect: () => unawaited(_collectIncident()),
        );
    }
  }
}

/// Yatay kaydırılabilir modül sekmeleri (masaüstü `ServerOpsTabNav` karşılığı).
class _TabNav extends StatelessWidget {
  const _TabNav({
    required this.tabs,
    required this.active,
    required this.labels,
    required this.icons,
    required this.onChanged,
  });

  final List<ServerOpsFeature> tabs;
  final ServerOpsFeature active;
  final Map<ServerOpsFeature, String> labels;
  final Map<ServerOpsFeature, IconData> icons;
  final ValueChanged<ServerOpsFeature> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        itemCount: tabs.length,
        separatorBuilder: (context, i) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final tab = tabs[index];
          final selected = tab == active;
          return Material(
            color: selected ? AppColors.navActive : Colors.transparent,
            shape: StadiumBorder(side: BorderSide(color: selected ? AppColors.green : AppColors.border)),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () => onChanged(tab),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    Icon(icons[tab], size: 16, color: selected ? AppColors.greenSoft : AppColors.textMuted),
                    const SizedBox(width: 6),
                    Text(
                      labels[tab] ?? tab.name,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        color: selected ? AppColors.greenSoft : AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
