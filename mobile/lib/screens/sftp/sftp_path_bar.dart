import 'package:flutter/material.dart';

import '../../i18n/i18n.dart';
import '../../theme/app_theme.dart';

class _Crumb {
  const _Crumb(this.label, this.path);
  final String label;
  final String path;
}

List<_Crumb> _crumbsFor(String path) {
  final crumbs = [const _Crumb('/', '/')];
  var current = '';
  for (final part in path.split('/').where((p) => p.isNotEmpty)) {
    current = '$current/$part';
    crumbs.add(_Crumb(part, current));
  }
  return crumbs;
}

/// Geri / ileri / yukarı düğmeleri ve dokunulabilir yol çubuğu.
class SftpPathBar extends StatefulWidget {
  const SftpPathBar({
    super.key,
    required this.path,
    required this.canGoBack,
    required this.canGoForward,
    required this.canGoUp,
    required this.onBack,
    required this.onForward,
    required this.onUp,
    required this.onNavigate,
    required this.onEditPath,
  });

  final String path;
  final bool canGoBack;
  final bool canGoForward;
  final bool canGoUp;
  final VoidCallback onBack;
  final VoidCallback onForward;
  final VoidCallback onUp;
  final ValueChanged<String> onNavigate;
  final VoidCallback onEditPath;

  @override
  State<SftpPathBar> createState() => _SftpPathBarState();
}

class _SftpPathBarState extends State<SftpPathBar> {
  final ScrollController _scroll = ScrollController();

  @override
  void didUpdateWidget(covariant SftpPathBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final crumbs = _crumbsFor(widget.path);

    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        border: Border(bottom: BorderSide(color: AppColors.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: tr('Geri'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_back),
            onPressed: widget.canGoBack ? widget.onBack : null,
          ),
          IconButton(
            tooltip: tr('İleri'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_forward),
            onPressed: widget.canGoForward ? widget.onForward : null,
          ),
          IconButton(
            tooltip: tr('Üst klasör'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_upward),
            onPressed: widget.canGoUp ? widget.onUp : null,
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < crumbs.length; i++) ...[
                    if (i > 1) Icon(Icons.chevron_right, size: 16, color: AppColors.textMuted),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: i == crumbs.length - 1 ? null : () => widget.onNavigate(crumbs[i].path),
                      onLongPress: widget.onEditPath,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                        child: Text(
                          crumbs[i].label,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            fontWeight: i == crumbs.length - 1 ? FontWeight.w700 : FontWeight.w500,
                            color: i == crumbs.length - 1 ? AppColors.text : AppColors.greenSoft,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: tr('Yola git'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.edit_location_alt_outlined),
            onPressed: widget.onEditPath,
          ),
        ],
      ),
    );
  }
}
