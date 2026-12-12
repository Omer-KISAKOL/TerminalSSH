import 'package:flutter_test/flutter_test.dart';
import 'package:terminal_ssh_mobile/services/ssh_target_parser.dart';

void main() {
  test('ssh root@ornek-sunucu', () {
    final t = parseSshTarget('ssh root@ornek-sunucu')!;
    expect((t.username, t.host, t.port), ('root', 'ornek-sunucu', null));
  });

  test('kullanıcı@host:port', () {
    final t = parseSshTarget('deploy@10.0.0.5:2222')!;
    expect((t.username, t.host, t.port), ('deploy', '10.0.0.5', 2222));
  });

  test('-p ve -l seçenekleri, bilinmeyen bayraklar yok sayılır', () {
    final t = parseSshTarget('ssh -v -i ~/.ssh/key -p 2200 -l admin example.com')!;
    expect((t.username, t.host, t.port), ('admin', 'example.com', 2200));
  });

  test('köşeli parantezli IPv6', () {
    final t = parseSshTarget('root@[::1]:2022')!;
    expect((t.username, t.host, t.port), ('root', '::1', 2022));
  });

  test('yalnızca host kullanıcıyı boş bırakır', () {
    final t = parseSshTarget('ornek-sunucu')!;
    expect((t.username, t.host, t.port), (null, 'ornek-sunucu', null));
  });

  test('geçersiz girdiler null döner', () {
    expect(parseSshTarget(''), isNull);
    expect(parseSshTarget('ssh'), isNull);
    expect(parseSshTarget('root@'), isNull);
    expect(parseSshTarget('host:99999'), isNull);
    expect(parseSshTarget('bad!host'), isNull);
  });
}
