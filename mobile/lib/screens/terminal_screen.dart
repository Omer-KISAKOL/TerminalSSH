import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../i18n/i18n.dart';
import '../models/server_profile.dart';
import '../services/command_queue.dart';
import '../services/snippet_service.dart';
import '../services/ssh_connector.dart';
import '../services/ssh_service.dart';
import '../theme/app_theme.dart';
import '../theme/terminal_theme.dart';
import '../widgets/snippet_panel.dart';
import '../widgets/terminal_keys_bar.dart';

/// Tek bir SSH oturumunun terminal içeriği. Sekme çubuğunu çalışma alanı çizer;
/// bu widget sekme gizlendiğinde de bağlı kalır (IndexedStack içinde).
class TerminalPanel extends StatefulWidget {
  const TerminalPanel({
    super.key,
    required this.profile,
    this.snippetService,
    this.onOpenFiles,
    this.onOpenServerOps,
  });

  final ServerProfile profile;
  final SnippetService? snippetService;

  /// SFTP dosya yöneticisini açar.
  final void Function(ServerProfile profile)? onOpenFiles;

  /// Sunucu operasyonları ekranını açar; `runCommand` terminale komut yazar.
  final void Function(ServerProfile profile, void Function(String command) runCommand)? onOpenServerOps;

  @override
  State<TerminalPanel> createState() => _TerminalPanelState();
}

class _TerminalPanelState extends State<TerminalPanel> {
  final _terminal = Terminal(maxLines: 10000);
  final _terminalController = TerminalController();
  final _terminalFocus = FocusNode();
  SshService _sshService = SshService();
  late final CommandQueue _queue;
  bool _connecting = true;
  bool _disconnected = false;
  bool _snippetPanelOpen = false;
  bool _ctrlActive = false;
  String? _error;
  bool _passwordMayHelp = false;
  late ServerProfile _profile = widget.profile;

  @override
  void initState() {
    super.initState();
    _queue = CommandQueue(
      // nano/vim gibi alternatif ekran kullanan uygulamalarda girdi kuyruğa alınmaz.
      shouldBypass: () => _terminal.isUsingAltBuffer,
      // Toplu komutlar takip/onay penceresi olmadan sırayla çalışır.
      autoRun: true,
    );
    _queue.bindSend((data) => _sshService.write(data));
    _terminalFocus.addListener(_onTerminalFocusChanged);
    _connect();
  }

