// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../pages/login_page.dart';
import '../pages/queue_panel.dart';
import '../pages/search_page.dart';
import '../pages/section_page.dart';
import '../platform.dart';
import '../theme/app_theme.dart';
import '../view_models/app_section.dart';
import '../view_models/main_view_model.dart';
import '../widgets/ambient.dart';
import '../widgets/buttons.dart';
import '../widgets/tv_focus.dart';
import '../widgets/update_banner.dart';
import 'wide/header.dart';
import 'wide/player_bar.dart';
import 'wide/sidebar.dart';
import 'wide/status_line.dart';

/// The desktop, tablet and TV layout: the header (logo, search, the mode pills, account, language, theme and, without a
/// system title bar, the window buttons), then floating panels over the ambient backdrop: the sidebar, the page and the
/// player bar, with the status line under them.
class WideLayout extends StatelessWidget {
  const WideLayout({super.key});

  /// The space between the floating panels and around them.
  static const double gap = 10;

  /// Below this width the sidebar shows icons alone, and the header and the player bar leave out what they can spare.
  static const double compactWidth = 1000;

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    return Material(
      color: colors.palette.background,
      child: TvFocusAreas(
        child: ListenableBuilder(
          listenable: vm,
          builder: (context, _) => Stack(
            children: [
              // In the Dark theme the open album's or artist's cover glows in the page's frame, the song's around it.
              Positioned.fill(child: AmbientBackdrop(nowPlaying: vm.theme == WiretuneTheme.dark)),
              // Under the sign-in page nothing takes the focus: a remote's arrows or Tab would go behind it.
              ExcludeFocus(
                excluding: vm.isLoginViewActive,
                child: Column(
                  children: [
                    const TvFocusArea(area: TvArea.header, child: WideHeader()),
                    if (vm.isServerOfflineBannerVisible) const _OfflineBanner(),
                    const UpdateBanner(
                      phone: false,
                      margin: EdgeInsets.fromLTRB(WideLayout.gap, 0, WideLayout.gap, WideLayout.gap),
                    ),
                    Expanded(child: _Body(vm: vm)),
                    const SizedBox(height: gap),
                    const TvFocusArea(area: TvArea.player, child: WidePlayerBar()),
                    const WideStatusLine(),
                  ],
                ),
              ),
              if (vm.isLoginViewActive) Positioned.fill(child: LoginPage(key: ValueKey(vm.connectLinks))),
            ],
          ),
        ),
      ),
    );
  }
}

/// The sidebar and the page. On a computer the sidebar is out of sight to the left, a chevron pulsing at the window's
/// edge now and then ([_EdgeHint]): the mouse there, or the keyboard's focus, brings it out, the page following its
/// edge, and it goes a moment after the mouse leaves it. Its pin ([MainViewModel.isSidebarPinned]) keeps it out. A
/// tablet's and a TV's stays beside the page.
class _Body extends StatefulWidget {
  const _Body({required this.vm});

