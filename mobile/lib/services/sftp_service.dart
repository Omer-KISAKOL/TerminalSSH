import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import '../i18n/i18n.dart';
import '../models/server_profile.dart';
import 'ssh_connector.dart';

/// Metin olarak açılabilecek en büyük dosya boyutu.
const int kSftpMaxTextBytes = 512 * 1024;

enum SftpEntryKind { file, directory, symlink }

/// Uzak dizindeki tek bir öğe.
class SftpEntry {
  const SftpEntry({
    required this.name,
    required this.path,
    required this.kind,
    this.size,
    this.modifiedAt,
    this.mode,
    this.linkToDirectory = false,
  });

  final String name;
  final String path;
  final SftpEntryKind kind;
  final int? size;
  final DateTime? modifiedAt;

  /// Ham mod değeri (tür bitleri dahil).
  final int? mode;

  /// Sembolik bağ bir klasörü gösteriyorsa true.
  final bool linkToDirectory;

  bool get isDirectory => kind == SftpEntryKind.directory;
  bool get isSymlink => kind == SftpEntryKind.symlink;

  /// Üzerine girilebilir mi (klasör ya da klasöre giden bağ).
  bool get isNavigable => isDirectory || (isSymlink && linkToDirectory);

  bool get isHidden => name.startsWith('.');

  /// İzin bitleri (rwx + özel bitler), ör. 0o755.
  int? get permissionBits => mode == null ? null : mode! & 0xFFF;

  /// `drwxr-xr-x` biçiminde izin metni.
  String? get permissions {
    final m = mode;
    if (m == null) return null;
    final type = isDirectory ? 'd' : (isSymlink ? 'l' : '-');
    const flags = 'rwxrwxrwx';
    final buffer = StringBuffer(type);
    for (var i = 0; i < 9; i++) {
      buffer.write((m & (1 << (8 - i))) != 0 ? flags[i] : '-');
    }
    return buffer.toString();
  }
}

/// Aktarım sırasında iptal için kullanılan basit belirteç.
class SftpCancelToken {
  bool _cancelled = false;
  bool get isCancelled => _cancelled;
  void cancel() => _cancelled = true;
}

/// Doğrudan kullanıcıya gösterilecek hazır mesaj taşıyan hata.
class SftpUserException implements Exception {
  const SftpUserException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SftpCancelledException implements Exception {
  const SftpCancelledException();

  @override
  String toString() => tr('İşlem iptal edildi.');
}

/// Kullanıcıya gösterilecek (yerelleştirilmiş) hata metni üretir.
String describeSftpError(Object error) {
  if (error is SshConnectException) return error.message;
  if (error is SftpCancelledException) return tr('İşlem iptal edildi.');
  if (error is SftpUserException) return error.message;
  if (error is SftpStatusError) {
    switch (error.code) {
      case 2:
        return tr('Dosya veya klasör bulunamadı.');
      case 3:
        return tr('İzin reddedildi.');
      case 6:
      case 7:
        return tr('Sunucu bağlantısı koptu.');
      case 8:
        return tr('Bu işlem sunucu tarafından desteklenmiyor.');
      default:
        final message = error.message.trim();
        return message.isEmpty ? tr('Sunucu işlemi reddetti.') : tr('Sunucu hatası: {message}', {'message': message});
    }
  }
  if (error is SftpError) return tr('SFTP hatası: {message}', {'message': error.message});
  if (error is TimeoutException) return tr('Bağlantı zaman aşımına uğradı.');
  if (error is SocketException) return tr('Sunucuya ulaşılamadı: {message}', {'message': error.message});
  if (error is FileSystemException) {
    final detail = error.osError?.message ?? error.message;
    return tr('Yerel dosya hatası: {detail}', {'detail': detail});
  }
  if (error is FormatException) return tr('Dosya metin olarak okunamadı (ikili dosya olabilir).');
  if (error is SSHError) return tr('SSH hatası: {error}', {'error': error});
  return tr('İşlem başarısız: {error}', {'error': error});
}

/// Tek bir SSH bağlantısı üzerinde çalışan SFTP istemcisi.
class SftpService {
  SftpService._(this._client, this._sftp, this.homePath);

  final SSHClient _client;
  final SftpClient _sftp;
  final String homePath;
  bool _closed = false;

  /// Bağlantı kapandığında tamamlanır.
  Future<void> get closed => _client.done;