  Future<void> _connect() async {
    try {
      _terminal.write('${tr('Bağlanılıyor...')}\r\n');

      await _sshService.connect(
        profile: _profile,
        onOutput: (data) {
          _queue.observeOutput(data);
          _terminal.write(data);
        },
        onDone: () {
          if (!mounted) return;
          _queue.cancel();
          setState(() => _disconnected = true);
        },
        cols: _terminal.viewWidth,
        rows: _terminal.viewHeight,
      );

      _terminal.buffer.clear();
      _terminal.buffer.setCursor(0, 0);

      _terminal.onResize = (width, height, pixelWidth, pixelHeight) {
        _sshService.resizeTerminal(width, height, pixelWidth, pixelHeight);
      };

      _terminal.onOutput = _onTerminalOutput;

      if (mounted) setState(() => _connecting = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _passwordMayHelp = error is SshConnectException && error.passwordMayHelp;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  /// Ctrl tuşu çubuktan "yapışkan" olarak açıldıysa bir sonraki harf kontrol koduna çevrilir.
  void _onTerminalOutput(String data) {
    if (_ctrlActive && data.length == 1) {
      final code = data.toLowerCase().codeUnitAt(0);
      if (code >= 97 && code <= 122) {
        data = String.fromCharCode(code - 96);
      } else if (data == '[') {
        data = '\u001b';
      }
      setState(() => _ctrlActive = false);
    }
    _queue.handleInput(data);
  }

  Future<void> _reconnect() async {
    await _sshService.disconnect();
    _sshService = SshService();
    _queue.cancel();
    _terminal.buffer.clear();
    _terminal.buffer.setCursor(0, 0);

    setState(() {
      _connecting = true;
      _disconnected = false;
      _error = null;
    });

    await _connect();
  }

  /// Parolasız deneme reddedilince parola sorup yeniden bağlanır.
  Future<void> _connectWithPassword() async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Parola gerekli')),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('SSH parolası')),
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('İptal'))),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(tr('Bağlan')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (password == null || password.isEmpty || !mounted) return;
    _profile = _profile.withPassword(password);
    await _reconnect();
  }

  Future<void> _disconnect() async {
    _queue.cancel();
    await _sshService.disconnect();
    if (mounted) setState(() => _disconnected = true);
  }

  void _applySnippet(String content, {required bool appendNewline}) {
    _queue.handleInput(appendNewline ? '$content\n' : content, autoStart: appendNewline);
  }

  /// Sunucu operasyonlarından seçilen komut terminale yazılır ve çalıştırılır.
  void _runCommand(String command) {
    _queue.handleInput('$command\n', autoStart: true);
  }

  /// Terminale dokunulup klavye açıldığında snippet paneli kapanır; ikisi aynı anda
  /// ekranı kaplamasın.
  void _onTerminalFocusChanged() {
    if (_terminalFocus.hasFocus && _snippetPanelOpen && mounted) {
      setState(() => _snippetPanelOpen = false);
    }
  }

  void _toggleSnippets() {
    if (widget.snippetService == null) return;
    final open = !_snippetPanelOpen;
    // Panel açılırken klavyeyi kapat.
    if (open) {
      _terminalFocus.unfocus();
      FocusManager.instance.primaryFocus?.unfocus();
    }
    setState(() => _snippetPanelOpen = open);
  }

  void _sendKey(String name) {
    const keys = {
      'esc': TerminalKey.escape,
      'tab': TerminalKey.tab,
      'up': TerminalKey.arrowUp,
      'down': TerminalKey.arrowDown,
      'left': TerminalKey.arrowLeft,
      'right': TerminalKey.arrowRight,
      'home': TerminalKey.home,
      'end': TerminalKey.end,
      'pageUp': TerminalKey.pageUp,
      'pageDown': TerminalKey.pageDown,
    };
    final key = keys[name];
    if (key != null) _terminal.keyInput(key, ctrl: _ctrlActive);
    if (_ctrlActive) setState(() => _ctrlActive = false);
  }

  void _sendText(String text) {
    _onTerminalOutput(text);
  }

  void _copy() {
    final selection = _terminalController.selection;
    if (selection == null) {
      _toast(tr('Kopyalamak için terminalde metni uzun basarak seçin.'));
      return;
    }
    final text = _terminal.buffer.getText(selection);
    Clipboard.setData(ClipboardData(text: text));
    _terminalController.clearSelection();
    _toast(tr('Kopyalandı.'));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) return;
    _terminal.paste(text);
  }

  void _clear() {
    // Ekranı ve imleç satırını temizleyip kabuğa yeni bir istem çizdirir.
    _terminal.write('\u001b[2J\u001b[3J\u001b[H');
    _queue.handleInput('\u000c');
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 2)));
  }

  @override
  void dispose() {
    _queue.dispose();
    _terminalFocus.removeListener(_onTerminalFocusChanged);
    _terminalFocus.dispose();
    _terminalController.dispose();
    _sshService.disconnect();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snippetService = widget.snippetService;
    final ready = !_connecting && _error == null;

    return LayoutBuilder(builder: (context, constraints) {
      // Klavye açıkken alan daralır; panel kullanılabilir yüksekliğin bir kısmını geçmesin.
      final panelHeight = (constraints.maxHeight * 0.4).clamp(120.0, 360.0);

      return Column(
        children: [
          Expanded(
            child: _connecting
                ? Center(child: CircularProgressIndicator(color: AppColors.green))
                : _error != null
                    ? _ErrorView(
                        message: _error!,
                        onReconnect: _reconnect,
                        onPassword: _passwordMayHelp ? _connectWithPassword : null,
                      )
                    : Container(
                        color: AppColors.terminalBg,
                        child: Column(
                          children: [
                            if (_disconnected)
                              _DisconnectedBanner(onReconnect: _reconnect),
                            Expanded(
                              child: TerminalView(
                                _terminal,
                                controller: _terminalController,
                                focusNode: _terminalFocus,
                                autofocus: false,
                                theme: buildTerminalTheme(),
                                textStyle: greenTerminalStyle,
                                backgroundOpacity: 1,
                              ),
                            ),
                          ],
                        ),
                      ),
          ),
          if (ready && _snippetPanelOpen && snippetService != null)
            SnippetPanel(
              snippetService: snippetService,
              mode: SnippetPanelMode.terminal,
              onApply: _applySnippet,
              compact: true,
              height: panelHeight,
              onClose: () => setState(() => _snippetPanelOpen = false),
            ),
          if (ready && !_disconnected)
            TerminalKeysBar(
              ctrlActive: _ctrlActive,
              onToggleCtrl: () => setState(() => _ctrlActive = !_ctrlActive),
              onKey: _sendKey,
              onText: _sendText,
            ),
          if (ready)
            _TerminalToolbar(
              snippetsOpen: _snippetPanelOpen,
              onOpenSnippets: snippetService == null ? null : _toggleSnippets,
              onOpenFiles: widget.onOpenFiles == null ? null : () => widget.onOpenFiles!(_profile),
              onOpenServerOps: widget.onOpenServerOps == null
                  ? null
                  : () => widget.onOpenServerOps!(_profile, _runCommand),
              onCopy: _copy,
              onPaste: _paste,
              onClear: _clear,
              onReconnect: _reconnect,
              onDisconnect: _disconnected ? null : _disconnect,
            ),
        ],
      );
    });
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onReconnect, this.onPassword});

  final String message;
  final VoidCallback onReconnect;
  final VoidCallback? onPassword;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: AppColors.danger)),
            const SizedBox(height: 16),
            if (onPassword != null) ...[
              FilledButton.icon(
                onPressed: onPassword,
                icon: const Icon(Icons.password),
                label: Text(tr('Parola ile bağlan')),
              ),
              const SizedBox(height: 8),
            ],
            OutlinedButton.icon(
              onPressed: onReconnect,
              icon: const Icon(Icons.refresh),
              label: Text(tr('Yeniden bağlan')),
            ),
          ],
        ),
      ),
    );
  }
}

