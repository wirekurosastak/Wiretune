// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../platform.dart';
import '../theme/app_theme.dart';
import '../theme/palette.dart';
import '../view_models/app_section.dart';
import '../view_models/main_view_model.dart';
import '../view_models/settings_view_models.dart';
import '../widgets/connect_phone.dart';
import '../widgets/devices.dart';
import '../widgets/dialogs.dart';
import '../widgets/page_parts.dart';
import '../widgets/buttons.dart';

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
          const _AccountCard(),
          if (server.isLoggedIn) const _FriendsCard(),
          const _HiddenContentCard(),
          if (server.isLoggedIn && server.isAdmin) const _LibraryCard(onServer: true),
        ];
        final onDevice = [
          if (server.supportsLocalFolder) const _LibraryCard(onServer: false),
          // The Tizen TV's player has neither an output to choose nor gapless playback or normalization.
          if (vm.audioSettings.hasDeviceChoice || !AppPlatform.current.isTizen) const _AudioCard(),
          const _AppearanceCard(),
          if (server.isLoggedIn || vm.downloads.hasAnything) const _DownloadsCard(),
          if (server.isLoggedIn) const _RemoteCard(),
          const _AboutCard(),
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

/// A card of Settings: its [title] and what it holds ([children]). On a phone each folds, its title alone (with a
/// chevron) until it is tapped, so that the page is a short list of them; all start folded. A card stays as it was
/// left while the app runs. On a wider screen every card is open.
class _SettingsCard extends StatefulWidget {
  const _SettingsCard({
    required this.title,
    required this.children,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final _CardTitle title;
  final List<Widget> children;
  final CrossAxisAlignment crossAxisAlignment;

  /// The cards open on a phone, by their icon (each card has its own).
  static final Set<IconData> _open = {};

  @override
  State<_SettingsCard> createState() => _SettingsCardState();
}

class _SettingsCardState extends State<_SettingsCard> {
  /// Whether a finger is on the title: its chevron lights, rather than the whole row.
  bool _pressed = false;

  // Painted on its own: a focus or a switch moving in one card doesn't draw the others again.
  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _card(context));

  Widget _card(BuildContext context) {
    final title = widget.title;
    if (!PhoneChrome.isPhone(context)) {
      return GlassCard(
        opaque: true,
        child: Column(crossAxisAlignment: widget.crossAxisAlignment, children: [title, ...widget.children]),
      );
    }
    final open = _SettingsCard._open.contains(title.icon);
    final colors = context.colors;
    return GlassCard(
      opaque: true,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: widget.crossAxisAlignment,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(Radii.medium),
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
              onTap: () => setState(() {
                if (!_SettingsCard._open.remove(title.icon)) _SettingsCard._open.add(title.icon);
              }),
              child: _CardTitle(
                icon: title.icon,
                title: title.title,
                subtitle: title.subtitle,
                bottom: open ? 12 : 0,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Cut short (a status badge) rather than pushed off a narrow screen with a large font.
                    if (title.trailing case final trailing?) Flexible(child: trailing),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _pressed ? colors.surface2 : Colors.transparent,
                      ),
                      child: AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 220),
                        child: Icon(Icons.expand_more_rounded, color: colors.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (open) ...widget.children,
          ],
        ),
      ),
    );
  }
}

class _CardTitle extends StatelessWidget {
  const _CardTitle({required this.icon, required this.title, this.subtitle, this.trailing, this.bottom = 12});

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// The room under it, before what the card holds.
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(Radii.medium),
                border: Border.all(color: colors.accent.withValues(alpha: 0.25)),
              ),
              child: Icon(icon, color: colors.accent, size: 20),
            ),
            const SizedBox(width: Gaps.medium),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      // A phone's is a row of a list, beside its badge and its chevron.
                      fontSize: PhoneChrome.isPhone(context) ? FontSizes.large : FontSizes.title,
                      letterSpacing: -0.2,
                      fontWeight: FontWeight.w800,
                      color: colors.textMain,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                    ),
                ],
              ),
            ),
            // At its own width at the right end, but never more than its share: a long status badge is cut short there
            // rather than pushed off a narrow screen with a large font, or into the title's words.
            if (trailing case final trailing?)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.min(180, constraints.maxWidth * 0.42)),
                child: trailing,
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine(this.text, {this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        text,
        style: TextStyle(fontSize: FontSizes.small, color: isError ? colors.danger : colors.textMuted),
      ),
    );
  }
}

