import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'catalog.dart';

enum AppLocale {
  tr('tr', 'Türkçe'),
  en('en', 'English');

  const AppLocale(this.code, this.label);

  final String code;
  final String label;
}

/// Uygulama dili. Masaüstündeki gibi `tr` / `en`; seçim cihazda saklanır.
class LocaleController extends ChangeNotifier {
  LocaleController._();
  static final LocaleController instance = LocaleController._();

  static const _prefsKey = 'sist-locale';

  AppLocale _locale = AppLocale.tr;
  AppLocale get locale => _locale;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == 'tr' || raw == 'en') {
        _locale = raw == 'en' ? AppLocale.en : AppLocale.tr;
      } else {
        final system = PlatformDispatcher.instance.locale.languageCode.toLowerCase();
        _locale = system == 'en' ? AppLocale.en : AppLocale.tr;
      }
    } catch (_) {
      _locale = AppLocale.tr;
    }
  }

  Future<void> select(AppLocale next) async {
    if (next == _locale) return;
    _locale = next;
    notifyListeners();
    _rebuildAll();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, next.code);
    } catch (_) {
      // Kalıcı yazılamasa da seçim bu oturumda geçerli kalır.
    }
  }

  /// Metinler `tr()` ile global okunduğundan, dil değişince tüm ağacı (durum kaybetmeden)
  /// yeniden çizdirir; böylece açık SSH oturumları bozulmaz.
  void _rebuildAll() {
    void visit(Element element) {
      element.markNeedsBuild();
      element.visitChildren(visit);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(visit);
  }
}

final Set<String> _reportedMissing = <String>{};

/// Türkçe kaynak metni geçerli dile çevirir. Anahtar, Türkçe metnin kendisidir
/// (ör. `tr('Sunucular')`). Değişkenler `{ad}` biçiminde yazılır:
/// `tr('{count} profil içe aktarıldı.', {'count': n})`.
/// İngilizce karşılığı yoksa Türkçe metin gösterilir.
String tr(String turkish, [Map<String, Object?>? params]) {
  var text = turkish;

  if (LocaleController.instance.locale == AppLocale.en) {
    final english = englishCatalog[turkish];
    if (english != null) {
      text = english;
    } else if (kDebugMode && _reportedMissing.add(turkish)) {
      debugPrint('[i18n] İngilizce karşılık eksik: "$turkish"');
    }
  }

  if (params == null || params.isEmpty) return text;

  return text.replaceAllMapped(RegExp(r'\{(\w+)\}'), (match) {
    final value = params[match.group(1)];
    return value == null ? match.group(0)! : '$value';
  });
}
