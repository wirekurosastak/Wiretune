// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'app_scope.dart';
import 'connect_link.dart';
import 'debug/ui_automation_server.dart';
import 'layouts/phone_layout.dart';
import 'layouts/wide_layout.dart';
import 'localization.dart';
import 'platform.dart';
import 'theme/app_theme.dart';
import 'theme/palette.dart';
import 'view_models/main_view_model.dart';
import 'widgets/ambient.dart';
import 'widgets/dialogs.dart';
import 'widgets/tv_focus.dart';

/// The root widget: theme, language, the keyboard and remote shortcuts, the back button, and the layout for the screen.
class WiretuneApp extends StatefulWidget {
  const WiretuneApp({super.key, required this.vm});

  final MainViewModel vm;

  /// Below this width (or on a phone) the phone layout is used; a TV always gets the wide one.
  static const double phoneLayoutWidth = 720;

  /// A phone or tablet whose shorter side is below this is a phone: it gets the phone layout, and stays upright.
  static const double phoneShortestSide = 600;

  @override
  State<WiretuneApp> createState() => _WiretuneAppState();
}

class _WiretuneAppState extends State<WiretuneApp> with WidgetsBindingObserver {
  late final AppLifecycleListener _lifecycle;

  /// The colour of the cover of the song that plays, which the accent is made of (`Palette.accentOf`): null for none,
  /// or a grey one. It stays until the next one's has been read.
  Color? _cover;
  String? _coverPath;

  /// What back can close: the main view model's layers and tabs, the queue, and the open detail pages.
  late final Listenable _backState = Listenable.merge([
    widget.vm,
    widget.vm.player,
    widget.vm.albums,
    widget.vm.artists,
    widget.vm.playlists,
  ]);

