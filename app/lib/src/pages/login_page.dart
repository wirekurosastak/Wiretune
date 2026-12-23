// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../platform.dart';
import '../theme/app_theme.dart';
import '../view_models/app_section.dart';
import '../widgets/ambient.dart';
import '../widgets/dialogs.dart';
import '../widgets/nav_visualizer.dart';
import '../widgets/page_parts.dart';
import '../widgets/buttons.dart';

/// The sign-in and account screen. Signed in: the account, Sign out and Back to music. Signed out: the server's
/// address, then either the administrator setup (with the setup code from the server's log) or the sign-in, and on a
/// desktop the way on without a server.
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _url = TextEditingController();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _setupCode = TextEditingController();
  final _urlFocus = FocusNode();
  final _usernameFocus = FocusNode();
  final _setupCodeFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _url.text = context.vm.serverSettings.serverUrl;
    if (AppPlatform.current.isTv) WidgetsBinding.instance.addPostFrameCallback((_) => _focusFirstField());
  }

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _setupCode.dispose();
    _urlFocus.dispose();
    _usernameFocus.dispose();
    _setupCodeFocus.dispose();
    super.dispose();
  }

  /// A remote starts on the field to fill in: the server's address until it answers, then the setup code or the name.
  void _focusFirstField() {
    if (!mounted) return;
    final server = context.vm.serverSettings;
    final field = !server.isServerReachable
        ? _urlFocus
        : server.isSetupRequired
        ? _setupCodeFocus
        : _usernameFocus;
    field.requestFocus();
  }

  void _connect() {
    context.vm.serverSettings
      ..serverUrl = _url.text
      ..connectServer();
  }

  void _submit() {
    final server = context.vm.serverSettings..serverUrl = _url.text;
    server.isSetupRequired
        ? server.setupAdmin(_username.text, _password.text, _setupCode.text)
        : server.login(_username.text, _password.text);
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final server = vm.serverSettings;
    final colors = context.colors;
    return ListenableBuilder(
      listenable: Listenable.merge([server, vm.player]),
      builder: (context, _) => Material(
        color: colors.palette.background,
        child: Stack(
          children: [
            const Positioned.fill(child: AmbientBackdrop()),
            SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.palette.panel,
                        borderRadius: BorderRadius.circular(Radii.panel),
                        boxShadow: [
                          BoxShadow(
                            color: colors.palette.shadow,
                            blurRadius: 60,
                            spreadRadius: -10,
                            offset: const Offset(0, 30),
                          ),
                        ],
                      ),
                      child: GlassCard(
                        hoverColor: colors.accent,
                        padding: const EdgeInsets.fromLTRB(32, 28, 32, 30),
                        child: AutofillGroup(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _brand(context),
                              const SizedBox(height: Gaps.section),
                              if (server.isLoggedIn) ..._signedIn(context) else ..._signedOut(context),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _brand(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(width: 32),
        Expanded(
          child: Column(
            children: [
              NavVisualizer(
                waveTrigger: vm.waveTrigger,
                direction: vm.lastWaveDirection,
                color: colors.accent,
                isPlaying: vm.player.isPlaying,
                width: 52,
                height: 38,
              ),
              const SizedBox(height: Gaps.medium),
              ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (rect) => LinearGradient(
                  colors: [colors.textMain, colors.hover, colors.accent],
                  stops: const [0.3, 0.75, 1],
                ).createShader(rect),
                // On one line with any font: smaller where it doesn't fit.
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'WIRETUNE',
                    style: TextStyle(fontSize: FontSizes.phonePage, letterSpacing: 5, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox.square(
          dimension: 32,
          child: IconButton(
            tooltip: context.tr('TipCloseToPlayer'),
            padding: EdgeInsets.zero,
            onPressed: vm.continueOffline,
            icon: Icon(Icons.close_rounded, size: 20, color: colors.textMain),
          ),
        ),
      ],
    );
  }

  List<Widget> _signedIn(BuildContext context) {
    final vm = context.vm;
    final server = vm.serverSettings;
    final colors = context.colors;
    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: colors.surface1, borderRadius: BorderRadius.circular(Radii.card)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.how_to_reg_rounded, size: 40, color: colors.accent),
                const SizedBox(width: Gaps.medium),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        server.currentUserName,
                        style: TextStyle(
                          fontSize: FontSizes.title,
                          fontWeight: FontWeight.w700,
                          color: colors.textMain,
                        ),
                      ),
                      Text(
                        server.currentUserRole,
                        style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w600, color: colors.accent),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (server.statusMessage.isNotEmpty) ...[
              const SizedBox(height: Gaps.small),
              Text(
                server.statusMessage,
                style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: Gaps.large),
      Row(
        children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
              onPressed: () => confirmAndSignOut(context),
              icon: Icon(Icons.logout_rounded, size: 18, color: colors.danger),
              label: Text(context.tr('SignOut'), style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ),
          const SizedBox(width: Gaps.medium),
          Expanded(
            child: PressShrink(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                onPressed: vm.continueOffline,
                icon: const Icon(Icons.library_music_rounded, size: 18),
                label: Text(context.tr('BackToMusic')),
              ),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _signedOut(BuildContext context) {
    final vm = context.vm;
    final server = vm.serverSettings;
    final colors = context.colors;
    final setup = server.isSetupRequired;
    Widget notice(IconData icon, Widget body) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.palette.warning.withValues(alpha: 0x28 / 255),
        border: Border.all(color: colors.palette.warning.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(Radii.medium),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: colors.palette.warning),
          const SizedBox(width: Gaps.small),
          Expanded(child: body),
        ],
      ),
    );
    final field = <Widget>[
      SectionLabel(context.tr('ServerAddressLabel'), padding: const EdgeInsets.fromLTRB(2, 0, 0, 6)),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _url,
              focusNode: _urlFocus,
              keyboardType: TextInputType.url,
              autofocus: !server.isServerReachable,
              decoration: const InputDecoration(hintText: 'http://192.168.1.10:5200', constraints: _fieldSize),
              onSubmitted: (_) => _connect(),
            ),
          ),
          const SizedBox(width: Gaps.small),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: Size(0, _fieldSize.minHeight),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: server.isConnecting ? null : _connect,
            icon: Icon(Icons.dns_outlined, size: 16, color: colors.accent),
            label: Text(
              context.tr('Connect'),
              style: const TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      if (server.isBusy) ...[const SizedBox(height: Gaps.small), const LinearProgressIndicator(minHeight: 3)],
      if (server.statusMessage.isNotEmpty) ...[
        const SizedBox(height: 6),
        Text(
          server.statusMessage,
          style: TextStyle(fontSize: FontSizes.caption, color: colors.textMuted),
        ),
      ],
    ];
    return [
      ...field,
      if (server.isServerOffline) ...[
        const SizedBox(height: Gaps.medium),
        notice(
          Icons.cloud_off_rounded,
          Text(
            context.tr('ServerUnreachableHint'),
            style: TextStyle(fontSize: FontSizes.small, color: colors.textMain),
          ),
        ),
      ],
      const SizedBox(height: Gaps.large),
      if (setup) ...[
        notice(
          Icons.shield_outlined,
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('FirstRun'),
                style: TextStyle(fontSize: FontSizes.body, fontWeight: FontWeight.w700, color: colors.textMain),
              ),
              const SizedBox(height: Gaps.tiny),
              Text(
                context.tr('FirstRunHint'),
                style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gaps.medium),
        _field(_setupCode, context.tr('SetupCodePlaceholder'), capitalize: true, focusNode: _setupCodeFocus),
        const SizedBox(height: Gaps.medium),
      ],
      _field(
        _username,
        context.tr(setup ? 'AdminUsernamePlaceholder' : 'UsernamePlaceholder'),
        autofill: AutofillHints.username,
        focusNode: _usernameFocus,
      ),
      const SizedBox(height: Gaps.medium),
      _field(
        _password,
        setup ? server.passwordHint : context.tr('PasswordPlaceholder'),
        obscure: true,
        autofill: setup ? AutofillHints.newPassword : AutofillHints.password,
        onSubmitted: _submit,
      ),
      if (!setup) ...[
        const SizedBox(height: Gaps.tiny),
        // The box itself stands under the fields' edge, not the room round it: the whole row takes the tap.
        CheckboxTheme(
          data: CheckboxTheme.of(
            context,
          ).copyWith(visualDensity: const VisualDensity(horizontal: VisualDensity.minimumDensity)),
          child: CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            horizontalTitleGap: Gaps.small,
            title: Text(
              context.tr('StaySignedIn'),
              style: TextStyle(fontSize: FontSizes.small, color: colors.textMain),
            ),
            value: server.stayLoggedIn,
            onChanged: (v) => setState(() => server.stayLoggedIn = v ?? true),
          ),
        ),
      ],
      const SizedBox(height: Gaps.small),
      PressShrink(
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: server.isAuthenticating ? null : _submit,
          icon: Icon(setup ? Icons.admin_panel_settings_outlined : Icons.login_rounded, size: 18),
          label: Text(context.tr(setup ? 'CreateAdminAndSignIn' : 'SignIn')),
        ),
      ),
      if (server.hasAuthError) ...[
        const SizedBox(height: Gaps.medium),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.danger.withValues(alpha: 0x28 / 255),
            border: Border.all(color: colors.danger.withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(Radii.medium),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline_rounded, size: 16, color: colors.danger),
              const SizedBox(width: Gaps.small),
              Expanded(
                child: Text(
                  server.authErrorMessage,
                  style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w600, color: colors.danger),
                ),
              ),
            ],
          ),
        ),
      ],
      if (server.supportsLocalFolder) ...[
        const SizedBox(height: Gaps.large),
        Row(
          children: [
            Expanded(child: Divider(color: colors.glassBorder)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                context.tr('Or'),
                style: TextStyle(fontSize: FontSizes.caption, fontWeight: FontWeight.w700, color: colors.textMuted),
              ),
            ),
            Expanded(child: Divider(color: colors.glassBorder)),
          ],
        ),
        const SizedBox(height: Gaps.large),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
          onPressed: () {
            vm.continueOffline();
            if (vm.library.tracks.isEmpty) vm.navigateTo(AppSection.settings);
          },
          icon: Icon(Icons.folder_open_outlined, size: 18, color: colors.accent),
          label: Text(context.tr('ContinueWithoutServer'), style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    ];
  }

  Widget _field(
    TextEditingController controller,
    String hint, {
    bool obscure = false,
    bool capitalize = false,
    String? autofill,
    VoidCallback? onSubmitted,
    FocusNode? focusNode,
  }) => TextField(
    controller: controller,
    focusNode: focusNode,
    obscureText: obscure,
    obscuringCharacter: '•',
    textCapitalization: capitalize ? TextCapitalization.characters : TextCapitalization.none,
    autofillHints: autofill == null ? null : [autofill],
    decoration: InputDecoration(hintText: hint, constraints: _fieldSize),
    onSubmitted: onSubmitted == null ? null : (_) => onSubmitted(),
  );

  /// The fields are as tall as the buttons beside and under them, or taller with a large font.
  static const BoxConstraints _fieldSize = BoxConstraints(minHeight: 48);
}
