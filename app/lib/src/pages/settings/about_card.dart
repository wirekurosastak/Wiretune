// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../platform.dart';
import '../../theme/app_theme.dart';
import 'settings_parts.dart';

/// The version, the copyright, the license and where the source is: the GNU AGPL's "Appropriate Legal Notices". A version
/// of Wiretune that someone else modifies has to keep showing them, and to say that it is based on Wiretune (NOTICE.md).
class AboutCard extends StatelessWidget {
  const AboutCard({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    final text = TextStyle(fontSize: FontSizes.small, height: 1.45, color: colors.textMuted);
    return SettingsCard(
      crossAxisAlignment: CrossAxisAlignment.start,
      title: CardTitle(
        icon: Icons.info_outline_rounded,
        title: context.tr('SettingsAboutSection'),
        subtitle: 'Wiretune • ${context.trf('AboutVersion', [WiretuneInfo.version])}',
      ),
      children: [
        if (vm.session.isServerOlder) ...[
          Text(context.tr('ErrorUnknownRoute'), style: text.copyWith(color: colors.palette.warning)),
          const SizedBox(height: Gaps.tiny),
        ],
        Text(WiretuneInfo.copyright, style: text),
        const SizedBox(height: Gaps.tiny),
        Text(context.tr('AboutLicense'), style: text),
        const SizedBox(height: Gaps.tiny),
        // Selectable, so that it can be copied (the app opens no browser).
        SelectableText.rich(
          TextSpan(
            children: [
              TextSpan(text: '${context.tr('AboutSource')}: '),
              TextSpan(
                text: WiretuneInfo.sourceUrl,
                style: TextStyle(color: colors.accent),
              ),
            ],
          ),
          style: text,
        ),
        // Only a copy that a release can update looks for one (not a debug build, iOS or Tizen).
        if (vm.updates.isSupported) ...[
          const SizedBox(height: Gaps.large),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr('SettingsUpdateCheck'),
                      style: TextStyle(fontSize: FontSizes.large, fontWeight: FontWeight.w700, color: colors.textMain),
                    ),
                    Text(
                      context.tr('SettingsUpdateCheckHint'),
                      style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              // The card is const and its page doesn't follow this setting: the switch listens itself.
              ListenableBuilder(
                listenable: vm.updates,
                builder: (context, _) => Switch(value: vm.checkForUpdates, onChanged: (v) => vm.checkForUpdates = v),
              ),
            ],
          ),
        ],
        const SizedBox(height: Gaps.large),
        OutlinedButton.icon(
          onPressed: () => showLicensePage(
            context: context,
            applicationName: 'Wiretune',
            applicationVersion: WiretuneInfo.version,
            applicationLegalese:
                '${WiretuneInfo.copyright}\n${context.tr('AboutLicense')}\n'
                '${context.tr('AboutSource')}: ${WiretuneInfo.sourceUrl}',
          ),
          icon: Icon(Icons.description_outlined, size: 18, color: colors.accent),
          label: Text(context.tr('AboutLicenses')),
        ),
        // A phone's log is in the app's private storage: this hands a copy to the app the user picks.
        if (AppPlatform.current.canShareLog) ...[
          const SizedBox(height: Gaps.small),
          OutlinedButton.icon(
            onPressed: () async {
              try {
                await AppPlatform.current.shareLog();
              } on PlatformException catch (e) {
                vm.showNotice(Localizer.format('ShareLogFailed', [e.message ?? e.code]), isError: true);
              }
            },
            icon: Icon(Icons.share_outlined, size: 18, color: colors.accent),
            label: Text(context.tr('ShareLog')),
          ),
        ],
      ],
    );
  }
}
