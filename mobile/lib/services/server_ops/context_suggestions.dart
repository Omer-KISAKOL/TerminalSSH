/// Sunucuya özel komut önerileri (masaüstü `context-suggestion-engine.ts` portu).
/// Hiçbir komut kendiliğinden çalıştırılmaz; kullanıcı onaylarsa terminale eklenir.
library;

import '../../i18n/i18n.dart';
import 'server_ops_models.dart';

List<ContextCommandSuggestion> buildContextSuggestions(ServerIntelligenceSnapshot? snapshot) {
  final suggestions = <ContextCommandSuggestion>[];
  final tools = (snapshot?.detectedTools ?? const <String>[]).map((t) => t.toLowerCase()).toSet();

  void push(String label, String command, String description, ContextSuggestionCategory category) {
    suggestions.add(ContextCommandSuggestion(
      id: 'ctx-${suggestions.length}',
      label: label,
      command: command,
      description: description,
      category: category,
    ));
  }

  push(
    tr('Disk kullanımı'),
    'df -h -P -x tmpfs -x devtmpfs',
    tr('Bağlı dosya sistemlerinin doluluk oranlarını gösterir.'),
    ContextSuggestionCategory.diagnostics,
  );
  push(
    tr('Bellek durumu'),
    'free -h',
    tr('RAM ve swap kullanımını özetler.'),
    ContextSuggestionCategory.diagnostics,
  );
  push(
    tr('Sistem günlüğü (son 40)'),
    'journalctl -n 40 --no-pager 2>/dev/null || tail -n 40 /var/log/syslog 2>/dev/null',
    tr('Son sistem olaylarını okur; izin yoksa alternatif günlük dener.'),
    ContextSuggestionCategory.logs,
  );
  push(
    tr('Aktif servisler'),
    'systemctl list-units --type=service --state=running --no-pager 2>/dev/null | head -n 30',
    tr('Çalışan systemd servislerini listeler.'),
    ContextSuggestionCategory.service,
  );

  if (tools.contains('docker')) {
    push(
      tr('Docker konteynerleri'),
      r'docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"',
      tr('Çalışan konteynerleri tablo halinde gösterir.'),
      ContextSuggestionCategory.docker,
    );
    push(
      tr('Docker kaynak kullanımı'),
      r'docker stats --no-stream --format "table {{.Name}}\t{{.CPUPerc}}\t{{.MemUsage}}"',
      tr('Anlık CPU ve bellek kullanımını özetler.'),
      ContextSuggestionCategory.docker,
    );
  }

  if (tools.contains('nginx')) {
    push(
      tr('Nginx yapılandırma testi'),
      'sudo nginx -t 2>&1',
      tr('Nginx konfigürasyonunu doğrular (sudo gerekebilir).'),
      ContextSuggestionCategory.service,
    );
    push(
      tr('Nginx durumu'),
      'systemctl status nginx --no-pager 2>/dev/null | head -n 20',
      tr('Nginx servis durumunu gösterir.'),
      ContextSuggestionCategory.service,
    );
  }

  if (tools.contains('pm2')) {
    push(
      tr('PM2 süreç listesi'),
      'pm2 list',
      tr('Node.js süreçlerini PM2 üzerinden listeler.'),
      ContextSuggestionCategory.service,
    );
  }

  if (tools.contains('node')) {
    push(
      tr('Node sürümü'),
      'node -v && npm -v',
      tr('Kurulu Node.js ve npm sürümlerini yazar.'),
      ContextSuggestionCategory.diagnostics,
    );
  }

  push(
    tr('Açık portlar (dinleyen)'),
    'ss -tulpen 2>/dev/null | head -n 25 || netstat -tulpen 2>/dev/null | head -n 25',
    tr('Dinleyen TCP/UDP portlarını listeler.'),
    ContextSuggestionCategory.network,
  );

  return suggestions;
}