class _DisconnectedBanner extends StatelessWidget {
  const _DisconnectedBanner({required this.onReconnect});

  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.danger.withValues(alpha: 0.16),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      child: Row(
        children: [
          Icon(Icons.link_off, size: 16, color: AppColors.danger),
          const SizedBox(width: 8),
          Expanded(child: Text(tr('Bağlantı kesildi'), style: TextStyle(color: AppColors.danger))),
          TextButton(onPressed: onReconnect, child: Text(tr('Yeniden bağlan'))),
        ],
      ),
    );
  }
}

class _TerminalToolbar extends StatelessWidget {
  const _TerminalToolbar({
    required this.snippetsOpen,
    required this.onCopy,
    required this.onPaste,
    required this.onClear,
    required this.onReconnect,
    this.onOpenSnippets,
    this.onOpenFiles,
    this.onOpenServerOps,
    this.onDisconnect,
  });

  final bool snippetsOpen;
  final VoidCallback? onOpenSnippets;
  final VoidCallback? onOpenFiles;
  final VoidCallback? onOpenServerOps;
  final VoidCallback onCopy;
  final VoidCallback onPaste;
  final VoidCallback onClear;
  final VoidCallback onReconnect;
  final VoidCallback? onDisconnect;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.terminalTabBg,
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        children: [
          if (onOpenSnippets != null)
            _ToolButton(
              icon: Icons.data_object,
              label: tr('Snippet'),
              active: snippetsOpen,
              onTap: onOpenSnippets!,
            ),
          if (onOpenFiles != null)
            _ToolButton(icon: Icons.folder_outlined, label: tr('Dosyalar'), onTap: onOpenFiles!),
          if (onOpenServerOps != null)
            _ToolButton(icon: Icons.monitor_heart_outlined, label: tr('Sunucu'), onTap: onOpenServerOps!),
          _ToolButton(icon: Icons.copy, label: tr('Kopyala'), onTap: onCopy),
          _ToolButton(icon: Icons.paste, label: tr('Yapıştır'), onTap: onPaste),
          _ToolButton(icon: Icons.cleaning_services_outlined, label: tr('Temizle'), onTap: onClear),
          _ToolButton(icon: Icons.refresh, label: tr('Yeniden bağlan'), onTap: onReconnect),
          if (onDisconnect != null)
            _ToolButton(icon: Icons.link_off, label: tr('Bağlantıyı kes'), onTap: onDisconnect!, danger: true),
        ],
      ),
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.danger : AppColors.green;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: active ? color.withValues(alpha: 0.18) : AppColors.terminalBg,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(icon, size: 16, color: color),
                const SizedBox(width: 6),
                Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