  final MainViewModel vm;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> with SingleTickerProviderStateMixin {
  late final AnimationController _out = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));

  // Setting off and arriving gently, over a little longer: at the 60 frames a second Linux draws at, a quick start
  // moved it 30 px a frame, which shows as steps on a fast screen (no frame was late: it is the motion).
  late final Animation<double> _curve = CurvedAnimation(parent: _out, curve: Curves.easeInOut);
  late final Animation<Offset> _slide = Tween(begin: const Offset(-1, 0), end: Offset.zero).animate(_curve);
  Timer? _closing;
  bool _wasPinned = false;

  // What holds the sidebar out: the mouse at the window's edge or over the sidebar, or the keyboard's focus in it.
  bool _atEdge = false, _overSidebar = false, _focused = false;

  /// Brings the sidebar out while anything holds it, and takes it away a moment after nothing does.
  void _hold({bool? edge, bool? sidebar, bool? focus}) {
    _atEdge = edge ?? _atEdge;
    _overSidebar = sidebar ?? _overSidebar;
    _focused = focus ?? _focused;
    _closing?.cancel();
    if (_atEdge || _overSidebar || _focused) {
      _out.forward();
      widget.vm.sidebarOpened();
    } else {
      _closing = Timer(const Duration(milliseconds: 350), () {
        if (mounted) _out.reverse();
      });
    }
  }

  @override
  void dispose() {
    _closing?.cancel();
    _out.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gap = WideLayout.gap;
    final content = RepaintBoundary(
      child: _PageFrame(
        framed: widget.vm.theme == WiretuneTheme.dark,
        child: TvFocusArea(
          area: TvArea.content,
          child: FocusTraversalGroup(child: _Content(vm: widget.vm)),
        ),
      ),
    );
    const sidebar = TvFocusArea(area: TvArea.sidebar, child: WideSidebar());
    if (!AppPlatform.current.isDesktop) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: gap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const RepaintBoundary(child: sidebar),
            const SizedBox(width: gap),
            Expanded(child: content),
          ],
        ),
      );
    }
    final pinned = widget.vm.isSidebarPinned;
    // Unpinned under the mouse: it stays out until the mouse leaves.
    if (_wasPinned && !pinned) _out.value = 1;
    _wasPinned = pinned;
    // As wide as the sidebar, with the gaps at its sides; the page follows it as it collapses or comes back.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: WideSidebar.widthOf(context, widget.vm) + 2 * gap),
      duration: WideSidebar.collapse,
      curve: Curves.easeInOutCubic,
      builder: (context, region, _) => Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: region,
            child: SlideTransition(
              position: pinned ? const AlwaysStoppedAnimation(Offset.zero) : _slide,
              child: RepaintBoundary(
                child: MouseRegion(
                  onEnter: (_) => _hold(sidebar: true),
                  onExit: (_) => _hold(sidebar: false),
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onFocusChange: (focused) => _hold(focus: focused),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: gap),
                      child: sidebar,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // The page follows the sidebar's edge, a gap from it, as the sidebar pushes it aside.
          AnimatedBuilder(
            animation: _curve,
            child: content,
            builder: (context, content) => Positioned(
              left: pinned ? region : math.max(gap, _curve.value * region),
              right: gap,
              top: 0,
              bottom: 0,
              child: content!,
            ),
          ),
          if (!pinned)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 28,
              child: IgnorePointer(
                child: FadeTransition(
                  opacity: ReverseAnimation(_out),
                  child: _EdgeHint(quiet: widget.vm.hasOpenedSidebar),
                ),
              ),
            ),
          // The window's left edge: the mouse there brings the sidebar out. There pinned too: a region taken away under
          // the mouse never hears it leave.
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: gap + 4,
            child: MouseRegion(
              opaque: false,
              onEnter: (_) => _hold(edge: true),
              onExit: (_) => _hold(edge: false),
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }
}

/// A chevron at the window's left edge, where the hidden sidebar comes from. Every few seconds it is thrown out to the
/// right and falls back to the edge, bouncing as it lands, as a ball thrown up would; between its hops nothing moves,
/// so no frame is drawn for it. Once the sidebar has been out ([quiet], `MainViewModel.hasOpenedSidebar`) it stays still
/// for good: it has been found.
class _EdgeHint extends StatefulWidget {
  const _EdgeHint({required this.quiet});

  final bool quiet;

  @override
  State<_EdgeHint> createState() => _EdgeHintState();
}

class _EdgeHintState extends State<_EdgeHint> with SingleTickerProviderStateMixin {
  late final AnimationController _hop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  Timer? _first, _every;

  @override
  void initState() {
    super.initState();
    if (!widget.quiet) _start();
  }

