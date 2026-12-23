// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../platform.dart';
import '../theme/app_theme.dart';
import '../widgets/page_parts.dart';
import '../widgets/title_bars.dart';
import 'settings/about_card.dart';
import 'settings/account_card.dart';
import 'settings/appearance_card.dart';
import 'settings/audio_card.dart';
import 'settings/downloads_card.dart';
import 'settings/friends_card.dart';
import 'settings/hidden_content_card.dart';
import 'settings/library_card.dart';
import 'settings/remote_card.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  /// The content width from which the settings sit in two columns.
  static const double _twoColumnWidth = 860;

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    return ListenableBuilder(
      listenable: Listenable.merge([vm, vm.serverSettings, vm.audioSettings, vm.downloads.states]),
      builder: (context, _) {
        final server = vm.serverSettings;
        // What the server keeps for the account (and, for its administrator, the server's music folder), and what is
        // this device's own: side by side on a wide screen, one after the other on a narrow one, each under its name.
        final onServer = [
          const AccountCard(),
          if (server.isLoggedIn) const FriendsCard(),
          const HiddenContentCard(),
          if (server.isLoggedIn && server.isAdmin) const LibraryCard(onServer: true),
        ];
        final onDevice = [
          if (server.supportsLocalFolder) const LibraryCard(onServer: false),
          // The Tizen TV's player has neither an output to choose nor gapless playback or normalization.
          if (vm.audioSettings.hasDeviceChoice || !AppPlatform.current.isTizen) const AudioCard(),
          const AppearanceCard(),
          if (server.isLoggedIn || vm.downloads.hasAnything) const DownloadsCard(),
          if (server.isLoggedIn) const RemoteCard(),
          const AboutCard(),
        ];
        Widget group(String name, List<Widget> cards) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionLabel(context.tr(name), padding: const EdgeInsets.fromLTRB(4, 0, 4, 12)),
            for (final (i, card) in cards.indexed) ...[if (i > 0) const SizedBox(height: Gaps.large), card],
          ],
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            final twoColumns = constraints.maxWidth >= _twoColumnWidth;
            final narrow = constraints.maxWidth < 600;
            return PinnedTitleBar(
              title: context.tr('NavSettings'),
              child: ListView(
                key: const PageStorageKey('settings'),
                padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom),
                children: [
                  PageHeader(title: context.tr('NavSettings'), subtitle: context.tr('SettingsSubtitle')),
                  if (narrow) const SizedBox(height: Gaps.medium),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 30),
                    child: twoColumns
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: group('SettingsServerGroup', onServer)),
                              const SizedBox(width: Gaps.section),
                              Expanded(child: group('SettingsDeviceGroup', onDevice)),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              group('SettingsServerGroup', onServer),
                              const SizedBox(height: Gaps.section),
                              group('SettingsDeviceGroup', onDevice),
                            ],
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
