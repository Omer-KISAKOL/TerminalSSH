import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'i18n.dart';

/// Ayarlar'daki dil seçici (Türkçe / English).
class LanguageSection extends StatelessWidget {
  const LanguageSection({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: LocaleController.instance,
      builder: (context, _) {
        final current = LocaleController.instance.locale;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.language, color: AppColors.greenSoft, size: 20),
                  const SizedBox(width: 8),
                  Text(tr('Dil'), style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedButton<AppLocale>(
                segments: [
                  for (final locale in AppLocale.values)
                    ButtonSegment(value: locale, label: Text(locale.label)),
                ],
                selected: {current},
                onSelectionChanged: (value) => LocaleController.instance.select(value.first),
              ),
            ],
          ),
        );
      },
    );
  }
}
