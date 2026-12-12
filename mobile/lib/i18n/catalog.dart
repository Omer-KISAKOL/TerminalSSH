import 'en/auth_services.dart';
import 'en/screens_widgets.dart';
import 'en/server_ops.dart';
import 'en/sftp.dart';

/// Anahtar: Türkçe kaynak metin → değer: İngilizce karşılık.
final Map<String, String> englishCatalog = {
  ...enAuthServices,
  ...enScreensWidgets,
  ...enSftp,
  ...enServerOps,
  ..._enCore,
};

const Map<String, String> _enCore = {
  'Dil': 'Language',
  'Parolasız kimlik doğrulama başarısız. Sunucu parola istiyor olabilir; parola girerek tekrar deneyin.':
      'Passwordless authentication failed. The server may require a password; try again with a password.',
  'Parola ile bağlan': 'Connect with password',
  'Parola gerekli': 'Password required',
  'SSH parolası': 'SSH password',
  'Bağlan': 'Connect',
  'İptal': 'Cancel',
  'Geçerli bir hedef girin (ör. root@tso-app).': 'Enter a valid target (e.g. root@tso-app).',
  'Hızlı bağlan: root@tso-app': 'Quick connect: root@tso-app',
  'Adres veya kullanıcı@sunucu': 'Address or user@host',
  'Boş bırakılırsa parolasız denenir': 'If left empty, passwordless login is tried',
};