  static Future<SftpService> connect(ServerProfile profile) async {
    final client = await SshConnector.connect(profile);
    try {
      final sftp = await client.sftp();
      var home = '/';
      try {
        home = await sftp.absolute('.');
      } catch (_) {
        // Ana dizin çözülemezse kök dizinden başla.
      }
      return SftpService._(client, sftp, home.isEmpty ? '/' : home);
    } catch (_) {
      client.close();
      rethrow;
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    // SFTP kanalı, SSH istemcisi kapanınca zaten sonlanır.
    _client.close();
  }

  // ---- Dizin işlemleri ----------------------------------------------------

  Future<List<SftpEntry>> list(String directory) async {
    final names = await _sftp.listdir(directory);
    final entries = await Future.wait(
      names.where((n) => n.filename != '.' && n.filename != '..').map((n) => _toEntry(directory, n)),
    );
    return entries;
  }

  Future<SftpEntry> _toEntry(String directory, SftpName item) async {
    final attr = item.attr;
    final path = joinRemote(directory, item.filename);
    var kind = SftpEntryKind.file;
    var size = attr.size;
    var linkToDirectory = false;

    if (attr.isDirectory) {
      kind = SftpEntryKind.directory;
    } else if (attr.isSymbolicLink) {
      kind = SftpEntryKind.symlink;
      try {
        final target = await _sftp.stat(path);
        linkToDirectory = target.isDirectory;
        if (!linkToDirectory) size = target.size ?? size;
      } catch (_) {
        // Kırık bağ: dosya gibi gösterilir.
      }
    }

    final mtime = attr.modifyTime;
    return SftpEntry(
      name: item.filename,
      path: path,
      kind: kind,
      size: size,
      modifiedAt: mtime == null ? null : DateTime.fromMillisecondsSinceEpoch(mtime * 1000),
      mode: attr.mode?.value,
      linkToDirectory: linkToDirectory,
    );
  }

  Future<bool> exists(String path) async {
    try {
      await _sftp.stat(path, followLink: false);
      return true;
    } on SftpStatusError catch (e) {
      if (e.code == 2) return false;
      rethrow;
    }
  }

  Future<void> mkdir(String path) => _sftp.mkdir(path);

  Future<void> rename(String from, String to) => _sftp.rename(from, to);

  /// İzin bitlerini ayarlar (yalnızca mod; sahip/zaman bilgisi değişmez).
  Future<void> chmod(String path, int bits) {
    return _sftp.setStat(path, SftpFileAttrs(mode: SftpFileMode.value(bits & 0xFFF)));
  }

  /// Dosyayı ya da klasörü siler. Klasörler özyinelemeli silinir; sembolik
  /// bağlar izlenmez, yalnızca bağın kendisi silinir.
  Future<void> delete(SftpEntry entry, {SftpCancelToken? cancel}) async {
    if (entry.isDirectory) {
      await _deleteDirectory(entry.path, cancel);
    } else {
      await _sftp.remove(entry.path);
    }
  }

  Future<void> _deleteDirectory(String path, SftpCancelToken? cancel) async {
    final children = await list(path);
    for (final child in children) {
      if (cancel?.isCancelled ?? false) throw const SftpCancelledException();
      if (child.isDirectory) {
        await _deleteDirectory(child.path, cancel);
      } else {
        await _sftp.remove(child.path);
      }
    }
    await _sftp.rmdir(path);
  }

  // ---- Metin dosyaları ----------------------------------------------------

  Future<String> readText(String path) async {
    final file = await _sftp.open(path);
    try {
      final bytes = await file.readBytes();
      return utf8.decode(bytes);
    } finally {
      await file.close();
    }
  }

  Future<void> writeText(String path, String content) async {
    final file = await _sftp.open(
      path,
      mode: SftpFileOpenMode.write | SftpFileOpenMode.create | SftpFileOpenMode.truncate,
    );
    try {
      await file.writeBytes(Uint8List.fromList(utf8.encode(content)));
    } finally {
      await file.close();
    }
  }

  // ---- Yükleme ------------------------------------------------------------

  static const _uploadBatchBytes = 256 * 1024;

  /// [data] akışını uzak [remotePath] dosyasına yazar (varsa üzerine yazar).
  Future<void> upload(
    Stream<List<int>> data,
    String remotePath, {
    void Function(int bytes)? onBytes,
    SftpCancelToken? cancel,
  }) async {
    final file = await _sftp.open(
      remotePath,
      mode: SftpFileOpenMode.write | SftpFileOpenMode.create | SftpFileOpenMode.truncate,
    );
    var cancelled = false;
    try {
      var offset = 0;
      var buffer = BytesBuilder(copy: false);

      Future<void> flush() async {
        if (buffer.isEmpty) return;
        final chunk = buffer.takeBytes();
        await file.writeBytes(chunk, offset: offset);
        offset += chunk.length;
        onBytes?.call(chunk.length);
        buffer = BytesBuilder(copy: false);
      }

      await for (final part in data) {
        if (cancel?.isCancelled ?? false) {
          cancelled = true;
          break;
        }
        buffer.add(part);
        if (buffer.length >= _uploadBatchBytes) await flush();
      }
      if (!cancelled) {
        if (cancel?.isCancelled ?? false) {
          cancelled = true;
        } else {
          await flush();
        }
      }
    } finally {
      await file.close();
    }

    if (cancelled) {
      try {
        await _sftp.remove(remotePath);
      } catch (_) {}
      throw const SftpCancelledException();
    }
  }

  // ---- İndirme ------------------------------------------------------------

  /// Uzak dosyayı [local] dosyasına indirir.
  Future<void> downloadFile(
    String remotePath,
    File local, {
    void Function(int bytes)? onBytes,
    SftpCancelToken? cancel,
  }) async {
    final remote = await _sftp.open(remotePath);
    final sink = local.openWrite();
    var cancelled = false;
    var sinceFlush = 0;
    try {
      await for (final chunk in remote.read()) {
        if (cancel?.isCancelled ?? false) {
          cancelled = true;
          break;
        }
        sink.add(chunk);
        onBytes?.call(chunk.length);
        sinceFlush += chunk.length;
        if (sinceFlush >= 1024 * 1024) {
          sinceFlush = 0;
          await sink.flush();
        }
      }
    } catch (_) {
      await sink.close().catchError((_) {});
      try {
        await local.delete();
      } catch (_) {}
      rethrow;
    } finally {
      await remote.close();
    }
    await sink.close();

    if (cancelled) {
      try {
        await local.delete();
      } catch (_) {}
      throw const SftpCancelledException();
    }
  }

  /// [entry] öğesini (klasörse içeriğiyle birlikte) [destination] dizinine indirir.
  /// Oluşturulan yerel yolu döndürür.
  Future<String> downloadEntry(
    SftpEntry entry,
    Directory destination, {
    void Function(int bytes)? onBytes,
    SftpCancelToken? cancel,
  }) async {
    final localPath = _uniqueLocalPath(destination.path, entry.name);
    if (entry.isNavigable) {
      final dir = Directory(localPath);
      await dir.create(recursive: true);
      await _downloadTree(entry.path, dir, onBytes, cancel);
    } else {
      await downloadFile(entry.path, File(localPath), onBytes: onBytes, cancel: cancel);
    }
    return localPath;
  }

  Future<void> _downloadTree(
    String remoteDir,
    Directory localDir,
    void Function(int bytes)? onBytes,
    SftpCancelToken? cancel,
  ) async {
    for (final child in await list(remoteDir)) {
      if (cancel?.isCancelled ?? false) throw const SftpCancelledException();
      final target = '${localDir.path}${Platform.pathSeparator}${_safeLocalName(child.name)}';
      if (child.isDirectory) {
        final dir = Directory(target);
        await dir.create(recursive: true);
        await _downloadTree(child.path, dir, onBytes, cancel);
      } else if (!child.isNavigable) {
        await downloadFile(child.path, File(target), onBytes: onBytes, cancel: cancel);
      }
      // Klasöre giden sembolik bağlar döngüyü önlemek için atlanır.
    }
  }

  /// İndirilecek toplam bayt sayısını hesaplar (ilerleme çubuğu için).
  Future<int> measure(SftpEntry entry) async {
    if (!entry.isDirectory) return entry.isNavigable ? 0 : (entry.size ?? 0);
    var total = 0;
    for (final child in await list(entry.path)) {
      total += await measure(child);
    }
    return total;
  }
}

// ---- Yol yardımcıları -----------------------------------------------------

String joinRemote(String base, String name) {
  if (base.endsWith('/')) return '$base$name';
  return '$base/$name';
}

/// Çift eğik çizgileri, `.` ve `..` parçalarını temizler. Yol her zaman `/` ile başlar.
String normalizeRemotePath(String input, {String base = '/'}) {
  var raw = input.trim().replaceAll('\\', '/');
  if (raw.isEmpty) return base;
  if (!raw.startsWith('/')) raw = joinRemote(base, raw);
  final parts = <String>[];
  for (final part in raw.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (parts.isNotEmpty) parts.removeLast();
      continue;
    }
    parts.add(part);
  }
  return '/${parts.join('/')}';
}

String parentRemotePath(String path) {
  final normalized = normalizeRemotePath(path);
  if (normalized == '/') return '/';
  final index = normalized.lastIndexOf('/');
  return index <= 0 ? '/' : normalized.substring(0, index);
}

String _safeLocalName(String name) {
  final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
  return cleaned.isEmpty || cleaned == '.' || cleaned == '..' ? '_' : cleaned;
}

/// Aynı ada sahip yerel dosya varsa `ad (1).uzantı` biçiminde benzersiz yol üretir.
String _uniqueLocalPath(String directory, String remoteName) {
  final name = _safeLocalName(remoteName);
  final sep = Platform.pathSeparator;
  var candidate = '$directory$sep$name';
  if (FileSystemEntity.typeSync(candidate, followLinks: false) == FileSystemEntityType.notFound) {
    return candidate;
  }
  final dot = name.lastIndexOf('.');
  final hasExt = dot > 0;
  final stem = hasExt ? name.substring(0, dot) : name;
  final ext = hasExt ? name.substring(dot) : '';
  var counter = 1;
  do {
    candidate = '$directory$sep$stem ($counter)$ext';
    counter++;
  } while (FileSystemEntity.typeSync(candidate, followLinks: false) != FileSystemEntityType.notFound);
  return candidate;
}
