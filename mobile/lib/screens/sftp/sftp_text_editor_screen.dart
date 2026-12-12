import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../services/sftp_service.dart';
import '../../theme/app_theme.dart';
import 'sftp_controller.dart';
import 'sftp_dialogs.dart';

/// Küçük metin dosyalarını görüntüleyip düzenlemek için sade editör.
class SftpTextEditorScreen extends StatefulWidget {
  const SftpTextEditorScreen({super.key, required this.controller, required this.entry});

  final SftpController controller;
  final SftpEntry entry;

  @override
  State<SftpTextEditorScreen> createState() => _SftpTextEditorScreenState();
}

class _SftpTextEditorScreenState extends State<SftpTextEditorScreen> {
  final TextEditingController _text = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final content = await widget.controller.readText(widget.entry.path);
      if (!mounted) return;
      _text.text = content;
      setState(() => _dirty = false);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = describeSftpError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.controller.writeText(widget.entry.path, _text.text);
      if (!mounted) return;
      setState(() => _dirty = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Dosya kaydedildi.'))));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('Kaydedilemedi: {error}', {'error': describeSftpError(error)}))));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _onPop(bool didPop, Object? result) async {
    if (didPop) return;
    final discard = await confirmSftp(
      context,
      title: tr('Kaydedilmemiş değişiklikler'),
      message: tr('Değişiklikler kaydedilmedi. Yine de çıkmak istiyor musunuz?'),
      confirmLabel: tr('Çık'),
      destructive: true,
    );
    if (discard && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: _onPop,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.entry.name, overflow: TextOverflow.ellipsis),
          actions: [
            if (_saving)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
              )
            else
              IconButton(
                tooltip: tr('Kaydet'),
                icon: const Icon(Icons.save_outlined),
                onPressed: _dirty && !_loading && _error == null ? _save : null,
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: AppColors.danger)),
                          const SizedBox(height: 12),
                          OutlinedButton(onPressed: _load, child: Text(tr('Yeniden dene'))),
                        ],
                      ),
                    ),
                  )
                : Padding(
                    padding: const EdgeInsets.all(8),
                    child: TextField(
                      controller: _text,
                      expands: true,
                      maxLines: null,
                      minLines: null,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      autocorrect: false,
                      enableSuggestions: false,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                      onChanged: (_) {
                        if (!_dirty) setState(() => _dirty = true);
                      },
                    ),
                  ),
      ),
    );
  }
}