  @override
  void didUpdateWidget(_EdgeHint oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.quiet && !oldWidget.quiet) _stop();
  }

  void _start() {
    _first = Timer(const Duration(milliseconds: 1500), _jump);
    _every = Timer.periodic(const Duration(seconds: 7), (_) => _jump());
  }

  void _stop() {
    _first?.cancel();
    _every?.cancel();
  }

  void _jump() => unawaited(_hop.forward(from: 0));

  @override
  void dispose() {
    _stop();
    _hop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      RepaintBoundary(child: CustomPaint(painter: _ChevronPainter(_hop, context.colors.textMuted)));
}

class _ChevronPainter extends CustomPainter {
  _ChevronPainter(this.hop, this.color) : super(repaint: hop);

  final Animation<double> hop;
  final Color color;

  /// How far out it is through a hop, 0 at the edge to 1 at its highest: thrown, slowing as it rises, then falling back
  /// and bouncing as it lands.
  static final Animatable<double> _arc = TweenSequence([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)), weight: 35),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.bounceOut)), weight: 65),
  ]);

  @override
  void paint(Canvas canvas, Size size) {
    final out = _arc.transform(hop.value);
    final x = 4 + 12 * out;
    final y = size.height / 2;
    final paint = Paint()
      ..color = color.withValues(alpha: color.a * (0.5 + 0.35 * out))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(x, y - 8)
        ..lineTo(x + 6, y)
        ..lineTo(x, y + 8),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter oldDelegate) => oldDelegate.color != color;
}

/// The page, in the Dark theme in a black frame of its own, as the sidebar is, with the open album's or artist's
/// cover glowing at its top ([FrameWash]). The page keeps its place in the tree either way, so that changing the theme
/// in Settings leaves it as it was.
class _PageFrame extends StatelessWidget {
  const _PageFrame({required this.framed, required this.child});

  final bool framed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors.palette;
    final radius = BorderRadius.circular(Radii.panel);
    return DecoratedBox(
      decoration: framed
          ? BoxDecoration(
              color: palette.modal,
              borderRadius: radius,
              border: Border.all(color: palette.panelBorder),
            )
          : const BoxDecoration(),
      child: ClipRRect(
        borderRadius: radius,
        child: FrameWashScope(
          child: Stack(fit: StackFit.expand, children: [framed ? const FrameWash() : const SizedBox.shrink(), child]),
        ),
      ),
    );
  }
}

/// The page of the selected section, or the search results, or the queue, fading in. A page opened from another
/// section or the search, and back from it to there, shows at once, as within a section ([MainViewModel.jumps]).
class _Content extends StatelessWidget {
  const _Content({required this.vm});

  final MainViewModel vm;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: vm.player,
    builder: (context, _) {
      final Widget page;
      if (vm.player.isQueueOpen) {
        // A card in the page, not scrolling as a whole: its edge is not faded.
        page = const QueueLyricsPanel(key: ValueKey('queue'));
      } else if (vm.isSearchActive) {
        page = const _PageFade(key: ValueKey('search'), child: SearchResults());
      } else {
        page = _PageFade(key: ValueKey(vm.selectedSection), child: sectionPage(vm.selectedSection));
      }
      return _TilePinch(
        child: AnimatedSwitcher(
          key: ValueKey(vm.jumps),
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          layoutBuilder: (currentChild, previousChildren) =>
              Stack(fit: StackFit.expand, children: [...previousChildren, ?currentChild]),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(begin: const Offset(0, 0.012), end: Offset.zero).animate(animation),
              child: ScaleTransition(scale: Tween(begin: 0.99, end: 1.0).animate(animation), child: child),
            ),
          ),
          child: page,
        ),
      );
    },
  );
}

/// A page's top and bottom edges fade, where it scrolls past them: over [height] on any screen, so that a tall one's
/// fade doesn't reach into the page's title. Not on a TV: the row the remote is on stops at the very edge, and the fade
/// is drawn over the whole page at every frame.
class _PageFade extends StatelessWidget {
  const _PageFade({super.key, required this.child});

