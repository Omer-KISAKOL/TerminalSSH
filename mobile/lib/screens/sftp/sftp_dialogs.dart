import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../theme/app_theme.dart';
import 'sftp_utils.dart';

/// Tek satırlık ad/yol girdisi. İptalde null döner.
Future<String?> promptSftpText(
  BuildContext context, {
  required String title,
  required String label,
  String initial = '',
  String? confirmLabel,
  String? Function(String value)? validator,
  bool selectStemOnly = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _TextPromptDialog(
      title: title,
      label: label,
      initial: initial,
      confirmLabel: confirmLabel ?? tr('Tamam'),
      validator: validator,
      selectStemOnly: selectStemOnly,
    ),
  );
}

class _TextPromptDialog extends StatefulWidget {
  const _TextPromptDialog({
    required this.title,
    required this.label,
    required this.initial,
    required this.confirmLabel,
    required this.validator,
    required this.selectStemOnly,
  });

  final String title;
  final String label;
  final String initial;
  final String confirmLabel;
  final String? Function(String value)? validator;
  final bool selectStemOnly;

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
    final dot = widget.initial.lastIndexOf('.');
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: widget.selectStemOnly && dot > 0 ? dot : widget.initial.length,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    final error = widget.validator?.call(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(labelText: widget.label, errorText: _error),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('İptal'))),
        FilledButton(onPressed: _submit, child: Text(widget.confirmLabel)),
      ],
    );
  }
}

Future<String?> promptSftpName(
  BuildContext context, {
  required String title,
  String initial = '',
  String? confirmLabel,
  bool selectStemOnly = false,
}) {
  return promptSftpText(
    context,
    title: title,
    label: tr('Ad'),
    initial: initial,
    confirmLabel: confirmLabel,
    validator: validateEntryName,
    selectStemOnly: selectStemOnly,
  );
}

Future<bool> confirmSftp(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('İptal'))),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white)
              : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// rwx onay kutuları ve sekizlik girdiyle izin seçimi. İptalde null döner.
Future<int?> showSftpChmodDialog(
  BuildContext context, {
  required int initialBits,
  required String subject,
}) {
  return showDialog<int>(
    context: context,
    builder: (_) => _ChmodDialog(initialBits: initialBits, subject: subject),
  );
}

class _ChmodDialog extends StatefulWidget {
  const _ChmodDialog({required this.initialBits, required this.subject});

  final int initialBits;
  final String subject;

  @override
  State<_ChmodDialog> createState() => _ChmodDialogState();
}

class _ChmodDialogState extends State<_ChmodDialog> {
  late int _bits = widget.initialBits & 0x1FF;
  late final TextEditingController _octal = TextEditingController(text: permissionsToOctal(_bits));
  String? _error;

  List<String> get _groups => [tr('Sahip'), tr('Grup'), tr('Diğer')];
  List<String> get _perms => [tr('Oku'), tr('Yaz'), tr('Çalıştır')];

  @override
  void dispose() {
    _octal.dispose();
    super.dispose();
  }

  int _mask(int group, int perm) => 1 << (8 - (group * 3 + perm));

  void _toggle(int group, int perm, bool value) {
    setState(() {
      final mask = _mask(group, perm);
      _bits = value ? (_bits | mask) : (_bits & ~mask);
      _octal.text = permissionsToOctal(_bits);
      _error = null;
    });
  }

  void _onOctalChanged(String text) {
    final parsed = parseOctalPermissions(text);
    setState(() {
      if (parsed == null || parsed > 0x1FF) {
        _error = tr('Üç basamaklı sekizlik değer girin (ör. 755).');
      } else {
        _bits = parsed;
        _error = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('İzinleri değiştir')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.subject, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            Table(
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              columnWidths: const {0: FixedColumnWidth(64)},
              children: [
                TableRow(children: [
                  const SizedBox.shrink(),
                  for (final p in _perms) Center(child: Text(p, style: Theme.of(context).textTheme.labelMedium)),
                ]),
                for (var g = 0; g < 3; g++)
                  TableRow(children: [
                    Text(_groups[g]),
                    for (var p = 0; p < 3; p++)
                      Checkbox(
                        value: (_bits & _mask(g, p)) != 0,
                        onChanged: (v) => _toggle(g, p, v ?? false),
                      ),
                  ]),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _octal,
              keyboardType: TextInputType.number,
              maxLength: 3,
              decoration: InputDecoration(labelText: tr('Sekizlik değer'), errorText: _error, counterText: ''),
              style: const TextStyle(fontFamily: 'monospace'),
              onChanged: _onOctalChanged,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('İptal'))),
        FilledButton(
          onPressed: _error == null ? () => Navigator.pop(context, _bits) : null,
          child: Text(tr('Uygula')),
        ),
      ],
    );
  }
}
