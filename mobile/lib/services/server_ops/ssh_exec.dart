/// SSH exec kanalı üzerinden zaman aşımlı ve çıktı boyutu sınırlı komut çalıştırma.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

/// Tek komutun toplayacağı en fazla bayt (stdout + stderr ayrı ayrı).
const int kServerOpsMaxOutputBytes = 512 * 1024;

class SshExecResult {
  const SshExecResult({
    required this.stdout,
    required this.stderr,
    required this.exitCode,
    required this.timedOut,
    required this.truncated,
  });

  final String stdout;
  final String stderr;
  final int? exitCode;
  final bool timedOut;
  final bool truncated;

  /// Masaüstündeki `${stdout}\n${stderr}` birleşimi.
  String get merged => '$stdout\n$stderr'.trim();
}

/// [command]'ı bir exec kanalında çalıştırır. Zaman aşımında kanal kapatılır ve o ana kadar
/// toplanan çıktı `timedOut: true` ile döner (özel durum fırlatılmaz). Bağlantı/kanal hataları
/// ise istisna olarak yukarı iletilir.
Future<SshExecResult> sshExec(
  SSHClient client,
  String command, {
  Duration timeout = const Duration(seconds: 12),
  int maxBytes = kServerOpsMaxOutputBytes,
}) async {
  final stopwatch = Stopwatch()..start();
  Duration remaining() {
    final left = timeout - stopwatch.elapsed;
    return left.isNegative ? Duration.zero : left;
  }

  final session = await client.execute(command).timeout(timeout);

  final out = BytesBuilder(copy: false);
  final err = BytesBuilder(copy: false);
  var truncated = false;

  Future<void> drain(Stream<Uint8List> stream, BytesBuilder sink) {
    final done = Completer<void>();
    stream.listen(
      (chunk) {
        final room = maxBytes - sink.length;
        if (room <= 0) {
          truncated = true;
          return;
        }
        if (chunk.length > room) {
          sink.add(Uint8List.sublistView(chunk, 0, room));
          truncated = true;
        } else {
          sink.add(chunk);
        }
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      onError: (_) {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    return done.future;
  }

  final stdoutDone = drain(session.stdout, out);
  final stderrDone = drain(session.stderr, err);

  var timedOut = false;
  try {
    await Future.wait([stdoutDone, stderrDone, session.done]).timeout(remaining());
  } on TimeoutException {
    timedOut = true;
    session.close();
  }

  String decode(BytesBuilder b) => utf8.decode(b.takeBytes(), allowMalformed: true);

  return SshExecResult(
    stdout: decode(out),
    stderr: decode(err),
    exitCode: session.exitCode,
    timedOut: timedOut,
    truncated: truncated,
  );
}
