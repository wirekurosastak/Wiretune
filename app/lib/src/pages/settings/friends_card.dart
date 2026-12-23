// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../theme/app_theme.dart';
import 'settings_parts.dart';

/// The server's other accounts, each with Block or Unblock: someone blocked can't send this account recommendations
/// or invites to listen together, and isn't told.
class FriendsCard extends StatefulWidget {
  const FriendsCard({super.key});

  @override
  State<FriendsCard> createState() => _FriendsCardState();
}

class _FriendsCardState extends State<FriendsCard> {
  @override
  void initState() {
    super.initState();
    // As the accounts are now; after the frame, as loading tells the listeners at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.vm.friends.loadFriends();
    });
  }

  @override
  Widget build(BuildContext context) {
    final friends = context.vm.friends;
    final colors = context.colors;
    return ListenableBuilder(
      listenable: friends,
      builder: (context, _) => SettingsCard(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        title: CardTitle(
          icon: Icons.people_outline_rounded,
          title: context.tr('FriendsSection'),
          subtitle: context.tr('FriendsHint'),
        ),
        children: [
          if (friends.friends.isEmpty && friends.friendsError.isEmpty)
            Text(
              context.tr('FriendsNone'),
              style: TextStyle(color: colors.textMuted, fontSize: FontSizes.body),
            ),
          for (final (i, account) in friends.friends.indexed) ...[
            if (i > 0) Divider(color: colors.glassBorder, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(Icons.person_outline_rounded, size: 18, color: colors.textMuted),
                  const SizedBox(width: Gaps.medium),
                  Expanded(
                    child: Text(
                      account.username,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: FontSizes.body, color: colors.textMain),
                    ),
                  ),
                  if (friends.blocked.contains(account.id)) ...[
                    Text(
                      context.tr('Blocked'),
                      style: TextStyle(fontSize: FontSizes.small, color: colors.danger),
                    ),
                    const SizedBox(width: Gaps.small),
                    TextButton(
                      onPressed: () => friends.setBlocked(account, false),
                      child: Text(
                        context.tr('Unblock'),
                        style: TextStyle(color: colors.accent, fontSize: FontSizes.body),
                      ),
                    ),
                  ] else
                    TextButton(
                      onPressed: () => friends.setBlocked(account, true),
                      child: Text(
                        context.tr('Block'),
                        style: TextStyle(color: colors.danger, fontSize: FontSizes.body),
                      ),
                    ),
                ],
              ),
            ),
          ],
          StatusLine(friends.friendsError, isError: true),
        ],
      ),
    );
  }
}