/// A setting's name with what it does under it; dimmed while it can't be changed.
class _SettingText extends StatelessWidget {
  const _SettingText({required this.title, required this.hint, this.enabled = true});

  final String title;
  final String hint;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: FontSizes.name,
            fontWeight: FontWeight.w600,
            color: enabled ? colors.textMain : colors.textMuted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          hint,
          style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
        ),
      ],
    );
  }
}

/// A setting that is on or off, its switch at the right end. Without [onChanged] it can't be changed now.
class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.title, required this.hint, required this.value, required this.onChanged});

  final String title;
  final String hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _SettingText(title: title, hint: hint, enabled: onChanged != null),
      ),
      const SizedBox(width: Gaps.large),
      Switch(value: value, onChanged: onChanged),
    ],
  );
}

/// One of a few options, side by side as pills: the one that is [selected] filled. Without [onChanged] they can't be
/// changed now.
class _Choices<T> extends StatelessWidget {
  const _Choices(this.options, {required this.selected, required this.onChanged});

  /// Each with its text.
  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T>? onChanged;

  static const ButtonStyle _style = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 32)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gaps.small),
    child: Wrap(
      spacing: Gaps.small,
      runSpacing: Gaps.small,
      children: [
        for (final (option, label) in options)
          if (option == selected)
            PressShrink(
              child: FilledButton(style: _style, onPressed: _choose(option), child: Text(label)),
            )
          else
            OutlinedButton(style: _style, onPressed: _choose(option), child: Text(label)),
      ],
    ),
  );

  VoidCallback? _choose(T option) => switch (onChanged) {
    final onChanged? => () => onChanged(option),
    null => null,
  };
}

/// Between a card's settings.
const Widget _gap = SizedBox(height: Gaps.large);

/// Between a card's parts.
class _CardDivider extends StatelessWidget {
  const _CardDivider();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Gaps.large),
    child: Divider(color: context.colors.glassBorder, height: 1),
  );
}

/// A text field with its buttons, which take the field's height: side by side while the field keeps room for a path
/// next to them, otherwise under the field, at its right end.
class _FieldRow extends StatelessWidget {
  const _FieldRow({required this.field, required this.actions});

  final Widget field;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // About 140 px per button, and at least 280 for the field.
      if (constraints.maxWidth < 280 + 140 * actions.length) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field,
            const SizedBox(height: Gaps.medium),
            Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: actions),
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: field),
            for (final action in actions) ...[const SizedBox(width: Gaps.medium), action],
          ],
        ),
      );
    },
  );
}

/// The server this device uses and the account signed in to it: the address and the connection's state, who is signed
/// in (changing the password, signing out), and for an administrator the server's accounts.
class _AccountCard extends StatefulWidget {
  const _AccountCard();

  @override
  State<_AccountCard> createState() => _AccountCardState();
}

