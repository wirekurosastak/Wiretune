// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../theme/app_theme.dart';
import '../../view_models/settings_view_models.dart';
import '../../widgets/connect_phone.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/page_parts.dart';
import '../../widgets/buttons.dart';
import 'settings_parts.dart';

/// The server this device uses and the account signed in to it: the address and the connection's state, who is signed
/// in (changing the password, signing out), and for an administrator the server's accounts.
class AccountCard extends StatefulWidget {
  const AccountCard({super.key});

  @override
  State<AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<AccountCard> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  late final TextEditingController _url;
  String _lastSyncedUrl = '';

  @override
  void initState() {
    super.initState();
    final server = context.vm.serverSettings;
    _url = TextEditingController(text: server.serverUrl);
    _lastSyncedUrl = server.serverUrl;
    // The accounts as they are now, also when another device changed them since the sign-in loaded them; after the
    // frame, as loading tells the listeners at once. It does nothing for anyone but an administrator.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.vm.serverSettings.loadUsers();
    });
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _confirm.dispose();
    _url.dispose();
    super.dispose();
  }

  /// Connects to the address typed; first asks when that leaves the server this device is signed in to.
  Future<void> _connect(ServerSettingsViewModel server) async {
    if (server.wouldSwitchServer(_url.text)) {
      final confirmed = await confirmAction(
        context,
        title: context.tr('SwitchServerConfirm'),
        message: context.trf('SwitchServerConfirmHint', [server.connectedServerUrl]),
        confirmLabel: context.tr('Connect'),
        destructive: true,
      );
      if (!confirmed) return;
    }
    server.serverUrl = _url.text;
    await server.connectServer();
  }

  Future<void> _add(ServerSettingsViewModel server) async {
    await server.addUser(_username.text, _password.text, _confirm.text);
    if (!server.hasUserManagementError) {
      _username.clear();
      _password.clear();
      _confirm.clear();
    }
    if (mounted) setState(() {});
  }

  /// Asks for a new password twice and hands it to [submit], which answers what is wrong with it, or null; then the
  /// notice [done]. The signed-in account's Change password and an administrator's reset of another account's.
  void _openPasswordDialog(
    BuildContext context, {
    required String title,
    required Future<String?> Function(String password, String confirm) submit,
    required String done,
  }) {
    final next = TextEditingController();
    final confirm = TextEditingController();
    String? error;
    bool busy = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final colors = ctx.colors;
          Future<void> save() async {
            setDialogState(() {
              busy = true;
              error = null;
            });
            final err = await submit(next.text, confirm.text);
            if (err != null) {
              setDialogState(() {
                busy = false;
                error = err;
              });
            } else {
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (context.mounted) context.vm.showNotice(done);
            }
          }

          // While it saves, neither Back nor a tap beside it closes it (Cancel can't either).
          return PopScope(
            canPop: !busy,
            child: AppDialog(
              title: title,
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The caret starts here, and Enter goes on to the second field, where it saves.
                    TextField(
                      controller: next,
                      autofocus: true,
                      obscureText: true,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: ctx.tr('NewPassword'),
                        hintText: ctx.tr('PasswordMinPlaceholder'),
                      ),
                    ),
                    const SizedBox(height: Gaps.medium),
                    TextField(
                      controller: confirm,
                      obscureText: true,
                      decoration: InputDecoration(labelText: ctx.tr('PasswordConfirmPlaceholder')),
                      onSubmitted: (_) => busy ? null : save(),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: Gaps.medium),
                      Text(
                        error!,
                        style: TextStyle(color: colors.danger, fontSize: FontSizes.body),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: busy ? null : () => Navigator.of(ctx).pop(), child: Text(ctx.tr('Cancel'))),
                PressShrink(
                  child: FilledButton(onPressed: busy ? null : save, child: Text(ctx.tr('Save'))),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Asks for a name, starting from [current], and hands it to [submit], which answers what is wrong with it, or null;
  /// then the notice [done] makes of it. The signed-in account's Change name and an administrator's Rename.
  void _openNameDialog(
    BuildContext context, {
    required String title,
    required String current,
    required Future<String?> Function(String name) submit,
    required String Function(String name) done,
  }) {
    final name = TextEditingController(text: current)
      ..selection = TextSelection(baseOffset: 0, extentOffset: current.length);
    String? error;
    bool busy = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          Future<void> save() async {
            setDialogState(() {
              busy = true;
              error = null;
            });
            final err = await submit(name.text);
            if (err != null) {
              setDialogState(() {
                busy = false;
                error = err;
              });
            } else {
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (context.mounted) context.vm.showNotice(done(name.text.trim()));
            }
          }

          return PopScope(
            canPop: !busy,
            child: AppDialog(
              title: title,
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 380),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: name,
                      autofocus: true,
                      maxLength: AuthRules.maxUsernameLength,
                      decoration: InputDecoration(labelText: ctx.tr('NewUsername'), counterText: ''),
                      onSubmitted: (_) => busy ? null : save(),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: Gaps.medium),
                      Text(
                        error!,
                        style: TextStyle(color: ctx.colors.danger, fontSize: FontSizes.body),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(onPressed: busy ? null : () => Navigator.of(ctx).pop(), child: Text(ctx.tr('Cancel'))),
                PressShrink(
                  child: FilledButton(onPressed: busy ? null : save, child: Text(ctx.tr('Save'))),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// Deleting an account takes its data with it, so it is asked once more.
  Future<void> _confirmDeleteUser(BuildContext context, ServerSettingsViewModel server, UserInfo user) async {
    final confirmed = await confirmAction(
      context,
      title: context.trf('DeleteUserConfirm', [user.username]),
      message: context.tr('DeleteUserConfirmHint'),
      confirmLabel: context.tr('Delete'),
      destructive: true,
    );
    if (confirmed) await server.deleteUser(user.id);
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final server = vm.serverSettings;
    final colors = context.colors;

    final fields = [
      TextField(
        controller: _username,
        decoration: InputDecoration(hintText: context.tr('UsernamePlaceholder')),
      ),
      TextField(
        controller: _password,
        obscureText: true,
        decoration: InputDecoration(hintText: context.tr('PasswordMinPlaceholder')),
      ),
      TextField(
        controller: _confirm,
        obscureText: true,
        decoration: InputDecoration(hintText: context.tr('PasswordConfirmPlaceholder')),
        onSubmitted: (_) => _add(server),
      ),
    ];

    return ListenableBuilder(
      listenable: server,
      builder: (context, _) {
        if (server.serverUrl != _lastSyncedUrl && server.serverUrl != _url.text) {
          _lastSyncedUrl = server.serverUrl;
          _url.text = server.serverUrl;
        }
        final badgeColor = server.isLoggedIn
            ? colors.palette.success
            : server.isOfflineMode
            ? colors.textMuted
            : (server.isServerOffline ? colors.danger : colors.palette.warning);
        return SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          title: CardTitle(
            icon: Icons.person_rounded,
            title: context.tr('AccountAndConnection'),
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
              child: Text(
                server.serverStatusBadge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: FontSizes.caption, fontWeight: FontWeight.w800, color: badgeColor),
              ),
            ),
          ),
          children: [
            FieldRow(
              field: TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  hintText: context.tr('ServerUrlPlaceholder'),
                  prefixIcon: const Icon(Icons.link_rounded, size: 18),
                ),
                onChanged: (v) => server.serverUrl = v,
                onSubmitted: (_) => _connect(server),
              ),
              actions: [
                PressShrink(
                  child: FilledButton(
                    onPressed: server.isConnecting ? null : () => _connect(server),
                    child: server.isConnecting
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(context.tr('Connect')),
                  ),
                ),
              ],
            ),
            StatusLine(server.statusMessage, isError: server.isServerOffline),
            if (server.offersOfflineMode) ...[
              const SizedBox(height: Gaps.large),
              SwitchRow(
                title: context.tr('OfflineMode'),
                hint: context.tr('OfflineModeHint'),
                value: server.isOfflineMode,
                onChanged: (v) => server.setOfflineMode(v),
              ),
            ],
            const CardDivider(),
            if (server.isLoggedIn) ...[
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: colors.surface2,
                    child: Icon(
                      server.isAdmin ? Icons.admin_panel_settings_outlined : Icons.person_outline,
                      color: colors.textMain,
                    ),
                  ),
                  const SizedBox(width: Gaps.medium),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          server.currentUserName,
                          style: TextStyle(
                            fontSize: FontSizes.large,
                            fontWeight: FontWeight.w800,
                            color: colors.textMain,
                          ),
                        ),
                        Text(
                          server.currentUserRole,
                          style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gaps.medium),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (server.canRename)
                    OutlinedButton.icon(
                      onPressed: () => _openNameDialog(
                        context,
                        title: context.tr('ChangeUsername'),
                        current: server.currentUserName,
                        submit: server.changeUsername,
                        done: (name) => context.trf('UsernameChanged', [name]),
                      ),
                      icon: const Icon(Icons.badge_outlined, size: 16),
                      label: Text(context.tr('ChangeUsername')),
                    ),
                  OutlinedButton.icon(
                    onPressed: () => _openPasswordDialog(
                      context,
                      title: context.tr('ChangePassword'),
                      submit: server.changePassword,
                      done: context.tr('PasswordChangedOthersSignedOut'),
                    ),
                    icon: const Icon(Icons.key_rounded, size: 16),
                    label: Text(context.tr('ChangePassword')),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => showConnectPhoneDialog(context),
                    icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                    label: Text(context.tr('ConnectPhone')),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => confirmAndSignOut(context),
                    icon: Icon(Icons.logout_rounded, color: colors.danger, size: 16),
                    label: Text(context.tr('SignOut')),
                  ),
                ],
              ),
            ] else
              LayoutBuilder(
                builder: (context, constraints) {
                  final who = Row(
                    children: [
                      Icon(Icons.account_circle_outlined, size: 40, color: colors.textMuted),
                      const SizedBox(width: Gaps.medium),
                      Expanded(
                        child: SettingText(title: context.tr('NotSignedIn'), hint: context.tr('NotSignedInHint')),
                      ),
                    ],
                  );
                  final signIn = PressShrink(
                    child: FilledButton.icon(
                      onPressed: vm.showLoginScreen,
                      icon: const Icon(Icons.login_rounded, size: 16),
                      label: Text(context.tr('SignIn')),
                    ),
                  );
                  // Beside it where there is room, else under it.
                  if (constraints.maxWidth >= 400) {
                    return Row(
                      children: [
                        Expanded(child: who),
                        const SizedBox(width: Gaps.medium),
                        signIn,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      who,
                      const SizedBox(height: Gaps.medium),
                      signIn,
                    ],
                  );
                },
              ),
            if (server.isLoggedIn && server.isAdmin) ...[
              const CardDivider(),
              SectionLabel(context.tr('NewUser'), padding: const EdgeInsets.only(bottom: Gaps.medium)),
              LayoutBuilder(
                builder: (context, constraints) {
                  final add = PressShrink(
                    child: FilledButton.icon(
                      onPressed: server.isAddingUser ? null : () => _add(server),
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: Text(context.tr('Add')),
                    ),
                  );
                  if (constraints.maxWidth < 760) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final f in fields) Padding(padding: const EdgeInsets.only(bottom: 10), child: f),
                        Align(alignment: Alignment.centerRight, child: add),
                      ],
                    );
                  }
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final f in fields) ...[Expanded(child: f), const SizedBox(width: Gaps.medium)],
                        add,
                      ],
                    ),
                  );
                },
              ),
              StatusLine(server.userManagementErrorMessage, isError: true),
              const SizedBox(height: Gaps.small),
              Row(
                children: [
                  Expanded(child: SectionLabel(context.tr('RegisteredUsers'), padding: EdgeInsets.zero)),
                  IconButton(
                    tooltip: context.tr('TipRefreshList'),
                    onPressed: server.loadUsers,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                  ),
                ],
              ),
              for (final user in server.serverUsers)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 18,
                        backgroundColor: colors.surface2,
                        child: Icon(
                          user.isAdmin ? Icons.admin_panel_settings_outlined : Icons.person_outline,
                          size: 18,
                          color: colors.textMain,
                        ),
                      ),
                      const SizedBox(width: Gaps.medium),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.username,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FontSizes.name,
                                fontWeight: FontWeight.w700,
                                color: colors.textMain,
                              ),
                            ),
                            Text(
                              '${context.tr(user.isAdmin ? 'RoleAdmin' : 'RoleUser')} • '
                              '${context.trf('CreatedAt', [user.createdAt])}',
                              style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (user.id != server.currentUserId) ...[
                        IconButton(
                          tooltip: context.tr('Rename'),
                          icon: Icon(Icons.edit_outlined, color: colors.textMuted),
                          onPressed: () => _openNameDialog(
                            context,
                            title: '${context.tr('Rename')}: ${user.username}',
                            current: user.username,
                            submit: (name) => server.renameUser(user.id, name),
                            done: (name) => context.trf('UserRenamed', [name]),
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('ResetPassword'),
                          icon: Icon(Icons.lock_reset_rounded, color: colors.textMuted),
                          onPressed: () => _openPasswordDialog(
                            context,
                            title: '${context.tr('ResetPassword')}: ${user.username}',
                            submit: (password, confirm) => server.adminResetPassword(user.id, password, confirm),
                            done: context.trf('PasswordResetDone', [user.username]),
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('TipDeleteUser'),
                          icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
                          onPressed: () => _confirmDeleteUser(context, server, user),
                        ),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: Gaps.medium),
              SwitchRow(
                title: context.tr('MembersCanRename'),
                hint: context.tr('MembersCanRenameHint'),
                value: server.membersCanRename,
                onChanged: server.setMembersCanRename,
              ),
            ],
          ],
        );
      },
    );
  }
}
