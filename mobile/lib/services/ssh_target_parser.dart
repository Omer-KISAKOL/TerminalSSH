/// `ssh root@ornek-sunucu`, `root@host:2222`, `ssh -p 2222 -l root host` gibi girdiyi ayrıştırır.
class SshTarget {
  const SshTarget({required this.host, this.username, this.port});

  final String host;
  final String? username;
  final int? port;
}

final _hostPattern = RegExp(r'^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?$');
final _ipv6Pattern = RegExp(r'^[0-9A-Fa-f:.]+$');

/// Geçerli bir hedef yoksa `null` döner. Anahtar dosyası gibi bilinmeyen seçenekler yok sayılır.
SshTarget? parseSshTarget(String input) {
  var tokens = input.trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
  if (tokens.isEmpty) return null;

  if (tokens.first == 'ssh') tokens = tokens.sublist(1);

  String? user;
  int? port;
  String? target;

  // Değer alan seçenekler: değeri bir sonraki token'dadır.
  const valued = {'-i', '-o', '-F', '-J', '-L', '-R', '-D', '-b', '-c', '-m', '-E', '-S', '-W'};

  for (var i = 0; i < tokens.length; i += 1) {
    final token = tokens[i];

    if (token == '-p' && i + 1 < tokens.length) {
      port = int.tryParse(tokens[i + 1]);
      i += 1;
    } else if (token.startsWith('-p') && token.length > 2) {
      port = int.tryParse(token.substring(2));
    } else if (token == '-l' && i + 1 < tokens.length) {
      user = tokens[i + 1];
      i += 1;
    } else if (valued.contains(token)) {
      i += 1;
    } else if (token.startsWith('-')) {
      continue;
    } else if (target == null) {
      target = token;
    }
  }

  if (target == null) return null;

  final at = target.lastIndexOf('@');
  if (at >= 0) {
    final fromTarget = target.substring(0, at);
    if (fromTarget.isNotEmpty) user = fromTarget;
    target = target.substring(at + 1);
  }

  String host;
  if (target.startsWith('[')) {
    final close = target.indexOf(']');
    if (close < 0) return null;
    host = target.substring(1, close);
    final rest = target.substring(close + 1);
    if (rest.startsWith(':')) port = int.tryParse(rest.substring(1)) ?? port;
    if (!_ipv6Pattern.hasMatch(host)) return null;
  } else {
    final colon = target.lastIndexOf(':');
    // Birden fazla ':' köşeli parantezsiz IPv6'dır; port ayrıştırılmaz.
    if (colon >= 0 && target.indexOf(':') == colon) {
      host = target.substring(0, colon);
      port = int.tryParse(target.substring(colon + 1)) ?? port;
    } else {
      host = target;
    }
    if (!_hostPattern.hasMatch(host) && !(host.contains(':') && _ipv6Pattern.hasMatch(host))) {
      return null;
    }
  }

  if (host.isEmpty) return null;
  if (port != null && (port < 1 || port > 65535)) return null;
  if (user != null && user.isEmpty) user = null;

  return SshTarget(host: host, username: user, port: port);
}
