// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../theme/app_theme.dart';
import '../../view_models/app_section.dart';
import 'settings_parts.dart';

class AppearanceCard extends StatelessWidget {
  const AppearanceCard({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) => SettingsCard(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        title: CardTitle(icon: Icons.palette_outlined, title: context.tr('SettingsAppearanceSection')),
        children: [
          SettingText(title: context.tr('Language'), hint: context.tr('SettingsLanguageHint')),
          Choices(
            [for (final language in Localizer.languages) (language.code, language.nativeName)],
            selected: vm.language,
            onChanged: vm.changeLanguage,
          ),
          const SizedBox(height: Gaps.large),
          SettingText(title: context.tr('Theme'), hint: context.tr('SettingsThemeHint')),
          Choices(
            [(WiretuneTheme.airy, context.tr('ThemeAiry')), (WiretuneTheme.dark, context.tr('ThemeDark'))],
            selected: vm.theme,
            onChanged: vm.setTheme,
          ),
          const CardDivider(),
          SwitchRow(
            title: context.tr('SettingsOnlineLyrics'),
            hint: context.tr('SettingsOnlineLyricsHint'),
            value: vm.useOnlineLyrics,
            onChanged: (v) => vm.useOnlineLyrics = v,
          ),
          const SizedBox(height: Gaps.large),
          SwitchRow(
            title: context.tr('SettingsPerformanceStats'),
            hint: context.tr('SettingsPerformanceStatsHint'),
            value: vm.showPerformanceStats,
            onChanged: (v) => vm.showPerformanceStats = v,
          ),
        ],
      ),
    );
  }
}
