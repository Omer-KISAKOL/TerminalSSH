import '../../i18n/i18n.dart';
import '../../services/sftp_service.dart';

enum SftpSortKey { name, size, modified }

class SftpSort {
  const SftpSort(this.key, this.ascending);

  final SftpSortKey key;
  final bool ascending;

  static const initial = SftpSort(SftpSortKey.name, true);

  /// Aynı anahtar seçilirse yön değişir, yeni anahtar artan başlar.
  SftpSort toggled(SftpSortKey next) {
    if (next == key) return SftpSort(key, !ascending);
    return SftpSort(next, true);
  }
}

String sftpSortLabel(SftpSortKey key) {
  switch (key) {
    case SftpSortKey.name:
      return tr('Ad');
    case SftpSortKey.size:
      return tr('Boyut');
    case SftpSortKey.modified:
      return tr('Tarih');
  }
}

/// Klasörler her zaman üstte; kendi içlerinde seçilen sıralama uygulanır.
List<SftpEntry> sortSftpEntries(Iterable<SftpEntry> entries, SftpSort sort) {
  final factor = sort.ascending ? 1 : -1;
  final list = entries.toList();
  list.sort((a, b) {
    final rank = (a.isNavigable ? 0 : 1) - (b.isNavigable ? 0 : 1);
    if (rank != 0) return rank;

    var primary = 0;
    switch (sort.key) {
      case SftpSortKey.name:
        primary = naturalCompare(a.name, b.name);
      case SftpSortKey.size:
        primary = (a.size ?? -1).compareTo(b.size ?? -1);
      case SftpSortKey.modified:
        primary = (a.modifiedAt?.millisecondsSinceEpoch ?? 0).compareTo(b.modifiedAt?.millisecondsSinceEpoch ?? 0);
    }
    if (primary != 0) return primary * factor;
    return naturalCompare(a.name, b.name);
  });
  return list;
}

/// Büyük/küçük harfe duyarsız, sayıları değerine göre karşılaştıran sıralama.
int naturalCompare(String a, String b) {
  final x = a.toLowerCase();
  final y = b.toLowerCase();
  var i = 0;
  var j = 0;
  while (i < x.length && j < y.length) {
    final cx = x.codeUnitAt(i);
    final cy = y.codeUnitAt(j);
    final dx = cx >= 48 && cx <= 57;
    final dy = cy >= 48 && cy <= 57;
    if (dx && dy) {
      var ei = i;
      while (ei < x.length && x.codeUnitAt(ei) >= 48 && x.codeUnitAt(ei) <= 57) {
        ei++;
      }
      var ej = j;
      while (ej < y.length && y.codeUnitAt(ej) >= 48 && y.codeUnitAt(ej) <= 57) {
        ej++;
      }
      final nx = x.substring(i, ei).replaceFirst(RegExp(r'^0+(?=\d)'), '');
      final ny = y.substring(j, ej).replaceFirst(RegExp(r'^0+(?=\d)'), '');
      if (nx.length != ny.length) return nx.length.compareTo(ny.length);
      final c = nx.compareTo(ny);
      if (c != 0) return c;
      i = ei;
      j = ej;
    } else {
      if (cx != cy) return cx.compareTo(cy);
      i++;
      j++;
    }
  }
  return (x.length - i).compareTo(y.length - j);
}

String formatBytes(num? value) {
  if (value == null) return '—';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = value.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final digits = unit == 0 ? 0 : (size >= 100 ? 0 : (size >= 10 ? 1 : 2));
  var text = size.toStringAsFixed(digits);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
    if (LocaleController.instance.locale == AppLocale.tr) text = text.replaceFirst('.', ',');
  }
  return '$text ${units[unit]}';
}

String formatDate(DateTime? value) {
  if (value == null) return '—';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(value.day)}.${two(value.month)}.${value.year} ${two(value.hour)}:${two(value.minute)}';
}

/// Dosya adı doğrulaması; hata varsa yerelleştirilmiş mesaj döndürür.
String? validateEntryName(String raw) {
  final name = raw.trim();
  if (name.isEmpty) return tr('Ad boş olamaz.');
  if (name == '.' || name == '..') return tr('Geçersiz ad.');
  if (name.contains('/')) return tr('Ad "/" içeremez.');
  if (name.contains('\u0000')) return tr('Ad geçersiz karakter içeriyor.');
  return null;
}

/// `0o755` gibi bir değeri `755` metnine çevirir.
String permissionsToOctal(int bits) => (bits & 0xFFF).toRadixString(8).padLeft(3, '0');

int? parseOctalPermissions(String text) {
  final trimmed = text.trim();
  if (!RegExp(r'^[0-7]{3,4}$').hasMatch(trimmed)) return null;
  return int.parse(trimmed, radix: 8);
}

/// Metin düzenleyiciyle açılabilecek mi (boyut sınırı).
bool canOpenAsText(SftpEntry entry) {
  if (entry.isNavigable) return false;
  final size = entry.size;
  return size != null && size <= kSftpMaxTextBytes;
}