  static const double height = 24;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (AppPlatform.current.isTv) return child;
    return ShaderMask(
      shaderCallback: (rect) {
        final part = math.min(0.5, height / math.max(1.0, rect.height));
        return LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Colors.transparent, Colors.black, Colors.black, Colors.transparent],
          stops: [0, part, 1 - part, 1],
        ).createShader(rect);
      },
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }
}

/// Two fingers on a touch screen, or a touchpad's pinch, spread or pinched over the page: its tiles grow or shrink
/// (`MainViewModel.tileSize`), as many columns fitting as their size leaves room for.
class _TilePinch extends StatefulWidget {
  const _TilePinch({required this.child});

  final Widget child;

  @override
  State<_TilePinch> createState() => _TilePinchState();
}

class _TilePinchState extends State<_TilePinch> {
  final Map<int, Offset> _touches = {};
  double? _startSpan;
  double _startSize = MainViewModel.tileSizeDefault;

  double get _span => (_touches.values.first - _touches.values.last).distance;

  /// Two fingers down: the pinch starts from them; any other number of them, none.
  void _begin() {
    _startSize = context.vm.tileSize.value;
    _startSpan = _touches.length == 2 ? _span : null;
  }

  void _resize(double scale) =>
      context.vm.tileSize.value = (_startSize * scale).clamp(MainViewModel.tileSizeMin, MainViewModel.tileSizeMax);

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (event) {
      if (event.kind != PointerDeviceKind.touch) return;
      _touches[event.pointer] = event.position;
      _begin();
    },
    onPointerMove: (event) {
      if (!_touches.containsKey(event.pointer)) return;
      _touches[event.pointer] = event.position;
      final start = _startSpan;
      if (start != null && start > 0 && _touches.length == 2) _resize(_span / start);
    },
    onPointerUp: (event) {
      _touches.remove(event.pointer);
      _begin();
    },
    onPointerCancel: (event) {
      _touches.remove(event.pointer);
      _begin();
    },
    onPointerPanZoomStart: (_) => _startSize = context.vm.tileSize.value,
    onPointerPanZoomUpdate: (event) => _resize(event.scale),
    child: widget.child,
  );
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.fromLTRB(WideLayout.gap, 0, WideLayout.gap, WideLayout.gap),
      decoration: BoxDecoration(
        color: colors.danger.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: colors.danger.withValues(alpha: 0.55)),
      ),
      padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
      child: Row(
        children: [
          Icon(
            vm.serverBannerNeedsSignIn ? Icons.lock_outline_rounded : Icons.cloud_off_rounded,
            color: colors.danger,
            size: 20,
          ),
          const SizedBox(width: Gaps.medium),
          Expanded(
            child: Text(
              vm.serverBannerMessage,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: FontSizes.body, fontWeight: FontWeight.w600, color: colors.textMain),
            ),
          ),
          const SizedBox(width: Gaps.large),
          PressShrink(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              onPressed: vm.serverBannerNeedsSignIn ? vm.showLoginScreen : vm.retryConnectServer,
              icon: Icon(vm.serverBannerNeedsSignIn ? Icons.login_rounded : Icons.refresh_rounded, size: 16),
              label: Text(
                context.tr(vm.serverBannerNeedsSignIn ? 'SignIn' : 'Reconnect'),
                style: const TextStyle(fontSize: FontSizes.small),
              ),
            ),
          ),
          const SizedBox(width: Gaps.small),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: () => vm.navigateTo(AppSection.settings),
            icon: const Icon(Icons.settings_outlined, size: 16),
            label: Text(
              context.tr('NavSettings'),
              style: const TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w400),
            ),
          ),
          const SizedBox(width: Gaps.small),
          IconButton(
            tooltip: context.tr('TipDismissNotice'),
            onPressed: vm.dismissServerBanner,
            iconSize: 16,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}
