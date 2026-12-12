import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import '../models/server_profile.dart';
import '../i18n/i18n.dart';
import '../services/profiles_controller.dart';
import '../services/ssh_target_parser.dart';
import '../services/workspace_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/connect_server_sheet.dart';
import '../widgets/host_card.dart';

class HostsScreen extends StatefulWidget {
  const HostsScreen({
    super.key,
    required this.profiles,
    required this.workspace,
    required this.onSessionOpened,
  });

  final ProfilesController profiles;
  final WorkspaceController workspace;

  /// Yeni sekme açıldığında terminal ekranına geçmek için çağrılır.
  final VoidCallback onSessionOpened;

  @override
  State<HostsScreen> createState() => _HostsScreenState();
}

class _HostsScreenState extends State<HostsScreen> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    widget.profiles.refresh();
  }

  List<ServerProfile> _filtered(List<ServerProfile> profiles) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return profiles;
    return profiles.where((profile) {
      return profile.name.toLowerCase().contains(q) ||
          profile.host.toLowerCase().contains(q) ||
          profile.username.toLowerCase().contains(q);
    }).toList();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _clean(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  void _openSession(ServerProfile profile) {
    widget.workspace.open(profile);
    widget.onSessionOpened();
  }

  /// Kayıtlı kimlik bilgisi eksikse (parola / anahtar / anahtar parolası) bağlanmadan önce sorulur.
  bool _needsCredentials(ServerProfile profile) {
    if (profile.authType == 'privateKey') {
      final key = profile.privateKey ?? '';
      if (key.trim().isEmpty) return true;
      return SSHKeyPair.isEncryptedPem(key) &&
          (profile.passphrase ?? '').isEmpty;
    }
    // Parola kaydı açık ve boşsa parolasız bağlanılır; kaydetmeme seçildiyse parola sorulur.
    return !profile.savePassword && (profile.password ?? '').isEmpty;
  }

  final _quickController = TextEditingController();

  @override
  void dispose() {
    _quickController.dispose();
    super.dispose();
  }

  /// `ssh root@ornek-sunucu` gibi girdiyle kaydetmeden, parolasız hemen bağlanır.
  void _quickConnect(String input) {
    final target = parseSshTarget(input);
    if (target == null) {
      _showMessage(tr('Geçerli bir hedef girin (ör. root@ornek-sunucu).'));
      return;
    }
    final username = target.username ?? 'root';
    final port = target.port ?? 22;
    _quickController.clear();
    FocusScope.of(context).unfocus();
    _openSession(ServerProfile(
      id: 'quick-${DateTime.now().microsecondsSinceEpoch}',
      name: '$username@${target.host}',
      host: target.host,
      port: port,
      username: username,
      authType: 'password',
      savePassword: true,
      savePassphrase: false,
      hasSavedPassword: false,
      hasSavedPassphrase: false,
      hasSavedPrivateKey: false,
    ));
  }

  Future<void> _connect(ServerProfile profile) async {
    var resolved = profile;

    if (_needsCredentials(profile)) {
      final result = await ConnectServerSheet.show(
        context,
        profile: profile,
        mode: ServerSheetMode.connect,
      );
      if (result == null || !mounted) return;
      resolved = result.toProfile(id: profile.id);
    }

    _openSession(resolved);
  }

  Future<void> _addServer() async {
    final result = await ConnectServerSheet.show(context);
    if (result == null || !mounted) return;

    try {
      final created = await widget.profiles.add(
        name: result.name,
        host: result.host,
        port: result.port,
        username: result.username,
        savePassword: result.savePassword,
        password: result.password,
        authType: result.authType,
        savePassphrase: result.savePassphrase,
        passphrase: result.passphrase,
        privateKey: result.privateKey,
      );
      if (!mounted) return;
      _openSession(result.toProfile(id: created.id));
    } catch (error) {
      _showMessage(_clean(error));
    }
  }

  Future<void> _editServer(ServerProfile profile) async {
    final result = await ConnectServerSheet.show(
      context,
      profile: profile,
      mode: ServerSheetMode.edit,
    );
    if (result == null || !mounted) return;

    try {
      await widget.profiles.update(
        profile,
        name: result.name,
        host: result.host,
        port: result.port,
        username: result.username,
        savePassword: result.savePassword,
        password: result.password,
        authType: result.authType,
        savePassphrase: result.savePassphrase,
        passphrase: result.passphrase,
        privateKey: result.privateKey,
      );
      _showMessage(tr('Sunucu güncellendi.'));
    } catch (error) {
      _showMessage(_clean(error));
    }
  }

  Future<void> _deleteServer(ServerProfile profile) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Sunucuyu sil')),
        content: Text(tr(
            '"{name}" sunucusunu silmek istiyor musunuz? Bu işlem geri alınamaz.',
            {'name': profile.name})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr('İptal'))),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr('Sil')),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await widget.profiles.remove(profile);
      widget.workspace.closeForProfile(profile.id);
      _showMessage(tr('Sunucu silindi.'));
    } catch (error) {
      _showMessage(_clean(error));
    }
  }

  void _onAction(ServerProfile profile, HostAction action) {
    switch (action) {
      case HostAction.connect:
        _connect(profile);
      case HostAction.edit:
        _editServer(profile);
      case HostAction.delete:
        _deleteServer(profile);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.profiles,
      builder: (context, _) {
        final controller = widget.profiles;
        final profiles = _filtered(controller.profiles);

        return Scaffold(
          backgroundColor: AppColors.background,
          floatingActionButton: FloatingActionButton(
            tooltip: tr('Sunucu ekle'),
            onPressed: _addServer,
            child: const Icon(Icons.add),
          ),
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: controller.refresh,
              color: AppColors.green,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                      child: Row(
                        children: [
                          Icon(Icons.dns_outlined,
                              color: AppColors.greenSoft, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(tr('Sunucular'),
                                style: Theme.of(context).textTheme.titleLarge),
                          ),
                          IconButton(
                            tooltip: tr('Ada göre sırala'),
                            onPressed: controller.sortByName,
                            icon: Icon(Icons.sort_by_alpha,
                                color: AppColors.greenSoft),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                      child: TextField(
                        controller: _quickController,
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.go,
                        onSubmitted: _quickConnect,
                        style: TextStyle(color: AppColors.text),
                        decoration: InputDecoration(
                          hintText: tr('Hızlı bağlan: root@ornek-sunucu'),
                          prefixIcon:
                              Icon(Icons.bolt, color: AppColors.greenMuted),
                          suffixIcon: IconButton(
                            tooltip: tr('Bağlan'),
                            icon: Icon(Icons.arrow_forward,
                                color: AppColors.greenSoft),
                            onPressed: () =>
                                _quickConnect(_quickController.text),
                          ),
                          filled: true,
                          fillColor: AppColors.card,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 8),
                      child: TextField(
                        onChanged: (value) => setState(() => _query = value),
                        style: TextStyle(color: AppColors.text),
                        decoration: InputDecoration(
                          hintText: tr('Sunucu ara…'),
                          prefixIcon:
                              Icon(Icons.search, color: AppColors.greenMuted),
                          filled: true,
                          fillColor: AppColors.card,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (controller.loading && controller.profiles.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                          child: CircularProgressIndicator(
                              color: AppColors.green)),
                    )
                  else if (controller.error != null &&
                      controller.profiles.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(controller.error!,
                                  textAlign: TextAlign.center),
                              const SizedBox(height: 12),
                              FilledButton(
                                  onPressed: controller.refresh,
                                  child: Text(tr('Tekrar dene'))),
                            ],
                          ),
                        ),
                      ),
                    )
                  else if (profiles.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text(
                          tr('Kayıtlı sunucu bulunamadı.'),
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      sliver: SliverList.separated(
                        itemCount: profiles.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final profile = profiles[index];
                          return HostCard(
                            profile: profile,
                            onTap: () => _connect(profile),
                            onAction: (action) => _onAction(profile, action),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
