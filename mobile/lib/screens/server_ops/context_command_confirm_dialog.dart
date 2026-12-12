import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../services/server_ops/server_ops_models.dart';
import '../../theme/app_theme.dart';

/// Önerilen komutu terminale eklemeden önce onay ister. Onaylanırsa `true` döner.
Future<bool> showContextCommandConfirmDialog(
  BuildContext context,
  ContextCommandSuggestion suggestion,
) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppColors.card,
      title: Text(tr('Komutu onaylıyor musunuz?')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Komut terminale eklenir; Enter\'a basana kadar çalışmaz. Otomatik çalıştırma yapılmaz.'),
              style: TextStyle(color: AppColors.textMuted, fontSize: 13),
            ),
            const SizedBox(height: 14),
            Text(suggestion.label, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(suggestion.description, style: TextStyle(color: AppColors.textMuted, fontSize: 12)),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 160),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.terminalBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.border),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  suggestion.command,
                  style: TextStyle(fontFamily: 'monospace', fontSize: 12, color: AppColors.text),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Vazgeç'))),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr('Terminale ekle'))),
      ],
    ),
  );
  return result ?? false;
}
