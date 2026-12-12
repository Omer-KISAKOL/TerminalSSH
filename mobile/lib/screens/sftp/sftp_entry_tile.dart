import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../services/sftp_service.dart';
import '../../theme/app_theme.dart';
import 'sftp_utils.dart';

class SftpEntryTile extends StatelessWidget {
  const SftpEntryTile({
    super.key,
    required this.entry,
    required this.selected,
    required this.selectionMode,
    required this.onTap,
    required this.onLongPress,
    required this.onMore,
  });

  final SftpEntry entry;
  final bool selected;
  final bool selectionMode;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onMore;

  IconData get _icon {
    if (entry.isDirectory) return Icons.folder;
    if (entry.isSymlink) return entry.linkToDirectory ? Icons.folder_shared_outlined : Icons.link;
    final dot = entry.name.lastIndexOf('.');
    final ext = dot > 0 ? entry.name.substring(dot + 1).toLowerCase() : '';
    switch (ext) {
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'gif':
      case 'webp':
      case 'svg':
        return Icons.image_outlined;
      case 'zip':
      case 'tar':
      case 'gz':
      case 'tgz':
      case 'bz2':
      case 'xz':
      case '7z':
      case 'rar':
        return Icons.archive_outlined;
      case 'sh':
      case 'py':
      case 'js':
      case 'ts':
      case 'json':
      case 'yml':
      case 'yaml':
      case 'conf':
      case 'xml':
      case 'html':
      case 'css':
        return Icons.code;
      case 'log':
      case 'txt':
      case 'md':
        return Icons.description_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFolder = entry.isNavigable;
    final subtitle = [
      if (!isFolder) formatBytes(entry.size),
      formatDate(entry.modifiedAt),
    ].join('  ·  ');

    return Material(
      color: selected ? AppColors.green.withValues(alpha: 0.16) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 40,
                child: selectionMode
                    ? Checkbox(value: selected, onChanged: (_) => onTap())
                    : Icon(_icon, color: isFolder ? AppColors.green : AppColors.textMuted, size: 26),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: AppColors.text,
                        fontWeight: isFolder ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitle,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
                    if (entry.permissions != null)
                      Text(
                        entry.permissions!,
                        style: TextStyle(fontFamily: 'monospace', fontSize: 11, color: AppColors.textMuted),
                      ),
                  ],
                ),
              ),
              if (!selectionMode)
                IconButton(
                  tooltip: tr('İşlemler'),
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.more_vert, color: AppColors.textMuted),
                  onPressed: onMore,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
