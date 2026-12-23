// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../theme/app_theme.dart';
import '../../widgets/dialogs.dart';
import 'settings_parts.dart';

/// What is downloaded, how much room it takes, what is being downloaded now, and a way to remove it all (asked first:
/// it can be gigabytes).
class DownloadsCard extends StatelessWidget {
  const DownloadsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final downloads = context.vm.downloads;
    final colors = context.colors;
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) => SettingsCard(
        crossAxisAlignment: CrossAxisAlignment.start,
        title: CardTitle(
          icon: Icons.download_for_offline_outlined,
          title: context.tr('Downloads'),
          subtitle: context.tr('DownloadsHint'),
        ),
        children: [
          if (downloads.hasAnything) ...[
            Text(
              downloads.sizeText,
              style: TextStyle(fontSize: FontSizes.name, fontWeight: FontWeight.w600, color: colors.textMain),
            ),
            const SizedBox(height: Gaps.tiny),
          ],
          Text(
            downloads.statusText,
            style: TextStyle(fontSize: FontSizes.small, color: downloads.hasError ? colors.danger : colors.textMuted),
          ),
          const SizedBox(height: Gaps.tiny),
          Text(
            context.trf('DownloadsLocation', [downloads.destinationDirectory]),
            style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
          ),
          const SizedBox(height: Gaps.large),
          SwitchRow(
            title: context.tr('DownloadsSyncMode'),
            hint: context.tr('DownloadsSyncModeHint'),
            value: downloads.isSyncModeEnabled,
            onChanged: downloads.setSyncModeEnabled,
          ),
          if (context.vm.hasMobileData) ...[
            const SizedBox(height: Gaps.large),
            SwitchRow(
              title: context.tr('DownloadsSyncOnMobileData'),
              hint: context.tr('DownloadsSyncOnMobileDataHint'),
              value: downloads.isSyncOnMobileDataEnabled,
              onChanged: downloads.isSyncModeEnabled ? downloads.setSyncOnMobileDataEnabled : null,
            ),
          ],
          if (downloads.hasAnything) ...[
            const SizedBox(height: Gaps.large),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(foregroundColor: colors.danger),
                onPressed: () async {
                  final confirmed = await confirmAction(
                    context,
                    title: context.tr('DownloadsRemoveAllQuestion'),
                    message: context.trf('DownloadsRemoveAllConfirm', [downloads.copyCount, downloads.sizeLabel]),
                    confirmLabel: context.tr('DownloadsRemoveConfirm'),
                    destructive: true,
                  );
                  if (confirmed) downloads.removeAll();
                },
                icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
                label: Text(context.tr('DownloadsRemoveAll')),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