class _AccountCardState extends State<_AccountCard> {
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
        return _SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          title: _CardTitle(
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
            _FieldRow(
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
            _StatusLine(server.statusMessage, isError: server.isServerOffline),
            if (server.offersOfflineMode) ...[
              _gap,
              _SwitchRow(
                title: context.tr('OfflineMode'),
                hint: context.tr('OfflineModeHint'),
                value: server.isOfflineMode,
                onChanged: (v) => server.setOfflineMode(v),
              ),
            ],
            const _CardDivider(),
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
                        child: _SettingText(title: context.tr('NotSignedIn'), hint: context.tr('NotSignedInHint')),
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
              const _CardDivider(),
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
              _StatusLine(server.userManagementErrorMessage, isError: true),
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
              _SwitchRow(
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

/// Where the music is: the server's folder (for its administrator) and this computer's (on a desktop).
/// A music folder: the server's ([onServer], for its administrator) or this device's.
class _LibraryCard extends StatefulWidget {
  const _LibraryCard({required this.onServer});

  final bool onServer;

  @override
  State<_LibraryCard> createState() => _LibraryCardState();
}

class _LibraryCardState extends State<_LibraryCard> {
  late final TextEditingController _serverFolder;
  late final TextEditingController _localPath;
  String _lastLoadedServerFolder = '';

  @override
  void initState() {
    super.initState();
    final server = context.vm.serverSettings;
    _serverFolder = TextEditingController(text: server.serverFolder);
    _localPath = TextEditingController(text: server.localFolder);
    _lastLoadedServerFolder = server.serverFolder;
    // The folder, and what is wrong with it, as they are now (a drive may have gone since the sign-in); after the
    // frame, as loading tells the listeners at once. It does nothing for anyone but an administrator.
    if (widget.onServer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.vm.serverSettings.loadServerFolder();
      });
    }
  }

  @override
  void dispose() {
    _serverFolder.dispose();
    _localPath.dispose();
    super.dispose();
  }

  /// Saves the server's music folder; first asks, since every account's library changes with it.
  Future<void> _saveServerFolder(ServerSettingsViewModel server) async {
    server.serverFolder = _serverFolder.text;
    if (server.serverFolderChanged && server.serverFolder.trim().isNotEmpty) {
      final confirmed = await confirmAction(
        context,
        title: context.tr('ServerFolderConfirm'),
        message: context.trf('ServerFolderConfirmHint', [server.serverFolder.trim()]),
        confirmLabel: context.tr('SaveFolder'),
      );
      if (!confirmed) return;
    }
    await server.saveServerFolder();
  }

  Future<void> _browseLocal(ServerSettingsViewModel server) async {
    final chosen = await FilePicker.getDirectoryPath(initialDirectory: server.localFolder);
    if (chosen == null) return;
    _localPath.text = chosen;
    server.localFolder = chosen;
  }

  @override
  Widget build(BuildContext context) {
    final server = context.vm.serverSettings;

    return ListenableBuilder(
      listenable: server,
      builder: (context, _) {
        if (server.serverFolder != _lastLoadedServerFolder) {
          _lastLoadedServerFolder = server.serverFolder;
          _serverFolder.text = server.serverFolder;
        }
        if (server.localFolder != _localPath.text) {
          _localPath.text = server.localFolder;
        }

        return _SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          title: widget.onServer
              ? _CardTitle(icon: Icons.library_music_outlined, title: context.tr('SettingsLibrarySection'))
              : _CardTitle(icon: Icons.folder_outlined, title: context.tr('LocalFolder')),
          children: [
            if (widget.onServer) ...[
              SectionLabel(context.tr('ServerFolderLabel'), padding: const EdgeInsets.fromLTRB(0, 4, 0, 10)),
              _FieldRow(
                field: TextField(
                  controller: _serverFolder,
                  decoration: InputDecoration(
                    hintText: context.tr('ServerFolderPlaceholder'),
                    prefixIcon: const Icon(Icons.folder_outlined, size: 18),
                  ),
                  onChanged: (v) => server.serverFolder = v,
                  onSubmitted: (_) => _saveServerFolder(server),
                ),

                actions: [
                  Tooltip(
                    message: context.tr('TipReindex'),
                    child: OutlinedButton.icon(
                      onPressed: server.canReindexServer ? server.reindexServer : null,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(context.tr('Reindex')),
                    ),
                  ),
                  PressShrink(
                    child: FilledButton.icon(
                      onPressed: server.isUpdatingServerConfig ? null : () => _saveServerFolder(server),
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(context.tr('SaveFolder')),
                    ),
                  ),
                ],
              ),
              // Under the row, not in the field: the buttons beside it are as tall as the field alone.
              _StatusLine(context.tr('ServerFolderHelper')),
              _StatusLine(server.serverFolderProblem, isError: true),
              _StatusLine(server.serverFolderMessage, isError: server.serverFolderIsError),
              const SizedBox(height: Gaps.medium),
              _SwitchRow(
                title: context.tr('LookUpOnline'),
                hint: context.tr('LookUpOnlineHint'),
                value: server.lookUpOnline,
                onChanged: server.setLookUpOnline,
              ),
            ],

            if (!widget.onServer) ...[
              _FieldRow(
                field: TextField(
                  controller: _localPath,
                  decoration: InputDecoration(
                    hintText: context.tr('LocalFolderPlaceholder'),
                    prefixIcon: const Icon(Icons.folder_outlined, size: 18),
                  ),
                  onChanged: (v) => server.localFolder = v,
                  onSubmitted: (_) => server.scanLocalFolder(),
                ),
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => _browseLocal(server),
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(context.tr('Browse')),
                  ),
                  PressShrink(
                    child: FilledButton.icon(
                      onPressed: server.isScanning ? null : server.scanLocalFolder,
                      icon: const Icon(Icons.manage_search_rounded, size: 18),
                      label: Text(context.tr('Scan')),
                    ),
                  ),
                ],
              ),
              if (server.isScanning) ...[
                const SizedBox(height: Gaps.medium),
                LinearProgressIndicator(value: server.scanProgress > 0 ? server.scanProgress / 100 : null),
              ],
              _StatusLine(server.localFolderMessage, isError: server.localFolderIsError),
            ],
          ],
        );
      },
    );
  }
}

