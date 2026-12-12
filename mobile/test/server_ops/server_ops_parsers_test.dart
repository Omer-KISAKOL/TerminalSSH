import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:terminal_ssh_mobile/services/server_ops/context_suggestions.dart';
import 'package:terminal_ssh_mobile/services/server_ops/operational_timeline_store.dart';
import 'package:terminal_ssh_mobile/services/server_ops/server_ops_features_store.dart';
import 'package:terminal_ssh_mobile/services/server_ops/server_ops_models.dart';
import 'package:terminal_ssh_mobile/services/server_ops/server_ops_parsers.dart';
import 'package:terminal_ssh_mobile/services/server_ops/server_ops_scripts.dart';

void main() {
  group('extractOpsSection', () {
    test('bölümü sonraki başlığa kadar keser', () {
      const raw = '===A===\nx\ny\n===B===\nz';
      expect(extractOpsSection(raw, 'A'), 'x\ny');
      expect(extractOpsSection(raw, 'B'), 'z');
      expect(extractOpsSection(raw, 'C'), '');
    });

    test('CRLF kabul eder', () {
      expect(extractOpsSection('===A===\r\nx\r\n===B===\r\n', 'A'), 'x');
    });
  });

  group('intelligence', () {
    const raw = '''
===META===
Linux box 6.1.0-18-amd64 #1 SMP x86_64 GNU/Linux
box
===UPTIME===
 10:00:01 up 3 days,  2:11,  1 user,  load average: 0.10, 0.20, 0.30
===MEM===
              total        used        free      shared  buff/cache   available
Mem:     8000000000  2000000000  3000000000    10000000  3000000000  5500000000
Swap:             0           0           0
===DISK===
Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1        40G   12G   26G  32% /
/dev/sdb1       100G   90G  5.0G  95% /mnt/my data
===OS===
PRETTY_NAME="Debian GNU/Linux 12 (bookworm)"
VERSION_ID="12"
===SERVICES===
ssh.service
nginx.service
===TOOLS===
docker
nginx
''';

    test('tüm bölümleri ayrıştırır', () {
      final s = parseIntelligenceOutput('1.2.3.4', raw);
      expect(s.kernel, startsWith('Linux box'));
      expect(s.hostname, 'box');
      expect(s.osName, 'Debian GNU/Linux 12 (bookworm)');
      expect(s.osVersion, '12');
      expect(s.loadAverage, '0.10, 0.20, 0.30');
      expect(s.memory!.totalBytes, 8000000000);
      expect(s.memory!.usedBytes, 2000000000);
      expect(s.memory!.availableBytes, 5500000000);
      expect(s.disks, hasLength(2));
      expect(s.disks[1].mountpoint, '/mnt/my data');
      expect(s.runningServices, ['ssh.service', 'nginx.service']);
      expect(s.detectedTools, ['docker', 'nginx']);
      expect(s.warnings, isEmpty);
      expect(intelligenceHasPayload(s), isTrue);
    });

    test('boş çıktı uyarı üretir', () {
      final s = parseIntelligenceOutput('h', '');
      expect(intelligenceHasPayload(s), isFalse);
      expect(s.warnings, isNotEmpty);
    });

    test('önerilere algılanan araçlar yansır', () {
      final s = parseIntelligenceOutput('h', raw);
      final labels = buildContextSuggestions(s).map((e) => e.label).toList();
      expect(labels, contains('Docker konteynerleri'));
      expect(labels, contains('Nginx durumu'));
      expect(labels, isNot(contains('PM2 süreç listesi')));
      expect(buildContextSuggestions(null), hasLength(5));
    });
  });

  group('process explorer', () {
    test('ağaç kurar ve CPU\'ya göre sıralar', () {
      const raw = '''
===PROCESSES===
1 0 0.0 0.1 1000 systemd
200 1 5.5 1.0 2048 sshd
201 200 0.5 0.2 512 sshd-session
300 1 12,5 3.0 4096 node
''';
      final s = parseProcessExplorerOutput('h', raw);
      expect(s.flatCount, 4);
      expect(s.roots, hasLength(1));
      final children = s.roots.single.children;
      expect(children.map((c) => c.pid), [300, 200]);
      expect(children.first.cpuPercent, 12.5);
      expect(children[1].children.single.pid, 201);
    });

    test('boş liste uyarı ekler', () {
      final s = parseProcessExplorerOutput('h', '');
      expect(processExplorerHasPayload(s), isFalse);
      expect(s.warnings, hasLength(1));
    });
  });

  group('endpoint monitor', () {
    test('http ve dinleyicileri birleştirir', () {
      const raw = '''
===LISTENERS===
LISTEN 0 4096 0.0.0.0:22 0.0.0.0:*
LISTEN 0 511 0.0.0.0:80 0.0.0.0:*
LISTEN 0 128 127.0.0.1:3005 0.0.0.0:*
===PROBE_RESULTS===
200|0.012|0|http://127.0.0.1/
000|0.000|0
0|0|0|http://127.0.0.1:8080/
503|0.5|1|http://127.0.0.1:3005/
''';
      final s = parseEndpointMonitorOutput('h', raw);
      final urls = s.probes.map((p) => p.url).toList();
      expect(urls, [
        'http://127.0.0.1/',
        'http://127.0.0.1:3005/',
        'http://127.0.0.1:8080/',
        'tcp://127.0.0.1:22',
      ]);
      expect(s.probes[0].status, EndpointCheckStatus.ok);
      expect(s.probes[0].label, 'HTTP');
      expect(s.probes[0].responseMs, closeTo(12, 0.001));
      expect(s.probes[1].status, EndpointCheckStatus.down);
      expect(s.probes[1].sslOk, isTrue);
      expect(s.probes[2].status, EndpointCheckStatus.down);
      expect(s.probes[2].detail, 'HTTP yanıtı alınamadı');
      expect(s.probes[3].kind, EndpointProbeKind.listener);
      expect(s.probes[3].label, 'SSH');
    });

    test('yavaş yanıt degraded olur', () {
      final s = parseEndpointMonitorOutput('h', '===PROBE_RESULTS===\n200|3.1|0|http://127.0.0.1/');
      expect(s.probes.single.status, EndpointCheckStatus.degraded);
    });

    test('port yardımcıları', () {
      expect(portFromProbeUrl('https://127.0.0.1/'), 443);
      expect(portFromProbeUrl('http://127.0.0.1/health'), 80);
      expect(portFromProbeUrl('tcp://127.0.0.1:99'), 99);
      expect(portFromProbeUrl('http://example.com'), isNull);
      expect(isLikelyHttpProbePort(22), isFalse);
      expect(isLikelyHttpProbePort(3000), isTrue);
    });

    test('httpProbePortsForSnapshot varsayılan + dinleyici, en fazla 10', () {
      final s = parseEndpointMonitorOutput('h', '===LISTENERS===\nLISTEN 0 1 0.0.0.0:9000 x\nLISTEN 0 1 0.0.0.0:22 x');
      final ports = httpProbePortsForSnapshot(s);
      expect(ports, [80, 443, 3005, 8090, 8787, 8080, 3000, 9000]);
    });
  });

  group('incident analyzer', () {
    test('günlük, kaynak ve zaman çizelgesi sinyalleri', () {
      const raw = '''
===JOURNAL_ERRORS===
Dec 12 sshd: fatal: something broke
Dec 12 app: permission denied
Dec 12 kernel: just a notice
===RESOURCE===
 10:00 up 1 day, load average: 4.20, 1.00, 0.50
              total        used
''';
      final s = buildIncidentAnalyzerSnapshot(
        host: 'h',
        raw: raw,
        timelineSummaries: const [
          TimelineSummary(
            summary: 'Komut hata verdi',
            detail: null,
            createdAt: '2026-12-12T10:00:00Z',
            type: OperationalTimelineEventType.command,
          ),
        ],
      );
      expect(s.signals.map((e) => e.severity).take(3),
          [IncidentSeverity.high, IncidentSeverity.medium, IncidentSeverity.low]);
      expect(s.signals.any((e) => e.id == 'resource-load' && e.severity == IncidentSeverity.high), isTrue);
      expect(s.likelyCauses, hasLength(3));
      expect(incidentAnalyzerHasPayload(s), isTrue);
    });

    test('sinyal yoksa genel neden döner', () {
      final s = buildIncidentAnalyzerSnapshot(host: 'h', raw: '', timelineSummaries: const []);
      expect(incidentAnalyzerHasPayload(s), isFalse);
      expect(s.likelyCauses.single, contains('Belirgin'));
    });
  });

  group('scripts', () {
    test('tek tırnaklar kaçırılır', () {
      expect(wrapShellScript("echo 'a'"), r"""/bin/sh -c 'echo '\''a'\'''""");
    });

    test('sarılan betik kabukta aynen çalışır', () async {
      final result = await Process.run('/bin/sh', ['-c', wrapShellScript('''printf '%s' "it's \$((1+2))"''')]);
      expect(result.stdout, "it's 3");
    });

    test('komutlar /bin/sh -c ile sarılır ve bölüm başlıklarını içerir', () {
      expect(buildIntelligenceCommand(), startsWith("/bin/sh -c '"));
      expect(buildIntelligenceCommand(), contains('===MEM==='));
      expect(buildProcessExplorerCommand(), contains('===PROCESSES==='));
      expect(buildEndpointMonitorCommand(), contains('===PROBE_RESULTS==='));
      expect(buildIncidentAnalyzerCommand(), contains('===JOURNAL_ERRORS==='));
    });
  });

  group('timeline store', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('ekler, sunucuya göre filtreler ve yeniden eskiye sıralar', () async {
      final store = OperationalTimelineStore.instance;
      await store.append(
          serverKey: 'profile:a', host: 'h', type: OperationalTimelineEventType.intelligence, summary: 'bir');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await store.append(
          serverKey: 'profile:a',
          host: 'h',
          type: OperationalTimelineEventType.suggestion,
          summary: 'iki',
          detail: '  ls  ');
      await store.append(
          serverKey: 'profile:b', host: 'h', type: OperationalTimelineEventType.connect, summary: 'başka');

      final list = await store.list('profile:a');
      expect(list.map((e) => e.summary), ['iki', 'bir']);
      expect(list.first.detail, 'ls');
      expect(list.last.detail, isNull);
    });

    test('3 günden eski kayıtlar silinir', () async {
      final old = DateTime.now().toUtc().subtract(const Duration(days: 4)).toIso8601String();
      final fresh = DateTime.now().toUtc().toIso8601String();
      SharedPreferences.setMockInitialValues({
        'sist_operational_timeline_v1':
            '[{"id":"1","serverKey":"k","host":"h","type":"command","summary":"eski","createdAt":"$old"},'
                '{"id":"2","serverKey":"k","host":"h","type":"command","summary":"yeni","createdAt":"$fresh"}]',
      });
      final store = OperationalTimelineStore.instance;
      expect(await store.purgeExpired(), 1);
      expect((await store.list('k')).single.summary, 'yeni');
    });

    test('buildServerKey', () {
      expect(buildServerKey(host: 'h', port: 22, username: 'u', profileId: 'p'), 'profile:p');
      expect(buildServerKey(host: 'h', port: 22, username: 'u'), 'host:h:22:u');
    });
  });

  group('features store', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('varsayılan hepsi açık; değişiklik kalıcı', () async {
      final store = ServerOpsFeaturesStore.instance;
      await store.load();
      expect(store.flags.enabledFeatures, ServerOpsFeature.values);

      await store.setEnabled(ServerOpsFeature.timeline, false);
      await store.load();
      expect(store.flags.timeline, isFalse);
      expect(store.flags.intelligence, isTrue);

      await store.disableAll();
      await store.load();
      expect(store.flags.enabledFeatures, isEmpty);

      await store.enableAll();
      await store.load();
      expect(store.flags.enabledFeatures, hasLength(6));
    });
  });
}
