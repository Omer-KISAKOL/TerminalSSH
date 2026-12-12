import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../services/server_ops/server_ops_features_store.dart';
import '../../theme/app_theme.dart';

/// Ayarlar içine gömülen "Sunucu araçları" bölümü: modül başına aç/kapat anahtarları ve
/// "Hepsini aç / kapat" düğmeleri. Değerler [ServerOpsFeaturesStore] üzerinden kalıcıdır.
class ServerOpsFeaturesSettingsSection extends StatefulWidget {
  const ServerOpsFeaturesSettingsSection({super.key});

  @override
  State<ServerOpsFeaturesSettingsSection> createState() => _ServerOpsFeaturesSettingsSectionState();
}

class _ServerOpsFeaturesSettingsSectionState extends State<ServerOpsFeaturesSettingsSection> {
  final _store = ServerOpsFeaturesStore.instance;

  List<(ServerOpsFeature, String, String)> get _items => [
    (
      ServerOpsFeature.intelligence,
      tr('Durum (Server Intelligence)'),
      tr('Canlı sistem özeti, disk, bellek ve servis taraması.'),
    ),
    (
      ServerOpsFeature.timeline,
      tr('Geçmiş (Operational Timeline)'),
      tr('Bağlantı, komut ve tarama kayıtları (3 gün saklanır).'),
    ),
    (
      ServerOpsFeature.context,
      tr('Öneriler (Context-Aware Terminal)'),
      tr('Sunucuya özel komut önerileri; yalnızca onayla terminale eklenir.'),
    ),
    (
      ServerOpsFeature.processExplorer,
      'Process Explorer',
      tr('Çalışan işlemleri ağaç yapısında CPU/RAM ile listeler.'),
    ),
    (
      ServerOpsFeature.endpointMonitor,
      'Endpoint Monitor',
      tr('Yerel API uçlarının HTTP durumu ve gecikmesini ölçer.'),
    ),
    (
      ServerOpsFeature.incidentAnalyzer,
      'Incident Analyzer',
      tr('Günlük, kaynak ve terminal geçmişini bir araya getirir.'),
    ),
  ];

  @override
  void initState() {
    super.initState();
    _store.addListener(_onChanged);
    _store.load();
  }

  @override
  void dispose() {
    _store.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final flags = _store.flags;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _store.enableAll,
                icon: Icon(Icons.check_circle_outline, size: 18, color: AppColors.statusConnected),
                label: Text(tr('Hepsini aç')),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _store.disableAll,
                icon: Icon(Icons.highlight_off, size: 18, color: AppColors.danger),
                label: Text(tr('Hepsini kapat'), style: TextStyle(color: AppColors.danger)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final (feature, title, description) in _items)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: Material(color: Colors.transparent, child: SwitchListTile(
              value: flags.isEnabled(feature),
              onChanged: (value) => _store.setEnabled(feature, value),
              activeThumbColor: AppColors.green,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              title: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(description, style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
              ),
            )),
          ),
      ],
    );
  }
}