/// What is downloaded, how much room it takes, what is being downloaded now, and a way to remove it all (asked first:
/// it can be gigabytes).
class _DownloadsCard extends StatelessWidget {
  const _DownloadsCard();

  @override
  Widget build(BuildContext context) {
    final downloads = context.vm.downloads;
    final colors = context.colors;
    return ListenableBuilder(
      listenable: downloads,
      builder: (context, _) => _SettingsCard(
        crossAxisAlignment: CrossAxisAlignment.start,
        title: _CardTitle(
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
          _gap,
          _SwitchRow(
            title: context.tr('DownloadsSyncMode'),
            hint: context.tr('DownloadsSyncModeHint'),
            value: downloads.isSyncModeEnabled,
            onChanged: downloads.setSyncModeEnabled,
          ),
          if (context.vm.hasMobileData) ...[
            _gap,
            _SwitchRow(
              title: context.tr('DownloadsSyncOnMobileData'),
              hint: context.tr('DownloadsSyncOnMobileDataHint'),
              value: downloads.isSyncOnMobileDataEnabled,
              onChanged: downloads.isSyncModeEnabled ? downloads.setSyncOnMobileDataEnabled : null,
            ),
          ],
          if (downloads.hasAnything) ...[
            _gap,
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

/// Remote control: whether the account's other players see this one, and the name they show it by.
class _RemoteCard extends StatefulWidget {
  const _RemoteCard();

  @override
  State<_RemoteCard> createState() => _RemoteCardState();
}

class _RemoteCardState extends State<_RemoteCard> {
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: context.vm.deviceName);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final player = vm.player;
    return ListenableBuilder(
      listenable: Listenable.merge([player, vm]),
      // The status follows the session (the view model) and the devices in reach (the player).
      builder: (context, _) {
        return _SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.start,
          title: _CardTitle(
            icon: Icons.cast_rounded,
            title: context.tr('RemoteControl'),
            subtitle: context.tr('RemoteControlHint'),
            trailing: Switch(value: vm.isRemoteEnabled, onChanged: (value) => vm.isRemoteEnabled = value),
          ),
          children: [
            TextField(
              controller: _name,
              enabled: vm.isRemoteEnabled,
              maxLength: RemoteRules.maxDeviceNameLength,
              decoration: InputDecoration(
                counterText: '',
                labelText: context.tr('DeviceNameLabel'),
                hintText: deviceLabel(context, '', vm.capabilities.kind),
                prefixIcon: Icon(deviceIcon(vm.capabilities.kind), size: 18),
              ),
              onChanged: (value) => vm.deviceName = value,
            ),
            _StatusLine(vm.remoteStatus, isError: vm.hasRemoteProblem),
            _gap,
            _SettingText(
              title: context.tr('DeviceSharing'),
              hint: context.tr('DeviceSharingHint'),
              enabled: vm.isRemoteEnabled,
            ),
            _Choices<DeviceSharing>(
              [
                (DeviceSharing.off, context.tr('DeviceSharingOff')),
                (DeviceSharing.unhidden, context.tr('DeviceSharingUnhidden')),
                (DeviceSharing.any, context.tr('DeviceSharingAny')),
              ],
              selected: vm.deviceSharing,
              onChanged: vm.isRemoteEnabled ? (sharing) => vm.deviceSharing = sharing : null,
            ),
          ],
        );
      },
    );
  }
}

/// The audio settings: output device, audiophile mode switches, and signal path in one unified frame.
/// The streaming qualities, best first, with their names.
const _qualities = [
  (StreamingQuality.original, 'StreamingOriginal'),
  (StreamingQuality.high, 'StreamingHigh'),
  (StreamingQuality.normal, 'StreamingNormal'),
  (StreamingQuality.dataSaver, 'StreamingDataSaver'),
];

class _AudioCard extends StatelessWidget {
  const _AudioCard();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final audio = vm.audioSettings;
    final colors = context.colors;
    final palette = colors.palette;

    return ListenableBuilder(
      listenable: Listenable.merge([vm, audio]),
      builder: (context, _) {
        final devices = audio.availableDevices;
        final tizen = AppPlatform.current.isTizen;
        final qualities = [for (final (quality, key) in _qualities) (quality, context.tr(key))];
        Widget label(String text) => Text(
          text,
          style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w600, color: colors.textMuted),
        );

        Widget mode(
          String badgeText,
          QualityTier tier,
          String description,
          bool value,
          bool available,
          ValueChanged<bool> onChanged,
        ) {
          final fg = MedalColors.fg(tier);
          final border = value ? fg.withValues(alpha: 0.6) : colors.glassBorder;
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: BorderRadius.circular(Radii.small),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // In a narrow card with a large font the tag shrinks to the room beside the switch.
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: MedalColors.bg(tier),
                              border: Border.all(color: MedalColors.border(tier)),
                              borderRadius: BorderRadius.circular(Radii.tag),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(
                                color: fg,
                                fontSize: FontSizes.tag,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Switch(value: value, activeTrackColor: fg, onChanged: available ? onChanged : null),
                  ],
                ),
                const SizedBox(height: Gaps.small),
                Text(
                  description,
                  style: TextStyle(fontSize: FontSizes.small, height: 1.35, color: colors.textMuted),
                ),
                if (!available) ...[
                  const SizedBox(height: 6),
                  Text(
                    context.tr('ExclusiveUnavailable'),
                    style: TextStyle(fontSize: FontSizes.tag, color: palette.warning),
                  ),
                ],
              ],
            ),
          );
        }

