import 'package:flutter/material.dart';

import '../../i18n/catalog.dart';
import '../../i18n/i18n.dart';
import '../../theme/app_theme.dart';

/// Uyarı rengi (temada ayrı bir uyarı rengi yok).
const Color kOpsWarning = Color(0xFFF59E0B);

Color get kOpsSuccess => AppColors.statusConnected;

String formatBytes(num bytes) {
  if (bytes < 1024) return '${bytes.toInt()} B';
  const units = ['KB', 'MB', 'GB', 'TB', 'PB'];
  var value = bytes / 1024;
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  final text = value >= 100 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  return '${text.replaceAll('.', ',')} ${units[i]}';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// `gg.aa.yyyy ss:dd:ss` (yerel saat).
String formatDateTime(DateTime value) {
  final d = value.toLocal();
  return '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

/// Zaman çizelgesi özeti, kayıt anında Türkçe (kararlı anahtar) saklanır; gösterimde geçerli dile
/// çevrilir. Bilinmeyen metinler (ör. kullanıcı/sunucu verisi) olduğu gibi döner.
String localizeTimelineSummary(String summary) {
  const suggestionPrefix = 'Öneri onaylandı: ';
  if (summary.startsWith(suggestionPrefix)) {
    return tr('Öneri onaylandı: {label}', {
      'label': localizeTimelineSummary(summary.substring(suggestionPrefix.length)),
    });
  }
  return englishCatalog.containsKey(summary) ? tr(summary) : summary;
}

/// Zaman çizelgesi ayrıntısı; yalnızca uygulamanın kendi yazdığı `N işlem` kalıbı çevrilir.
String localizeTimelineDetail(String detail) {
  final match = RegExp(r'^(\d+) işlem$').firstMatch(detail);
  if (match != null) return tr('{count} işlem', {'count': match.group(1)});
  return detail;
}

/// Modül başlığı + açıklama + tara/yenile düğmesi.
class OpsModuleHeader extends StatelessWidget {
  const OpsModuleHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.actionLabel,
    this.onAction,
    this.loading = false,
  });

  final String title;
  final String subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        if (actionLabel != null) ...[
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: loading ? null : onAction,
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: loading
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.green),
                  )
                : Text(actionLabel!),
          ),
        ],
      ],
    );
  }
}

class OpsCard extends StatelessWidget {
  const OpsCard({super.key, required this.child, this.padding = const EdgeInsets.all(12), this.margin});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}

class OpsSectionLabel extends StatelessWidget {
  const OpsSectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: AppColors.textMuted,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// Renkli kenarlıklı bilgi/uyarı/hata kutusu.
class OpsNotice extends StatelessWidget {
  const OpsNotice({super.key, required this.messages, required this.color});

  final List<String> messages;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (messages.isEmpty) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final m in messages)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(m, style: TextStyle(color: AppColors.text, fontSize: 12, height: 1.35)),
            ),
        ],
      ),
    );
  }
}

class OpsEmptyHint extends StatelessWidget {
  const OpsEmptyHint(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.4),
      ),
    );
  }
}

class OpsChip extends StatelessWidget {
  const OpsChip(this.text, {super.key, this.color});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.green;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Text(text, style: TextStyle(color: AppColors.text, fontSize: 11)),
    );
  }
}

class OpsMono extends StatelessWidget {
  const OpsMono(this.text, {super.key, this.size = 12, this.muted = false, this.maxLines});

  final String text;
  final double size;
  final bool muted;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: 'monospace',
        fontSize: size,
        color: muted ? AppColors.textMuted : AppColors.text,
      ),
    );
  }
}
