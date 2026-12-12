import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../services/sftp_service.dart';
import '../../theme/app_theme.dart';
import 'sftp_utils.dart';

enum SftpEntryAction { open, edit, download, rename, chmod, copyPath, select, delete }

enum SftpCreateAction { newFolder, upload }

Future<T?> _showSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: AppColors.card,
    showDragHandle: true,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: builder,
  );
}

class _SheetItem extends StatelessWidget {
  const _SheetItem({required this.icon, required this.label, required this.onTap, this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? AppColors.danger : AppColors.text;
    return ListTile(
      leading: Icon(icon, color: danger ? AppColors.danger : AppColors.textMuted),
      title: Text(label, style: TextStyle(color: color)),
      onTap: onTap,
    );
  }
}

/// Tek öğe için bağlam menüsü.
Future<SftpEntryAction?> showSftpEntrySheet(BuildContext context, SftpEntry entry) {
  return _showSheet<SftpEntryAction>(context, (context) {
    void pick(SftpEntryAction action) => Navigator.pop(context, action);

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.name,
                      style: Theme.of(context).textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (!entry.isNavigable) formatBytes(entry.size),
                      if (entry.permissions != null) entry.permissions!,
                      formatDate(entry.modifiedAt),
                    ].join('  ·  '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            if (entry.isNavigable)
              _SheetItem(icon: Icons.folder_open, label: tr('Aç'), onTap: () => pick(SftpEntryAction.open)),
            if (canOpenAsText(entry))
              _SheetItem(
                  icon: Icons.edit_note,
                  label: tr('Metin olarak görüntüle / düzenle'),
                  onTap: () => pick(SftpEntryAction.edit)),
            _SheetItem(icon: Icons.download, label: tr('İndir'), onTap: () => pick(SftpEntryAction.download)),
            _SheetItem(
                icon: Icons.drive_file_rename_outline,
                label: tr('Yeniden adlandır'),
                onTap: () => pick(SftpEntryAction.rename)),
            _SheetItem(
                icon: Icons.lock_outline, label: tr('İzinleri değiştir'), onTap: () => pick(SftpEntryAction.chmod)),
            _SheetItem(icon: Icons.copy, label: tr('Yolu kopyala'), onTap: () => pick(SftpEntryAction.copyPath)),
            _SheetItem(icon: Icons.check_circle_outline, label: tr('Seç'), onTap: () => pick(SftpEntryAction.select)),
            _SheetItem(
                icon: Icons.delete_outline, label: tr('Sil'), danger: true, onTap: () => pick(SftpEntryAction.delete)),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  });
}

/// FAB menüsü: yeni klasör / yükleme.
Future<SftpCreateAction?> showSftpCreateSheet(BuildContext context) {
  return _showSheet<SftpCreateAction>(context, (context) {
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SheetItem(
            icon: Icons.create_new_folder_outlined,
            label: tr('Yeni klasör'),
            onTap: () => Navigator.pop(context, SftpCreateAction.newFolder),
          ),
          _SheetItem(
            icon: Icons.upload_file,
            label: tr('Dosya yükle'),
            onTap: () => Navigator.pop(context, SftpCreateAction.upload),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  });
}