        return _SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          title: _CardTitle(
            icon: Icons.volume_up_rounded,
            title: context.tr('SettingsAudioSection'),
            trailing: audio.hasDeviceChoice
                ? IconButton(
                    tooltip: context.tr('Refresh'),
                    onPressed: audio.refreshDevices,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                  )
                : null,
          ),
          children: [
            // The Tizen TV's player starts each track on its own and reads no ReplayGain tags.
            if (!tizen) ...[
              _SwitchRow(
                title: context.tr('SettingsGapless'),
                hint: context.tr('SettingsGaplessHint'),
                value: vm.isGaplessEnabled,
                onChanged: (v) => vm.isGaplessEnabled = v,
              ),
              _gap,
              _SwitchRow(
                title: context.tr('SettingsAutoplay'),
                hint: context.tr('SettingsAutoplayHint'),
                value: vm.isAutoplayEnabled,
                onChanged: (v) => vm.isAutoplayEnabled = v,
              ),
              _gap,
              _SettingText(
                title: context.tr('SettingsNormalization'),
                hint: context.tr('SettingsNormalizationHint'),
                enabled: !audio.isBitPerfect,
              ),
              _Choices<VolumeNormalization>(
                [
                  (VolumeNormalization.off, context.tr('NormalizationOff')),
                  (VolumeNormalization.track, context.tr('NormalizationTrack')),
                  (VolumeNormalization.album, context.tr('NormalizationAlbum')),
                ],
                selected: vm.normalization,
                // Bit-perfect output is never normalized.
                onChanged: audio.isBitPerfect ? null : (mode) => vm.normalization = mode,
              ),
              _gap,
              _SwitchRow(
                title: context.tr('SettingsEqualizer'),
                hint: context.tr('SettingsEqualizerHint'),
                value: vm.isEqualizerOn,
                // Bit-perfect output never filters.
                onChanged: audio.isBitPerfect ? null : (v) => vm.isEqualizerOn = v,
              ),
              if (vm.isEqualizerOn && !audio.isBitPerfect) ...[
                const SizedBox(height: Gaps.medium),
                _EqualizerSliders(vm: vm),
                _Choices(
                  [
                    for (final (preset, key) in const [
                      ('flat', 'EqualizerFlat'),
                      ('bass', 'EqualizerBass'),
                      ('treble', 'EqualizerTreble'),
                      ('vocal', 'EqualizerVocal'),
                    ])
                      (preset, context.tr(key)),
                  ],
                  selected: Equalizer.presets.entries
                      .where((preset) => vm.equalizer == Equalizer.fromGains(preset.value))
                      .firstOrNull
                      ?.key,
                  onChanged: vm.setEqualizerPreset,
                ),
              ],
              _gap,
              _SettingText(
                title: context.tr('SettingsStreamingQuality'),
                hint: context.tr('SettingsStreamingQualityHint'),
              ),
              if (!vm.session.serverConverts)
                Text(
                  context.tr('StreamingNoConversion'),
                  style: TextStyle(fontSize: FontSizes.small, color: palette.warning),
                ),
              // A phone has one quality for Wi-Fi and one for mobile data.
              if (vm.hasMobileData) ...[const SizedBox(height: Gaps.medium), label(context.tr('StreamingOnWifi'))],
              _Choices<StreamingQuality>(
                qualities,
                selected: vm.streamingQuality,
                // Bit-perfect output plays the file.
                onChanged: audio.isBitPerfect ? null : (quality) => vm.streamingQuality = quality,
              ),
              if (vm.hasMobileData) ...[
                const SizedBox(height: Gaps.medium),
                label(context.tr('StreamingOnMobileData')),
                _Choices(
                  qualities,
                  selected: vm.mobileStreamingQuality,
                  onChanged: (quality) => vm.mobileStreamingQuality = quality,
                ),
              ],
            ],
            if (audio.hasDeviceChoice) ...[
              if (!tizen) const _CardDivider(),
              label(context.tr('OutputDevice')),
              const SizedBox(height: Gaps.small),
              DropdownButtonFormField<String>(
                initialValue: devices.any((d) => d.id == audio.selectedDevice?.id) ? audio.selectedDevice?.id : null,
                isExpanded: true,
                items: [
                  for (final d in devices)
                    DropdownMenuItem(
                      value: d.id,
                      child: Row(
                        children: [
                          Icon(Icons.speaker_outlined, size: 16, color: colors.textMain),
                          const SizedBox(width: Gaps.medium),
                          Flexible(
                            child: Text(
                              d.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: FontSizes.large, fontWeight: FontWeight.w500),
                            ),
                          ),
                          if (d.driverType.isNotEmpty) ...[
                            const SizedBox(width: Gaps.medium),
                            Flexible(
                              child: Text(
                                '[${d.driverType}]',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: FontSizes.caption, color: colors.textMuted),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                onChanged: (id) => audio.selectDevice(devices.where((d) => d.id == id).firstOrNull),
              ),
              const SizedBox(height: Gaps.small),
              Text(
                audio.hardwareStatusText,
                style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
              ),

              const _CardDivider(),

              LayoutBuilder(
                builder: (context, constraints) {
                  final exclusive = mode(
                    'EXCLUSIVE',
                    QualityTier.silver,
                    context.tr('ExclusiveDescription'),
                    audio.isExclusiveMode,
                    audio.isExclusiveAvailable,
                    audio.setExclusiveMode,
                  );
                  final bitPerfect = mode(
                    'BIT-PERFECT',
                    QualityTier.gold,
                    context.tr('BitPerfectDescription'),
                    audio.isBitPerfect,
                    audio.isBitPerfectAvailable,
                    audio.setBitPerfect,
                  );
                  if (constraints.maxWidth < 420) {
                    return Column(
                      children: [
                        exclusive,
                        const SizedBox(height: Gaps.medium),
                        bitPerfect,
                      ],
                    );
                  }
                  // As tall as each other, whatever they say.
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: exclusive),
                        const SizedBox(width: Gaps.medium),
                        Expanded(child: bitPerfect),
                      ],
                    ),
                  );
                },
              ),
            ],

            const _CardDivider(),

            label(context.tr('SignalPath')),
            const SizedBox(height: Gaps.small),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: colors.surface1, borderRadius: BorderRadius.circular(Radii.small)),
              child: Text(
                audio.signalPath,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['JetBrains Mono', 'Consolas', 'DejaVu Sans Mono', 'Courier New'],
                  fontSize: FontSizes.small,
                  height: 18 / 11.5,
                  color: palette.success,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) => _SettingsCard(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        title: _CardTitle(icon: Icons.palette_outlined, title: context.tr('SettingsAppearanceSection')),
        children: [
          _SettingText(title: context.tr('Language'), hint: context.tr('SettingsLanguageHint')),
          _Choices(
            [for (final language in Localizer.languages) (language.code, language.nativeName)],
            selected: vm.language,
            onChanged: vm.changeLanguage,
          ),
          _gap,
          _SettingText(title: context.tr('Theme'), hint: context.tr('SettingsThemeHint')),
          _Choices(
            [(WiretuneTheme.airy, context.tr('ThemeAiry')), (WiretuneTheme.dark, context.tr('ThemeDark'))],
            selected: vm.theme,
            onChanged: vm.setTheme,
          ),
          const _CardDivider(),
          _SwitchRow(
            title: context.tr('SettingsOnlineLyrics'),
            hint: context.tr('SettingsOnlineLyricsHint'),
            value: vm.useOnlineLyrics,
            onChanged: (v) => vm.useOnlineLyrics = v,
          ),
          _gap,
          _SwitchRow(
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

/// The version, the copyright, the license and where the source is: the GNU AGPL's "Appropriate Legal Notices". A version
/// of Wiretune that someone else modifies has to keep showing them, and to say that it is based on Wiretune (NOTICE.md).
class _AboutCard extends StatelessWidget {
  const _AboutCard();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    final text = TextStyle(fontSize: FontSizes.small, height: 1.45, color: colors.textMuted);
    return _SettingsCard(
      crossAxisAlignment: CrossAxisAlignment.start,
      title: _CardTitle(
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
          _gap,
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
        _gap,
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

/// The server's other accounts, each with Block or Unblock: someone blocked can't send this account recommendations
/// or invites to listen together, and isn't told.
class _FriendsCard extends StatefulWidget {
  const _FriendsCard();

  @override
  State<_FriendsCard> createState() => _FriendsCardState();
}

class _FriendsCardState extends State<_FriendsCard> {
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
      builder: (context, _) => _SettingsCard(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        title: _CardTitle(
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
          _StatusLine(friends.friendsError, isError: true),
        ],
      ),
    );
  }
}

class _HiddenContentCard extends StatelessWidget {
  const _HiddenContentCard();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        final hidden = vm.hiddenItems;
        return _SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.start,
          title: _CardTitle(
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

/// The ten bands of the equalizer, a slider each, low frequencies on the left.
class _EqualizerSliders extends StatelessWidget {
  const _EqualizerSliders({required this.vm});

  final MainViewModel vm;

  static String _label(int hertz) => hertz >= 1000 ? '${hertz ~/ 1000}k' : '$hertz';

  static String _gain(double db) =>
      db.abs() < 0.05 ? '0' : '${db > 0 ? '+' : ''}${db.toStringAsFixed(db % 1 == 0 ? 0 : 1)}';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gains = vm.equalizer.gains;
    const small = 10.0;
    return Row(
      children: [
        for (var i = 0; i < Equalizer.frequencies.length; i++)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _gain(gains[i]),
                  style: TextStyle(fontSize: small, color: colors.textMuted),
                ),
                SizedBox(
                  height: 130,
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: Slider(
                      min: -Equalizer.maxGainDb,
                      max: Equalizer.maxGainDb,
                      divisions: (Equalizer.maxGainDb * 4).round(),
                      value: gains[i].clamp(-Equalizer.maxGainDb, Equalizer.maxGainDb),
                      semanticFormatterCallback: (v) => '${_label(Equalizer.frequencies[i])} Hz ${_gain(v)} dB',
                      onChanged: (v) => vm.setEqualizerBand(i, v, save: false),
                      onChangeEnd: (v) => vm.setEqualizerBand(i, v),
                    ),
                  ),
                ),
                Text(
                  _label(Equalizer.frequencies[i]),
                  style: TextStyle(fontSize: small, color: colors.textMuted),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
