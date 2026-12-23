// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../theme/app_theme.dart';
import '../../widgets/dialogs.dart';
import 'settings_parts.dart';

class HiddenContentCard extends StatelessWidget {
  const HiddenContentCard({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        final hidden = vm.hiddenItems;
        return SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.start,
          title: CardTitle(
            icon: Icons.visibility_off_outlined,
            title: context.tr('HiddenContent'),
            subtitle: context.tr('HiddenContentHint'),
          ),
          children: [
            if (hidden.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  context.tr('HiddenContentEmpty'),
                  style: TextStyle(color: colors.textMuted, fontSize: FontSizes.body),
                ),
              )
            else ...[
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final (i, item) in hidden.indexed) ...[
                      if (i > 0) Divider(color: colors.glassBorder, height: 1),
                      _hiddenRow(
                        context,
                        icon: switch (item.kind) {
                          HiddenKind.artist => Icons.person_outline_rounded,
                          HiddenKind.album => Icons.album_outlined,
                          HiddenKind.track => Icons.music_note_outlined,
                        },
                        label: item.label,
                        onUnhide: () => vm.unhide(item),
                      ),
                    ],
                  ],
                ),
              ),
              if (hidden.length > 1) ...[
                const SizedBox(height: Gaps.medium),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final confirmed = await confirmAction(
                        context,
                        title: context.tr('UnhideAllConfirm'),
                        message: context.trf('UnhideAllConfirmHint', [hidden.length]),
                        confirmLabel: context.tr('UnhideAll'),
                      );
                      if (confirmed) vm.library.unhideAll();
                    },
                    icon: const Icon(Icons.visibility_outlined, size: 16),
                    label: Text(context.tr('UnhideAll')),
                  ),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  Widget _hiddenRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onUnhide,
  }) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colors.textMuted),
          const SizedBox(width: Gaps.medium),
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: FontSizes.body, color: colors.textMain),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: Gaps.small),
          TextButton(
            onPressed: onUnhide,
            child: Text(
              context.tr('Unhide'),
              style: TextStyle(color: colors.accent, fontSize: FontSizes.body),
            ),
          ),
        ],
      ),
    );
  }
}