  @override
  void initState() {
    super.initState();
    // Before the MaterialApp's own: a link from a QR code is this app's to take, not a route for its navigator.
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(widget.vm.resume()));
    widget.vm.player.addListener(_followCover);
    _followCover();
    widget.vm.addListener(_askMobileQuality);
    widget.vm.addListener(_askConnectLink);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.vm.removeListener(_askMobileQuality);
    widget.vm.removeListener(_askConnectLink);
    widget.vm.player.removeListener(_followCover);
    _lifecycle.dispose();
    super.dispose();
  }

  bool _askingMobileQuality = false;

  /// The phone is on mobile data for the first time: asked once which quality to stream there.
  void _askMobileQuality() {
    if (!widget.vm.asksMobileQuality || _askingMobileQuality) return;
    _askingMobileQuality = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final context = AppScope.navigatorKey.currentContext;
      if (context != null && widget.vm.asksMobileQuality) await askMobileStreamingQuality(context);
      _askingMobileQuality = false;
    });
  }

  bool _askingConnectLink = false;

  /// A link leads to another server than the one this device is signed in to: asked first, as Settings does.
  void _askConnectLink() {
    final vm = widget.vm;
    if (vm.connectLinkToConfirm == null || _askingConnectLink) return;
    _askingConnectLink = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final context = AppScope.navigatorKey.currentContext;
      final link = vm.connectLinkToConfirm;
      if (context != null && link != null) {
        final confirmed = await confirmAction(
          context,
          title: context.tr('SwitchServerConfirm'),
          message: context.trf('SwitchServerConfirmHint', [vm.serverSettings.connectedServerUrl]),
          confirmLabel: context.tr('Connect'),
          destructive: true,
        );
        if (confirmed) {
          unawaited(vm.openConnectLink(link, confirmed: true));
        } else {
          vm.dropConnectLink();
        }
      }
      _askingConnectLink = false;
    });
  }

  /// A QR code's link opened the app while it ran ([ConnectLink]).
  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async {
    final link = ConnectLink.parse('${routeInformation.uri}');
    if (link == null) return false;
    unawaited(widget.vm.openConnectLink(link));
    return true;
  }

  void _followCover() {
    final path = AmbientBackdrop.activeCoverPath(widget.vm, nowPlaying: true);
    if (path == _coverPath) return;
    _coverPath = path;
    if (path == null) return _showCover(null);
    if (CoverColor.isKnown(path)) return _showCover(CoverColor.known(path));
    CoverColor.read(path).then((colour) {
      if (mounted && _coverPath == path) _showCover(colour);
    });
  }

  void _showCover(Color? colour) {
    if (colour != _cover) setState(() => _cover = colour);
  }

  ThemeData _theme(bool isTv) =>
      cachedTheme(accent: Palette.dark.accentOf(_cover), isTv: isTv, desktopFonts: AppPlatform.current.isDesktop);

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    final platform = AppPlatform.current;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        return LanguageScope(
          language: vm.language,
          child: AppScope(
            vm: vm,
            child: RepaintBoundary(
              key: UiAutomationServer.screenshotKey,
              child: MaterialApp(
                navigatorKey: AppScope.navigatorKey,
                title: 'Wiretune',
                debugShowCheckedModeBanner: false,
                showPerformanceOverlay: vm.showPerformanceStats,
                theme: _theme(platform.isTv),
                themeAnimationDuration: const Duration(milliseconds: 350),
                // A remote's arrows move between controls: a slider keeps Left and Right, not Up and Down too; a text
                // field lets them go (TvTextFieldKeys).
                builder: platform.isTv
                    ? (context, child) => MediaQuery(
                        data: MediaQuery.of(context).copyWith(navigationMode: NavigationMode.directional),
                        child: TvTextFieldKeys(child: child!),
                      )
                    : null,
                shortcuts: {
                  ..._defaultShortcuts(platform),
                  // TV remotes: the centre button and the media keys.
                  const SingleActivator(LogicalKeyboardKey.select): const ActivateIntent(),
                  const SingleActivator(LogicalKeyboardKey.gameButtonA): const ActivateIntent(),
                  const SingleActivator(LogicalKeyboardKey.mediaPlayPause): const _PlayerIntent(_PlayerKey.toggle),
                  const SingleActivator(LogicalKeyboardKey.mediaPlay): const _PlayerIntent(_PlayerKey.play),
                  const SingleActivator(LogicalKeyboardKey.mediaPause): const _PlayerIntent(_PlayerKey.pause),
                  const SingleActivator(LogicalKeyboardKey.mediaStop): const _PlayerIntent(_PlayerKey.stop),
                  const SingleActivator(LogicalKeyboardKey.mediaTrackNext): const _PlayerIntent(_PlayerKey.next),
                  const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious): const _PlayerIntent(
                    _PlayerKey.previous,
                  ),
                  const SingleActivator(LogicalKeyboardKey.escape): const _BackIntent(),
                  if (platform.isDesktop) ..._desktopShortcuts(platform),
                },
                actions: {
                  ...WidgetsApp.defaultActions,
                  _BackIntent: CallbackAction<_BackIntent>(onInvoke: (_) => _goBack()),
                  _SearchIntent: CallbackAction<_SearchIntent>(onInvoke: (_) => vm.focusSearch()),
                  _PlayerIntent: _PlayerAction(vm),
                },
                home: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: SystemUiOverlayStyle.light.copyWith(
                    statusBarColor: Colors.transparent,
                    systemNavigationBarColor: Colors.transparent,
                    systemNavigationBarContrastEnforced: false,
                  ),
                  // The system's back comes here only while the app has somewhere to go back to; else the system
                  // takes it and leaves the app, with its own animation. (Android 16 sends a back gesture to the app
                  // only if told beforehand that the app wants it, which the canPop here does.)
                  child: ListenableBuilder(
                    listenable: _backState,
                    builder: (context, child) => PopScope(
                      canPop: !vm.canNavigateBack,
                      onPopInvokedWithResult: (didPop, _) {
                        if (!didPop) _goBack();
                      },
                      child: child!,
                    ),
                    child: vm.startupError != null
                        ? _StartupErrorPage(message: vm.startupError!)
                        : Stack(
                            children: [
                              const Positioned.fill(
                                child: _PhoneUpright(child: ViewedAccentScope(child: _LayoutSwitch())),
                              ),
                              _NoticeHost(vm: vm),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Flutter's own shortcuts, less those of the same keys as the desktop's player controls (Space activates the focused
  /// button there, Ctrl and an arrow scroll): the player's win.
  static Map<ShortcutActivator, Intent> _defaultShortcuts(AppPlatform platform) {
    if (!platform.isDesktop) return WidgetsApp.defaultShortcuts;
    final player = _desktopShortcuts(platform).keys.whereType<SingleActivator>();
    bool taken(ShortcutActivator key) =>
        key is SingleActivator &&
        player.any(
          (own) =>
              own.trigger == key.trigger &&
              own.control == key.control &&
              own.shift == key.shift &&
              own.alt == key.alt &&
              own.meta == key.meta,
        );
    return {
      for (final entry in WidgetsApp.defaultShortcuts.entries)
        if (!taken(entry.key)) entry.key: entry.value,
    };
  }

  /// The keyboard's player controls on a desktop (⌘ in place of Ctrl on a Mac). While a text field has the focus only
  /// the search shortcut applies: the keys type and move the cursor there.
  static Map<ShortcutActivator, Intent> _desktopShortcuts(AppPlatform platform) {
    final mac = platform.isMacOS;
    SingleActivator command(LogicalKeyboardKey key) => SingleActivator(key, control: !mac, meta: mac);
    return {
      const SingleActivator(LogicalKeyboardKey.space): const _PlayerIntent.typing(_PlayerKey.toggle),
      command(LogicalKeyboardKey.keyF): const _SearchIntent(),
      command(LogicalKeyboardKey.arrowRight): const _PlayerIntent.typing(_PlayerKey.next),
      command(LogicalKeyboardKey.arrowLeft): const _PlayerIntent.typing(_PlayerKey.previous),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): const _PlayerIntent.typing(_PlayerKey.forward),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): const _PlayerIntent.typing(_PlayerKey.back),
      command(LogicalKeyboardKey.arrowUp): const _PlayerIntent.typing(_PlayerKey.louder),
      command(LogicalKeyboardKey.arrowDown): const _PlayerIntent.typing(_PlayerKey.quieter),
    };
  }

  /// The view model closes a dialog, the full-screen player, a detail page or returns to the previous tab; when nothing
  /// is left, a phone or TV leaves the app (playback goes on in the background), a desktop window stays.
  void _goBack() {
    // A dialog or a menu goes first (the system's back pops it itself, Escape gets here).
    final navigator = AppScope.navigatorKey.currentState;
    if (navigator != null && navigator.canPop()) {
      navigator.maybePop();
      return;
    }
    if (widget.vm.tryNavigateBack()) return;
    if (!AppPlatform.current.isDesktop) SystemNavigator.pop();
  }
}

class _LayoutSwitch extends StatelessWidget {
  const _LayoutSwitch();

  @override
  Widget build(BuildContext context) {
    final platform = AppPlatform.current;
    final size = MediaQuery.sizeOf(context);
    final phone =
        !platform.isTv &&
        (size.width < WiretuneApp.phoneLayoutWidth ||
            (platform.isMobile && size.shortestSide < WiretuneApp.phoneShortestSide));
    return phone ? const PhoneLayout() : const WideLayout();
  }
}

/// Keeps a phone upright, as TIDAL and Spotify do: held sideways, its floating player and navigation would cover a third
/// of the screen. A tablet, or a foldable opened up, turns freely; a computer or a TV has nothing to turn.
class _PhoneUpright extends StatefulWidget {
  const _PhoneUpright({required this.child});

  final Widget child;

  @override
  State<_PhoneUpright> createState() => _PhoneUprightState();
}

class _PhoneUprightState extends State<_PhoneUpright> {
  bool? _upright;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!AppPlatform.current.isMobile) return;
    final upright = MediaQuery.sizeOf(context).shortestSide < WiretuneApp.phoneShortestSide;
    if (upright == _upright) return;
    _upright = upright;
    unawaited(SystemChrome.setPreferredOrientations(upright ? const [DeviceOrientation.portraitUp] : const []));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Shows the latest [AppNotice] at the top of the screen for a few seconds (an error a little longer), over either
/// layout. It takes no focus, so a TV remote stays where it was; a tap, its close button or a swipe up or sideways (as
/// a phone's own notifications go) dismisses it.
class _NoticeHost extends StatefulWidget {
  const _NoticeHost({required this.vm});

  final MainViewModel vm;

  @override
  State<_NoticeHost> createState() => _NoticeHostState();
}

class _NoticeHostState extends State<_NoticeHost> {
  AppNotice? _notice;
  Timer? _hide;

  /// How far the notice is swiped away, 0 in place to 1 gone: it fades as it goes, as a phone's notification does.
  final ValueNotifier<double> _swiped = ValueNotifier(0);

  /// Thrown away with a swipe: it has gone already, and leaves without the fade.
  bool _thrown = false;

  void Function()? _unsubscribe;

  @override
  void initState() {
    super.initState();
    _unsubscribe = widget.vm.notices.listen(_show);
  }

  @override
  void didUpdateWidget(_NoticeHost old) {
    super.didUpdateWidget(old);
    if (identical(old.vm, widget.vm)) return;
    _unsubscribe?.call();
    _unsubscribe = widget.vm.notices.listen(_show);
  }

  void _show(AppNotice notice) {
    _hide?.cancel();
    _swiped.value = 0;
    setState(() {
      _notice = notice;
      _thrown = false;
    });
    _hide = Timer(Duration(seconds: notice.isError ? 7 : 4), _dismiss);
  }

  void _dismiss() {
    _hide?.cancel();
    if (mounted) setState(() => _notice = null);
  }

  void _throwAway() {
    _thrown = true;
    _dismiss();
  }

  @override
  void dispose() {
    _hide?.cancel();
    _swiped.dispose();
    _unsubscribe?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final notice = _notice;
    final colors = context.colors;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: _thrown ? Duration.zero : const Duration(milliseconds: 200),
            child: notice == null
                ? const SizedBox.shrink()
                // Thrown away up or sideways, fading as it goes; gone, it leaves no room behind to close.
                : Dismissible(
                    key: ObjectKey(notice),
                    direction: DismissDirection.up,
                    resizeDuration: null,
                    onUpdate: (details) => _swiped.value = details.progress,
                    onDismissed: (_) => _throwAway(),
                    child: Dismissible(
                      key: ObjectKey((notice, 'sideways')),
                      direction: DismissDirection.horizontal,
                      resizeDuration: null,
                      onUpdate: (details) => _swiped.value = details.progress,
                      onDismissed: (_) => _throwAway(),
                      child: ValueListenableBuilder<double>(
                        valueListenable: _swiped,
                        builder: (context, swiped, child) =>
                            Opacity(opacity: (1 - 1.5 * swiped).clamp(0.0, 1.0), child: child),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 560),
                            child: Semantics(
                              liveRegion: true,
                              child: ExcludeFocus(
                                // Solid and round, with the hairline edge of the floating bars (and their shadow).
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(Radii.notice),
                                    boxShadow: [
                                      BoxShadow(
                                        color: colors.palette.shadow,
                                        blurRadius: 24,
                                        spreadRadius: -4,
                                        offset: const Offset(0, 8),
                                      ),
                                    ],
                                  ),
                                  child: Material(
                                    color: colors.palette.modal,
                                    borderRadius: BorderRadius.circular(Radii.notice),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(Radii.notice),
                                      onTap: _dismiss,
                                      child: Container(
                                        padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(Radii.notice),
                                          border: Border.all(
                                            color: notice.isError
                                                ? colors.danger.withValues(alpha: 0.6)
                                                : colors.palette.panelBorder,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Icon(
                                              notice.isError
                                                  ? Icons.error_outline_rounded
                                                  : Icons.check_circle_outline_rounded,
                                              size: 20,
                                              // Done and failed in the colours that say so, not the song's.
                                              color: notice.isError ? colors.danger : colors.palette.success,
                                            ),
                                            const SizedBox(width: Gaps.medium),
                                            Expanded(
                                              child: Text(
                                                notice.message,
                                                style: TextStyle(fontSize: FontSizes.body, color: colors.textMain),
                                              ),
                                            ),
                                            if (notice.undo case final undo?)
                                              TextButton(
                                                onPressed: () {
                                                  undo();
                                                  _dismiss();
                                                },
                                                child: Text(context.tr('Undo')),
                                              )
                                            else if (notice.action case (final label, final run))
                                              TextButton(
                                                onPressed: () {
                                                  run();
                                                  _dismiss();
                                                },
                                                child: Text(label),
                                              ),
                                            IconButton(
                                              tooltip: context.tr('TipDismissNotice'),
                                              onPressed: _dismiss,
                                              iconSize: 16,
                                              icon: const Icon(Icons.close_rounded),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// All the player shows when it could not start: why, and where the log is.
class _StartupErrorPage extends StatelessWidget {
  const _StartupErrorPage({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final log = WiretuneLog.logPath;
    return Material(
      color: colors.palette.background,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, size: 40, color: colors.danger),
                  const SizedBox(height: Gaps.medium),
                  Text(
                    context.tr('StartupFailedTitle'),
                    style: TextStyle(fontSize: FontSizes.heading, fontWeight: FontWeight.w800, color: colors.textMain),
                  ),
                  const SizedBox(height: Gaps.medium),
                  SelectableText(
                    message,
                    style: TextStyle(fontSize: FontSizes.name, color: colors.textMain),
                  ),
                  if (log != null) ...[
                    const SizedBox(height: Gaps.medium),
                    SelectableText(
                      context.trf('StartupFailedLog', [log]),
                      style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BackIntent extends Intent {
  const _BackIntent();
}

class _SearchIntent extends Intent {
  const _SearchIntent();
}

enum _PlayerKey { toggle, play, pause, stop, next, previous, forward, back, louder, quieter }

/// What a key asks of the player. A [typing] key (Space, the arrows) belongs to a text field while one has the focus.
class _PlayerIntent extends Intent {
  const _PlayerIntent(this.key) : typing = false;
  const _PlayerIntent.typing(this.key) : typing = true;

  final _PlayerKey key;
  final bool typing;
}

/// A key's command for the player; a typing key is off while a text field has the focus, so it reaches the field.
class _PlayerAction extends Action<_PlayerIntent> {
  _PlayerAction(this._vm);

  final MainViewModel _vm;

  static const Duration _seekStep = Duration(seconds: 10);
  static const double _volumeStep = 5;

  @override
  bool isEnabled(_PlayerIntent intent) =>
      !intent.typing ||
      FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() == null;

  @override
  void invoke(_PlayerIntent intent) {
    final player = _vm.player;
    switch (intent.key) {
      case _PlayerKey.toggle:
        player.togglePlayPause();
      case _PlayerKey.play:
        player.play();
      case _PlayerKey.pause:
        player.pause();
      case _PlayerKey.stop:
        player.stop();
      case _PlayerKey.next:
        player.nextTrack();
      case _PlayerKey.previous:
        player.previousTrack();
      case _PlayerKey.forward || _PlayerKey.back:
        if (player.currentTrack == null) return;
        final step = intent.key == _PlayerKey.forward ? _seekStep : -_seekStep;
        final target = player.position.value + step;
        player.seekTo(target > player.duration ? player.duration : target);
      case _PlayerKey.louder || _PlayerKey.quieter:
        player.stepVolume(intent.key == _PlayerKey.louder ? _volumeStep : -_volumeStep);
    }
  }
}
