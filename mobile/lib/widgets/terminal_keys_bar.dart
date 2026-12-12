import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Mobil klavyede olmayan tuşlar için kaydırılabilir kısayol çubuğu.
class TerminalKeysBar extends StatelessWidget {
  const TerminalKeysBar({
    super.key,
    required this.ctrlActive,
    required this.onToggleCtrl,
    required this.onKey,
    required this.onText,
  });

  final bool ctrlActive;
  final VoidCallback onToggleCtrl;

  /// Özel tuş adı: esc, tab, up, down, left, right, home, end, pageUp, pageDown.
  final void Function(String key) onKey;
  final void Function(String text) onText;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.terminalTabBg,
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        children: [
          _KeyButton(label: 'Esc', onTap: () => onKey('esc')),
          _KeyButton(label: 'Tab', onTap: () => onKey('tab')),
          _KeyButton(label: 'Ctrl', active: ctrlActive, onTap: onToggleCtrl),
          _KeyButton(label: '↑', onTap: () => onKey('up')),
          _KeyButton(label: '↓', onTap: () => onKey('down')),
          _KeyButton(label: '←', onTap: () => onKey('left')),
          _KeyButton(label: '→', onTap: () => onKey('right')),
          _KeyButton(label: 'Home', onTap: () => onKey('home')),
          _KeyButton(label: 'End', onTap: () => onKey('end')),
          _KeyButton(label: 'PgUp', onTap: () => onKey('pageUp')),
          _KeyButton(label: 'PgDn', onTap: () => onKey('pageDown')),
          for (final symbol in const ['/', '-', '|', '~', '_', '\\', '*', '&', ':', '"', '\''])
            _KeyButton(label: symbol, onTap: () => onText(symbol)),
        ],
      ),
    );
  }
}

class _KeyButton extends StatelessWidget {
  const _KeyButton({required this.label, required this.onTap, this.active = false});

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Material(
        color: active ? AppColors.green.withValues(alpha: 0.28) : AppColors.terminalBg,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            constraints: const BoxConstraints(minWidth: 38),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              label,
              style: TextStyle(
                color: active ? AppColors.green : AppColors.greenSoft,
                fontWeight: FontWeight.w600,
                fontSize: 13,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
