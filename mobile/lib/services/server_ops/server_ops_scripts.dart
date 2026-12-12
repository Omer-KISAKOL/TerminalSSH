/// Sunucuda çalıştırılan salt okunur toplama betikleri (masaüstü `*-collector.ts` dosyalarının portu).
library;

/// Betiği `/bin/sh -c '<betik>'` olarak sarar; tek tırnaklar güvenle kaçırılır, böylece
/// kullanıcının giriş kabuğu (bash/zsh/fish) `$` ve satır sonlarına dokunmaz.
String wrapShellScript(String script) {
  final escaped = script.replaceAll("'", r"'\''");
  return "/bin/sh -c '$escaped'";
}

const _intelligenceShell = r'''
echo '===META==='
uname -a 2>/dev/null
hostname 2>/dev/null
echo '===UPTIME==='
uptime 2>/dev/null
echo '===MEM==='
free -b 2>/dev/null
echo '===DISK==='
df -h -P -x tmpfs -x devtmpfs 2>/dev/null | head -n 20
echo '===OS==='
cat /etc/os-release 2>/dev/null | head -n 12
echo '===SERVICES==='
systemctl list-units --type=service --state=running --no-pager --no-legend 2>/dev/null | awk '{print $1}' | head -n 25
echo '===TOOLS==='
for c in docker docker-compose nginx node npm pm2 python3 php mysql mariadb postgres psql redis-server git; do
  command -v "$c" >/dev/null 2>&1 && echo "$c"
done
''';

String buildIntelligenceCommand() => wrapShellScript(_intelligenceShell.trim());

/// Birleşik tarama boş dönerse tek tek çalıştırılan yedek komutlar (bölüm adı -> komut).
const intelligenceFallbackCommands = <(String, List<String>)>[
  (
    'META',
    [
      'uname -a 2>/dev/null || uname 2>/dev/null',
      'hostname 2>/dev/null || uname -n 2>/dev/null',
    ]
  ),
  ('UPTIME', ['uptime 2>/dev/null']),
  ('MEM', ['free -b 2>/dev/null || free 2>/dev/null || cat /proc/meminfo 2>/dev/null | head -n 4']),
  ('DISK', ['df -h -P -x tmpfs -x devtmpfs 2>/dev/null | head -n 20']),
  ('OS', ['cat /etc/os-release 2>/dev/null | head -n 12']),
  (
    'SERVICES',
    [
      r"systemctl list-units --type=service --state=running --no-pager --no-legend 2>/dev/null | awk '{print $1}' | head -n 25"
    ]
  ),
  (
    'TOOLS',
    [r'for c in docker docker-compose nginx node npm pm2 python3 php; do command -v "$c" >/dev/null 2>&1 && echo "$c"; done']
  ),
];

const _processShell = r'''
echo '===PROCESSES==='
ps -eo pid=,ppid=,pcpu=,pmem=,rss=,comm= --sort=-pcpu 2>/dev/null | head -n 80
''';

String buildProcessExplorerCommand() => wrapShellScript(_processShell.trim());

/// `--sort` desteklemeyen (BusyBox/BSD) sistemlerde yedek: sıralamasız `ps`.
const processExplorerPlainFallbackCommand =
    'ps -eo pid=,ppid=,pcpu=,pmem=,rss=,comm= 2>/dev/null | head -n 80';

const endpointProbeUrls = <String>[
  'http://127.0.0.1/',
  'http://127.0.0.1/health',
  'http://127.0.0.1/api/health',
  'http://127.0.0.1/status',
  'http://127.0.0.1:80/',
  'https://127.0.0.1/',
  'https://127.0.0.1:443/',
  'http://127.0.0.1:3000/',
  'http://127.0.0.1:8080/',
  'http://127.0.0.1:8090/',
  'http://127.0.0.1:3005/',
  'http://127.0.0.1:8787/',
];

String _probeLine(String url) {
  final safeUrl = url.replaceAll("'", r"'\''");
  // Not: masaüstündeki `$(curl ... || echo '0|0|0')` biçimi, bağlantı reddinde curl'ün çıktısına
  // `0|0|0` ekleyip satırı bozuyordu; burada hata durumunda çıktı tamamen değiştirilir.
  const curl = r'''out=$(curl -k -s -o /dev/null -w '%{http_code}|%{time_total}|%{ssl_verify_result}' --connect-timeout 2 --max-time 4 "$url" 2>/dev/null) || out='0|0|0'; echo "$out|$url"''';
  return "url='$safeUrl'; $curl";
}

String buildEndpointMonitorCommand() {
  final script = [
    "echo '===LISTENERS==='",
    'ss -tlnH 2>/dev/null | head -n 16',
    "echo '===PROBE_RESULTS==='",
    ...endpointProbeUrls.map(_probeLine),
  ].join('\n').trim();
  return wrapShellScript(script);
}

String buildEndpointProbeCommand(String url) => wrapShellScript(_probeLine(url));

String buildEndpointListenersCommand() => wrapShellScript(
    "echo '===LISTENERS==='; ss -tlnH 2>/dev/null | head -n 16 || netstat -tln 2>/dev/null | head -n 16");

const _incidentShell = r'''
echo '===JOURNAL_ERRORS==='
journalctl -p err..alert -n 25 --no-pager 2>/dev/null || dmesg -T -l err,crit,alert,emerg 2>/dev/null | tail -n 25
echo '===RESOURCE==='
uptime 2>/dev/null
free -b 2>/dev/null | head -n 3
''';

String buildIncidentAnalyzerCommand() => wrapShellScript(_incidentShell.trim());
