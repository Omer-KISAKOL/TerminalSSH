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
};
