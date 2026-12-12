import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../theme/app_theme.dart';
import 'sftp_controller.dart';
import 'sftp_utils.dart';

/// Ekranın altında yükleme/indirme ilerlemesini gösterir.
class SftpTransferBar extends StatelessWidget {
  const SftpTransferBar({super.key, required this.info, required this.onCancel});

  final SftpTransferInfo info;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final fraction = info.fraction;
    final counter = info.count > 1 ? '  (${info.index}/${info.count})' : '';

    return Material(
      color: AppColors.card,
      child: Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${info.title}$counter',
                      style: TextStyle(color: AppColors.text, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      info.currentName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: fraction,
                      minHeight: 5,
                      borderRadius: BorderRadius.circular(3),
                      backgroundColor: AppColors.border,
                      color: AppColors.green,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      info.totalBytes > 0
                          ? '${formatBytes(info.doneBytes)} / ${formatBytes(info.totalBytes)}'
                          : formatBytes(info.doneBytes),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: tr('İptal'),
                icon: Icon(Icons.close, color: AppColors.danger),
                onPressed: onCancel,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
