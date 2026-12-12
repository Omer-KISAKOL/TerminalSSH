import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../i18n/i18n.dart';
import '../models/server_profile.dart';
import '../services/ssh_target_parser.dart';
import '../theme/app_theme.dart';
import 'password_field.dart';

enum ServerSheetMode {
  /// Yeni sunucu kaydı oluşturur.
  add,

  /// Kayıtlı sunucuyu düzenler.
  edit,

  /// Kayıtlı parolası olmayan sunucu için yalnızca parola ister.
  connect,
}

class ConnectServerSheet extends StatefulWidget {
  const ConnectServerSheet({
    super.key,
    this.profile,
    this.mode = ServerSheetMode.add,
  });

  final ServerProfile? profile;
  final ServerSheetMode mode;

  static Future<ConnectServerResult?> show(
    BuildContext context, {
    ServerProfile? profile,
    ServerSheetMode mode = ServerSheetMode.add,
  }) {
    return showModalBottomSheet<ConnectServerResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom),
        child: ConnectServerSheet(profile: profile, mode: mode),
      ),
    );
  }

  @override
  State<ConnectServerSheet> createState() => _ConnectServerSheetState();
}

class _ConnectServerSheetState extends State<ConnectServerSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _hostController;
  late final TextEditingController _portController;
  late final TextEditingController _usernameController;
  late final TextEditingController _passwordController;
  late final TextEditingController _privateKeyController;
  late final TextEditingController _passphraseController;
  late bool _savePassword;
  late bool _savePassphrase;
  late String _authType;
  String? _error;

  bool get _connectOnly => widget.mode == ServerSheetMode.connect;

  @override
  void initState() {
    super.initState();
    final profile = widget.profile;
    _nameController = TextEditingController(text: profile?.name ?? '');
    _hostController = TextEditingController(text: profile?.host ?? '');
    _portController = TextEditingController(text: '${profile?.port ?? 22}');
    _usernameController = TextEditingController(text: profile?.username ?? '');
    _passwordController = TextEditingController(text: profile?.password ?? '');
    _privateKeyController =
        TextEditingController(text: profile?.privateKey ?? '');
    _passphraseController =
        TextEditingController(text: profile?.passphrase ?? '');
    _savePassword = profile?.savePassword ?? true;
    _savePassphrase = profile?.savePassphrase ?? false;
    _authType = profile?.authType ?? 'password';
  }

  bool get _isKey => _authType == 'privateKey';

  Future<void> _pickKeyFile() async {
    try {
      final picked = await FilePicker.platform.pickFiles(withData: true);
      final file = picked?.files.single;
      if (file == null) return;
      final bytes = file.bytes ??
          (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (bytes == null) {
        setState(() => _error = tr('Anahtar dosyası okunamadı.'));
        return;
      }
      setState(() {
        _privateKeyController.text =
            utf8.decode(bytes, allowMalformed: true).trim();
        _error = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = tr('Anahtar dosyası okunamadı.'));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _hostController.dispose();
    _portController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _privateKeyController.dispose();
    _passphraseController.dispose();
    super.dispose();
  }

  String get _title {
    switch (widget.mode) {
      case ServerSheetMode.add:
        return tr('Sunucu ekle');
      case ServerSheetMode.edit:
        return tr('Sunucuyu düzenle');
      case ServerSheetMode.connect:
        return tr('Sunucuya bağlan');
    }
  }

  String get _submitLabel {
    switch (widget.mode) {
      case ServerSheetMode.add:
        return tr('Kaydet ve bağlan');
      case ServerSheetMode.edit:
        return tr('Kaydet');
      case ServerSheetMode.connect:
        return tr('Bağlan');
    }
  }

  /// Adres alanına `ssh root@sunucu -p 2222` yapıştırılırsa kullanıcı/adres/port'u ayırır.
  void _applyTarget() {
    final text = _hostController.text.trim();
    if (!text.contains('@') && !text.startsWith('ssh ') && !text.contains(':')) {
      return;
    }
    final target = parseSshTarget(text);
    if (target == null) return;
    _hostController.text = target.host;
    if (target.username != null) _usernameController.text = target.username!;
    if (target.port != null) _portController.text = '${target.port}';
  }

  void _submit() {
    _applyTarget();
    final host = _hostController.text.trim();
    final username = _usernameController.text.trim();
    final port = int.tryParse(_portController.text.trim());

    if (host.isEmpty) {
      setState(() => _error = tr('Adres gerekli.'));
      return;
    }

    if (port == null || port < 1 || port > 65535) {
      setState(() => _error = tr('Port 1-65535 arasında olmalıdır.'));
      return;
    }

    if (username.isEmpty) {
      setState(() => _error = tr('Kullanıcı adı gerekli.'));
      return;
    }

    if (_isKey &&
        _privateKeyController.text.trim().isEmpty &&
        widget.profile?.hasSavedPrivateKey != true) {
      setState(() => _error = tr('Özel anahtar gerekli.'));
      return;
    }

    final name = _nameController.text.trim();

    Navigator.of(context).pop(
      ConnectServerResult(
        name: name.isEmpty ? host : name,
        host: host,
        port: port,
        username: username,
        password: _passwordController.text,
        savePassword: _connectOnly ? false : _savePassword,
        authType: _authType,
        privateKey: _privateKeyController.text.trim(),
        passphrase: _passphraseController.text,
        savePassphrase: _connectOnly ? false : _savePassphrase,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          if (!_connectOnly) ...[
            TextField(
              controller: _nameController,
              decoration: InputDecoration(labelText: tr('Sunucu adı')),
            ),
            const SizedBox(height: 12),
            Focus(
                onFocusChange: (focused) {
                  if (!focused) _applyTarget();
                },
                child: TextField(
                  controller: _hostController,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onSubmitted: (_) => _applyTarget(),
                  decoration: InputDecoration(
                      labelText: tr('Adres veya kullanıcı@sunucu')),
                )),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _portController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Port'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: _usernameController,
                    autocorrect: false,
                    decoration: InputDecoration(labelText: tr('Kullanıcı')),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (!_connectOnly)
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                    value: 'password',
                    label: Text(tr('Parola')),
                    icon: const Icon(Icons.password)),
                ButtonSegment(
                    value: 'privateKey',
                    label: Text(tr('Özel anahtar')),
                    icon: const Icon(Icons.key)),
              ],
              selected: {_authType},
              onSelectionChanged: (value) =>
                  setState(() => _authType = value.first),
            ),
          if (!_connectOnly) const SizedBox(height: 12),
          if (_isKey) ...[
            if (!_connectOnly || _privateKeyController.text.trim().isEmpty) ...[
              TextField(
                controller: _privateKeyController,
                minLines: 3,
                maxLines: 6,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                decoration: InputDecoration(
                  labelText: tr('Özel anahtar (PEM / OpenSSH)'),
                  hintText: widget.mode == ServerSheetMode.edit &&
                          widget.profile?.hasSavedPrivateKey == true
                      ? tr('Boş bırakılırsa mevcut anahtar korunur')
                      : '-----BEGIN OPENSSH PRIVATE KEY-----',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: _pickKeyFile,
                  icon: const Icon(Icons.folder_open),
                  label: Text(tr('Dosyadan seç')),
                ),
              ),
              const SizedBox(height: 12),
            ],
            PasswordField(
              controller: _passphraseController,
              labelText: tr('Anahtar parolası (varsa)'),
              hintText: widget.mode == ServerSheetMode.edit &&
                      widget.profile?.hasSavedPassphrase == true
                  ? tr('Boş bırakılırsa mevcut parola korunur')
                  : null,
            ),
            if (!_connectOnly)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _savePassphrase,
                onChanged: (value) => setState(() => _savePassphrase = value),
                activeThumbColor: AppColors.green,
                title: Text(tr('Anahtar parolasını kaydet')),
              ),
          ] else ...[
            PasswordField(
              controller: _passwordController,
              labelText: tr('SSH parolası'),
              hintText: widget.mode == ServerSheetMode.edit &&
                      widget.profile?.hasSavedPassword == true
                  ? tr('Boş bırakılırsa mevcut parola korunur')
                  : tr('Boş bırakılırsa parolasız denenir'),
            ),
            if (!_connectOnly)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _savePassword,
                onChanged: (value) => setState(() => _savePassword = value),
                activeThumbColor: AppColors.green,
                title: Text(tr('Parolayı kaydet')),
                subtitle: Text(
                  tr('Kapalıysa her bağlantıda parola sorulur.'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: AppColors.danger)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _submit,
            child: Text(_submitLabel),
          ),
        ],
      ),
    );
  }
}

class ConnectServerResult {
  const ConnectServerResult({
    required this.name,
    required this.host,
    required this.port,
    required this.username,
    required this.password,
    required this.savePassword,
    this.authType = 'password',
    this.privateKey = '',
    this.passphrase = '',
    this.savePassphrase = false,
  });

  final String authType;
  final String privateKey;
  final String passphrase;
  final bool savePassphrase;
  final String name;
  final String host;
  final int port;
  final String username;
  final String password;
  final bool savePassword;

  ServerProfile toProfile({String? id}) {
    return ServerProfile(
      id: id ?? 'local-$host-$username',
      name: name,
      host: host,
      port: port,
      username: username,
      authType: authType,
      savePassword: savePassword,
      savePassphrase: savePassphrase,
      hasSavedPassword: password.isNotEmpty,
      hasSavedPassphrase: passphrase.isNotEmpty,
      hasSavedPrivateKey: privateKey.isNotEmpty,
      password: password.isEmpty ? null : password,
      passphrase: passphrase.isEmpty ? null : passphrase,
      privateKey: privateKey.isEmpty ? null : privateKey,
    );
  }
}
