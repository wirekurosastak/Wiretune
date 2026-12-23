// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'package:wiretune_core/wiretune_core.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../pages/login_page.dart';
import '../pages/queue_panel.dart';
import '../pages/search_page.dart';
import '../pages/section_page.dart';
import '../platform.dart';
import '../theme/app_theme.dart';
import '../theme/palette.dart';
import '../view_models/app_section.dart';
import '../view_models/main_view_model.dart';
import '../widgets/ambient.dart';
import '../widgets/badges.dart';
import '../widgets/buttons.dart';
import '../widgets/cover_flight.dart';
import '../widgets/cover_image.dart';
import '../widgets/devices.dart';
import '../widgets/friends.dart';
import '../widgets/links.dart';
import '../widgets/nav_visualizer.dart';
import '../widgets/player_controls.dart';
import '../widgets/spectrum_visualizer.dart';
import '../widgets/track_list.dart';
import '../widgets/track_info.dart';
import '../widgets/tv_focus.dart';
import '../widgets/update_banner.dart';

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
                    const RepaintBoundary(
                      child: TvFocusArea(area: TvArea.header, child: _Header()),
                    ),
                    if (vm.isServerOfflineBannerVisible) const _OfflineBanner(),
                    const UpdateBanner(
                      phone: false,
                      margin: EdgeInsets.fromLTRB(WideLayout.gap, 0, WideLayout.gap, WideLayout.gap),
                    ),
                    Expanded(child: _Body(vm: vm)),
                    const SizedBox(height: gap),
                    const RepaintBoundary(
                      child: TvFocusArea(area: TvArea.player, child: _PlayerBar()),
                    ),
                    const _Footer(),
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
          child: FocusTraversalGroup(
            child: FocusReveal(child: _Content(vm: widget.vm)),
          ),
        ),
      ),
    );
    const sidebar = TvFocusArea(area: TvArea.sidebar, child: _Sidebar());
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
      tween: Tween(end: _Sidebar.widthOf(context, widget.vm) + 2 * gap),
      duration: _Sidebar.collapse,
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

/// Collapses the pinned sidebar to its icons, or brings the whole of it back, as Claude's sidebar button does: a panel
/// with its left part marked.
class _CollapseButton extends StatefulWidget {
  const _CollapseButton();

  @override
  State<_CollapseButton> createState() => _CollapseButtonState();
}

class _CollapseButtonState extends State<_CollapseButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    final collapsed = vm.isSidebarCollapsed;
    final color = _hover ? colors.textMain : colors.textMuted;
    return PopEffect(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: SizedBox.square(
          dimension: 30,
          child: IconButton(
            tooltip: context.tr(collapsed ? 'ExpandSidebar' : 'CollapseSidebar'),
            padding: EdgeInsets.zero,
            style: ButtonStyle(overlayColor: context.focusOnlyOverlay, splashFactory: NoSplash.splashFactory),
            onPressed: () => vm.isSidebarCollapsed = !collapsed,
            icon: CustomPaint(
              size: const Size(17, 15),
              painter: _PanelIcon(color: color),
            ),
          ),
        ),
      ),
    );
  }
}

/// A panel's outline with its left third marked off.
class _PanelIcon extends CustomPainter {
  const _PanelIcon({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final frame = (Offset.zero & size).deflate(0.8);
    canvas.drawRRect(RRect.fromRectAndRadius(frame, const Radius.circular(3)), pen);
    final x = frame.left + frame.width / 3;
    canvas.drawLine(Offset(x, frame.top), Offset(x, frame.bottom), pen);
  }

  @override
  bool shouldRepaint(_PanelIcon oldDelegate) => oldDelegate.color != color;
}

/// A computer's sidebar pin, at its top right: pinned, the sidebar stays out beside the page.
class _PinButton extends StatefulWidget {
  const _PinButton();

  @override
  State<_PinButton> createState() => _PinButtonState();
}

class _PinButtonState extends State<_PinButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    // The pin follows the setting, wherever it is changed from.
    return ListenableBuilder(listenable: vm, builder: (context, _) => _build(context, vm));
  }

  Widget _build(BuildContext context, MainViewModel vm) {
    final colors = context.colors;
    final pinned = vm.isSidebarPinned;
    final color = pinned ? colors.accent : (_hover ? colors.textMain : colors.textMuted);
    return PopEffect(
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: SizedBox.square(
          dimension: 30,
          child: IconButton(
            tooltip: context.tr(pinned ? 'UnpinSidebar' : 'PinSidebar'),
            padding: EdgeInsets.zero,
            style: ButtonStyle(overlayColor: context.focusOnlyOverlay, splashFactory: NoSplash.splashFactory),
            onPressed: () => vm.isSidebarPinned = !pinned,
            icon: AnimatedRotation(
              turns: pinned ? 0 : 0.125,
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              child: Icon(
                pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                size: 17,
                color: color,
                shadows: _hover || pinned ? [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 12)] : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A floating panel: rounded, solid, with a hairline edge.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors.palette;
    final radius = BorderRadius.circular(Radii.panel);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.modal,
        borderRadius: radius,
        border: Border.all(color: palette.panelBorder),
      ),
      child: ClipRRect(borderRadius: radius, child: child),
    );
  }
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
/// fade doesn't reach into the page's title.
class _PageFade extends StatelessWidget {
  const _PageFade({super.key, required this.child});

  static const double height = 24;

  final Widget child;

  @override
  Widget build(BuildContext context) => ShaderMask(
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

// ── Header ──────────────────────────────────────────────────────────────────────────────────────────

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    final compact = MediaQuery.sizeOf(context).width < WideLayout.compactWidth;
    final frameless = AppPlatform.current.hasCustomWindowFrame;
    final content = CustomMultiChildLayout(
      delegate: _HeaderLayout(),
      children: [
        LayoutId(
          id: _HeaderSlot.brand,
          child: Padding(
            padding: const EdgeInsets.only(left: 22),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListenableBuilder(
                  listenable: Listenable.merge([vm, vm.player]),
                  builder: (context, _) => NavVisualizer(
                    waveTrigger: vm.waveTrigger,
                    direction: vm.lastWaveDirection,
                    color: context.colors.accent,
                    isPlaying: vm.player.isPlaying,
                  ),
                ),
                if (!compact) ...[
                  const SizedBox(width: Gaps.medium),
                  // The wordmark fades into the section's colour towards its end.
                  ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (rect) => LinearGradient(
                      colors: [colors.textMain, colors.textMain, colors.hover],
                      stops: const [0, 0.45, 1],
                    ).createShader(rect),
                    child: const Text(
                      'WIRETUNE',
                      style: TextStyle(
                        fontSize: FontSizes.title,
                        letterSpacing: 3.2,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        LayoutId(id: _HeaderSlot.search, child: const _SearchField()),
        LayoutId(
          id: _HeaderSlot.actions,
          child: Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const FriendsButton(iconSize: 21, dimension: 40),
                const SizedBox(width: Gaps.small),
                _HeaderModes(compact: compact),
                if (frameless) const _WindowButtons(),
              ],
            ),
          ),
        ),
      ],
    );
    return SizedBox(
      height: 66,
      // Without a system title bar the header is the title bar: dragging it moves the window, a double click
      // maximizes or restores it. The empty parts of the header reach the drag area behind the controls.
      child: frameless
          ? Stack(
              fit: StackFit.expand,
              children: [
                const DragToMoveArea(child: SizedBox.expand()),
                content,
              ],
            )
          : content,
    );
  }
}

enum _HeaderSlot { brand, search, actions }

/// The header's layout: the brand on the left, the buttons on the right, and the search box in the middle of the window
/// (not of the room between them), as wide as it can be there. Only when that leaves it narrower than [_minCentred]
/// does it move aside into the room between them.
class _HeaderLayout extends MultiChildLayoutDelegate {
  static const double _gap = 16;
  static const double _minCentred = 220;

  @override
  void performLayout(Size size) {
    final loose = BoxConstraints.loose(size);
    final brand = layoutChild(_HeaderSlot.brand, loose);
    final actions = layoutChild(_HeaderSlot.actions, loose);
    positionChild(_HeaderSlot.brand, Offset(0, (size.height - brand.height) / 2));
    positionChild(_HeaderSlot.actions, Offset(size.width - actions.width, (size.height - actions.height) / 2));

    final left = brand.width + _gap;
    final right = size.width - actions.width - _gap;
    final half = size.width / 2;
    // The widest box centred on the window that clears both sides.
    final centred = 2 * math.min<double>(half - left, right - half);
    final room = centred >= _minCentred ? centred : math.max(0.0, right - left);
    final search = layoutChild(_HeaderSlot.search, BoxConstraints(maxWidth: room, maxHeight: size.height));
    final x = ((size.width - search.width) / 2).clamp(left, math.max(left, right - search.width)).toDouble();
    positionChild(_HeaderSlot.search, Offset(x, (size.height - search.height) / 2));
  }

  @override
  bool shouldRelayout(_HeaderLayout oldDelegate) => false;
}

class _SearchField extends StatefulWidget {
  const _SearchField();

  @override
  State<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends State<_SearchField> {
  final TextEditingController _controller = TextEditingController();
  late final FocusNode _focus = FocusNode(onKeyEvent: _escape);
  bool _hover = false;

  /// Escape in a computer's field ends the search and leaves the field, rather than stepping back past it with the
  /// cursor still in it (from an album opened before, with nothing typed). A TV's remote keeps its focus to move on.
  KeyEventResult _escape(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.escape || AppPlatform.current.isTv) {
      return KeyEventResult.ignored;
    }
    context.vm.closeSearch();
    node.unfocus();
    return KeyEventResult.handled;
  }

  late final ValueNotifier<int> _focusRequests = context.vm.searchFocusRequests;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
    _focusRequests.addListener(_focusField);
  }

  void _focusField() {
    _focus.requestFocus();
    _controller.selection = TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
  }

  @override
  void dispose() {
    _focusRequests.removeListener(_focusField);
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  // It follows the query itself: as a const child it isn't rebuilt with the header around it, and the query also
  // changes elsewhere (cleared by back, a result opened, another section).
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: context.vm, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    if (_controller.text != vm.searchQuery) {
      _controller.value = TextEditingValue(
        text: vm.searchQuery,
        selection: TextSelection.collapsed(offset: vm.searchQuery.length),
      );
    }
    final width = MediaQuery.sizeOf(context).width;
    final focused = _focus.hasFocus;
    final radius = BorderRadius.circular(Radii.pill);
    OutlineInputBorder border(Color color, double thickness) => OutlineInputBorder(
      borderRadius: radius,
      borderSide: BorderSide(color: color, width: thickness),
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        constraints: BoxConstraints(
          maxWidth: (width < 900 ? 280 : 420) + (focused ? 40 : 0),
          minHeight: 40,
          maxHeight: 40,
        ),
        decoration: BoxDecoration(borderRadius: radius, boxShadow: focused ? colors.accentGlow(0.8) : const []),
        child: TextField(
          controller: _controller,
          focusNode: _focus,
          // The header's field has no open page of its own: emptied, the search is over, as with Escape.
          onChanged: (text) {
            if (text.isEmpty) {
              vm.closeSearch();
            } else {
              vm.searchQuery = text;
            }
          },
          textInputAction: TextInputAction.search,
          textAlignVertical: TextAlignVertical.center,
          style: TextStyle(fontSize: FontSizes.name, color: colors.textMain),
          decoration: InputDecoration(
            // Not dense, unlike the theme's fields: a dense outline is only as tall as the text and its padding, drawn at
            // the top of the 40 px box, which put the field a little higher than the rest of the header.
            isDense: false,
            hintText: withShortcut(context.tr('SearchPlaceholder'), 'Ctrl+F'),
            filled: true,
            fillColor: colors.palette.modal,
            prefixIcon: Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: Icon(Icons.search_rounded, size: 19, color: focused ? colors.accent : colors.textMuted),
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 42),
            suffixIcon: vm.isSearchActive
                ? IconButton(
                    tooltip: context.tr('TipClearSearch'),
                    onPressed: vm.closeSearch,
                    iconSize: 16,
                    icon: Icon(Icons.cancel_rounded, color: colors.textMuted),
                  )
                : null,
            contentPadding: const EdgeInsets.fromLTRB(4, 8, 16, 8),
            border: border(colors.palette.panelBorder, 1),
            enabledBorder: border(_hover ? colors.palette.glassHighlight : colors.palette.panelBorder, 1),
            focusedBorder: border(colors.accent, 1.5),
          ),
        ),
      ),
    );
  }
}

class _HeaderModes extends StatelessWidget {
  const _HeaderModes({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    return ListenableBuilder(
      listenable: vm.player,
      builder: (context, _) {
        final player = vm.player;
        Widget modeBadge({
          required String label,
          required bool on,
          required QualityTier tier,
          required VoidCallback onTap,
          required String tip,
        }) {
          final bg = on ? MedalColors.bg(tier) : colors.surface1;
          final border = on ? MedalColors.border(tier) : colors.glassBorder;
          final fg = on ? MedalColors.fg(tier) : colors.textMuted;
          return Tooltip(
            message: context.tr(tip),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(Radii.tag),
                onTap: onTap,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: bg,
                    border: Border.all(color: border),
                    borderRadius: BorderRadius.circular(Radii.tag),
                    boxShadow: on
                        ? [BoxShadow(color: fg.withValues(alpha: 0.25), blurRadius: 10, spreadRadius: -2)]
                        : const [],
                  ),
                  child: Text(
                    label,
                    style: TextStyle(
                      color: fg,
                      fontSize: FontSizes.tag,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                      height: 1.3,
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        final modes = !compact && AppPlatform.current.isDesktop && !player.isRemote;
        if (!modes) return const SizedBox.shrink();
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            modeBadge(
              label: 'BIT-PERFECT',
              on: player.isBitPerfect,
              tier: QualityTier.gold,
              onTap: player.toggleBitPerfect,
              tip: 'TipBitPerfect',
            ),
            const SizedBox(width: Gaps.small),
            modeBadge(
              label: 'EXCLUSIVE',
              on: player.isExclusiveMode,
              tier: QualityTier.silver,
              onTap: player.toggleExclusiveMode,
              tip: 'TipExclusive',
            ),
            const SizedBox(width: Gaps.medium),
          ],
        );
      },
    );
  }
}

/// Minimize, maximize/restore and close, for a window without a system title bar.
class _WindowButtons extends StatefulWidget {
  const _WindowButtons();

  @override
  State<_WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<_WindowButtons> with WindowListener {
  bool _maximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((value) {
      if (mounted) setState(() => _maximized = value);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _maximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _maximized = false);

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      _WindowButton(
        icon: Icons.minimize_rounded,
        tooltip: context.tr('TipMinimize'),
        onPressed: windowManager.minimize,
      ),
      const SizedBox(width: Gaps.tiny),
      _WindowButton(
        icon: _maximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
        tooltip: context.tr(_maximized ? 'TipRestore' : 'TipMaximize'),
        onPressed: () => _maximized ? windowManager.unmaximize() : windowManager.maximize(),
      ),
      const SizedBox(width: Gaps.tiny),
      _WindowButton(
        icon: Icons.close_rounded,
        tooltip: context.tr('Close'),
        onPressed: windowManager.close,
        close: true,
      ),
    ],
  );
}

class _WindowButton extends StatefulWidget {
  const _WindowButton({required this.icon, required this.tooltip, required this.onPressed, this.close = false});

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool close;

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final red = widget.close && _hover;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Material(
          color: red ? const Color(0xFFE5484D) : (_hover ? colors.surface2 : Colors.transparent),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: widget.onPressed,
            child: SizedBox(
              width: 30,
              height: 30,
              child: Icon(widget.icon, size: 15, color: red ? Colors.white : colors.textMain),
            ),
          ),
        ),
      ),
    );
  }
}

/// The small dot of the status line, slowly fading in and out while music plays, as the logo breathes; a steady one
/// otherwise and off a computer ([AppPlatform.movesWithMusic]), so that an idle window draws nothing.
class _PulsingDot extends StatefulWidget {
  const _PulsingDot({required this.color, required this.size, required this.pulsing});

  final Color color;
  final double size;
  final bool pulsing;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    _animate();
  }

  @override
  void didUpdateWidget(_PulsingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animate();
  }

  void _animate() {
    final pulse = widget.pulsing && AppPlatform.current.movesWithMusic;
    if (pulse && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!pulse && _controller.isAnimating) {
      // Back to full, then still.
      _controller.animateTo(1, duration: const Duration(milliseconds: 300));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.3, end: 1.0).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
    child: Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.color,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.7), blurRadius: widget.size)],
      ),
    ),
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

// ── Sidebar ─────────────────────────────────────────────────────────────────────────────────────────

class _Sidebar extends StatelessWidget {
  const _Sidebar();

  /// Its icons alone: in a narrow window, or pinned and collapsed ([MainViewModel.isSidebarCollapsed]).
  static bool iconsOnly(BuildContext context, MainViewModel vm) =>
      MediaQuery.sizeOf(context).width < WideLayout.compactWidth ||
      (AppPlatform.current.isDesktop && vm.isSidebarPinned && vm.isSidebarCollapsed);

  static double widthOf(BuildContext context, MainViewModel vm) => iconsOnly(context, vm) ? 68 : 232;

  // Built again as the pin or the collapse changes, as well as with the window.
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: context.vm, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final vm = context.vm;
    final compact = iconsOnly(context, vm);
    final width = widthOf(context, vm);
    // Laid out at its new width at once, the panel around it growing or shrinking to it.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: width),
      duration: collapse,
      curve: Curves.easeInOutCubic,
      builder: (context, shown, child) => SizedBox(width: shown, child: child),
      child: _Panel(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: width,
          maxWidth: width,
          child: ListenableBuilder(
            // The counts follow the library (the view model tells of its changes), the favourites and the playlists.
            listenable: Listenable.merge([vm, vm.player, vm.favorites, vm.playlists]),
            builder: (context, _) {
              final library = vm.library;
              Widget item(AppSection section, String label, int? count, {bool autofocus = false}) => _SidebarItem(
                // Lit under the queue and the lyrics too: they lie over its page, and its button goes back to it.
                selected: vm.selectedTab == section && !vm.isSearchActive,
                icon: sectionIcon(section),
                label: label,
                count: count,
                compact: compact,
                autofocus: autofocus,
                onTap: () => vm.navigateTo(section),
              );
              final pin = AppPlatform.current.isDesktop;
              final list = FocusTraversalGroup(
                child: ListView(
                  // Icons alone: the pin above them, in the middle (and the way back to the whole sidebar under it).
                  padding: EdgeInsets.fromLTRB(
                    compact ? 10 : 12,
                    !pin || !compact ? 18 : (vm.isSidebarPinned && vm.isSidebarCollapsed ? 84 : 50),
                    compact ? 10 : 12,
                    18,
                  ),
                  children: [
                    if (!compact) _GroupTitle(context.tr('SectionLibrary')),
                    item(
                      AppSection.artists,
                      context.tr('NavArtists'),
                      library.artists.length,
                      autofocus: AppPlatform.current.isTv,
                    ),
                    item(AppSection.albums, context.tr('NavAlbums'), library.albums.length),
                    item(AppSection.tracks, context.tr('NavTracks'), library.tracks.length),
                    const SizedBox(height: Gaps.section),
                    if (!compact) _GroupTitle(context.tr('SectionCollection')),
                    item(AppSection.favorites, context.tr('NavFavorites'), vm.favorites.tracks.length),
                    item(AppSection.playlists, context.tr('NavPlaylists'), vm.playlists.allPlaylists.length),
                    // Settings alone needs no heading: the gap sets it apart.
                    const SizedBox(height: Gaps.section),
                    item(AppSection.settings, context.tr('NavSettings'), null),
                  ],
                ),
              );
              if (!pin) return list;
              // Beside the pin, the way to icons alone and back: while pinned, and where the window leaves a choice.
              final collapse = vm.isSidebarPinned && MediaQuery.sizeOf(context).width >= WideLayout.compactWidth;
              const buttons = [_CollapseButton(), _PinButton()];
              return Stack(
                children: [
                  list,
                  Positioned(
                    top: 10,
                    right: compact ? 0 : 10,
                    left: compact ? 0 : null,
                    child: Center(
                      child: !collapse
                          ? const _PinButton()
                          : compact
                          ? const Column(mainAxisSize: MainAxisSize.min, spacing: 4, children: buttons)
                          : const Row(mainAxisSize: MainAxisSize.min, spacing: 2, children: buttons),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// How long the sidebar takes to collapse or come back, the page following it.
  static const Duration collapse = Duration(milliseconds: 200);
}

class _GroupTitle extends StatelessWidget {
  const _GroupTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 0, 10),
    child: Text(
      text,
      style: TextStyle(
        fontSize: FontSizes.caption,
        letterSpacing: 1.6,
        fontWeight: FontWeight.w800,
        color: context.colors.textMuted,
      ),
    ),
  );
}

/// A sidebar entry: the section's icon on a tile, its name and a counter. The selected one is washed in the accent, and
/// its tile lights up in it and glows; the others are neutral.
class _SidebarItem extends StatefulWidget {
  const _SidebarItem({
    required this.selected,
    required this.icon,
    required this.label,
    required this.count,
    required this.compact,
    required this.onTap,
    this.autofocus = false,
  });

  final bool selected;
  final IconData icon;
  final String label;
  final int? count;
  final bool compact;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final selected = widget.selected;
    final color = selected ? colors.accent : colors.neutral;
    const duration = Duration(milliseconds: 260);
    // The tile pops under the mouse: quick, with a small overshoot, rather than the slower fade of the rest. Under the
    // mouse only: a click doesn't move it again.
    final tile = AnimatedScale(
      scale: _hover ? 1.08 : 1,
      duration: const Duration(milliseconds: 170),
      curve: Curves.easeOutBack,
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: selected ? color : color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(Radii.small),
          boxShadow: selected
              ? [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 14, spreadRadius: -2)]
              : const [],
        ),
        child: Icon(widget.icon, color: selected ? colors.onAccent : color, size: 17),
      ),
    );
    final content = Row(
      mainAxisAlignment: widget.compact ? MainAxisAlignment.center : MainAxisAlignment.start,
      children: [
        tile,
        if (!widget.compact) ...[
          const SizedBox(width: Gaps.medium),
          Expanded(
            child: Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: FontSizes.name,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                color: selected ? colors.textMain : colors.textMain.withValues(alpha: 0.85),
              ),
            ),
          ),
          if (widget.count != null)
            Text(
              '${widget.count}',
              style: TextStyle(
                fontSize: FontSizes.caption,
                fontWeight: FontWeight.w700,
                color: selected ? color : colors.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          const SizedBox(width: Gaps.tiny),
        ],
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Tooltip(
        message: widget.compact ? widget.label : '',
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Radii.medium),
              color: selected ? null : (_hover ? colors.surface1 : Colors.transparent),
              gradient: selected
                  ? LinearGradient(colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0.04)])
                  : null,
              border: Border.all(color: selected ? color.withValues(alpha: 0.28) : Colors.transparent),
            ),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                autofocus: widget.autofocus,
                borderRadius: BorderRadius.circular(Radii.medium),
                focusColor: color.withValues(alpha: 0.30),
                onTap: widget.onTap,
                child: SizedBox(
                  height: 46,
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: widget.compact ? 0 : 8),
                    child: content,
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

// ── Player bar ──────────────────────────────────────────────────────────────────────────────────────

/// The floating player bar: the cover and the track on the left, the transport and the seek bar in the middle, the
/// spectrum, the quality and the volume on the right.
class _PlayerBar extends StatelessWidget {
  const _PlayerBar();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final player = vm.player;
    final colors = context.colors;
    final platform = AppPlatform.current;
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < WideLayout.compactWidth;
    // A 540 px middle, narrower when the window is (its two sides keep at least 180 px each).
    final centerWidth = math.min(540.0, math.max(300.0, width - 64 - 2 * 280));
    return Container(
      // The controls and the times grow with the user's font size; the bar grows with them.
      height: 80 + MediaQuery.textScalerOf(context).scale(16),
      margin: const EdgeInsets.symmetric(horizontal: WideLayout.gap),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: colors.palette.modal,
        borderRadius: BorderRadius.circular(Radii.panel),
        border: Border.all(color: colors.palette.panelBorder),
        boxShadow: [
          BoxShadow(color: colors.palette.shadow, blurRadius: 30, spreadRadius: -8, offset: const Offset(0, 12)),
        ],
      ),
      child: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final track = player.currentTrack;
          Widget artist(Track track) => Tooltip(
            message: track.artist,
            child: ArtistLinks(
              track.artistNames,
              hoverColor: colors.accent,
              style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w500, color: colors.textMuted),
              onOpen: vm.openArtistByName,
            ),
          );
          return CustomMultiChildLayout(
            delegate: _PlayerBarLayout(),
            children: [
              LayoutId(
                id: _PlayerBarSlot.track,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _QueueCover(),
                    const SizedBox(width: Gaps.medium),
                    Flexible(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tooltip(
                            message: track?.title ?? '',
                            child: Text(
                              player.nowPlayingTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FontSizes.name,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.1,
                                color: colors.textMain,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          if (player.hasError)
                            Tooltip(
                              message: player.errorMessage!,
                              child: Text(
                                player.errorMessage!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: FontSizes.small, color: colors.danger),
                              ),
                            )
                          else if (track == null)
                            Text(
                              player.nowPlayingArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                            )
                          else if (track.album.trim().isEmpty)
                            artist(track)
                          else
                            _SharedLine(
                              first: artist(track),
                              separator: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(
                                  '•',
                                  style: TextStyle(
                                    fontSize: FontSizes.caption,
                                    color: colors.textMuted.withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                              second: Tooltip(
                                message: track.album,
                                child: LinkText(
                                  track.album,
                                  hoverColor: colors.accent,
                                  style: TextStyle(
                                    fontSize: FontSizes.small,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textMuted,
                                  ),
                                  onTap: () => vm.openAlbumOfTrack(track),
                                ),
                              ),
                            ),
                          if (player.isRemote) ...[
                            const SizedBox(height: 3),
                            const PlayingOnLabel(fontSize: FontSizes.caption),
                          ],
                        ],
                      ),
                    ),
                    // The heart and the track's menu with the rest, as on its row and in the phone's player.
                    if (track != null) ...[
                      const SizedBox(width: Gaps.small),
                      const FavoriteCurrentButton(size: 19, visualDensity: VisualDensity.compact),
                      TrackMenu(track: track, kind: TrackTableKind.tracks, width: 40, iconSize: 19),
                    ],
                  ],
                ),
              ),
              LayoutId(
                id: _PlayerBarSlot.middle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: centerWidth,
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [TransportControls(), SizedBox(height: 2), SeekBar()],
                    ),
                  ),
                ),
              ),
              LayoutId(
                id: _PlayerBarSlot.right,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Spectrum, quality and volume, as many as fit: the volume first, then the quality tag, then the
                    // spectrum in what is left, down to 160 px.
                    final scale = MediaQuery.textScalerOf(context).scale(1);
                    // The devices button (while there are other devices to reach) takes its place first.
                    final devices = player.canReachDevices || player.isRemote;
                    // A computer's volume is a button with its slider above it. A tablet's and a TV's own buttons set
                    // their own volume, but not another device's: a slider in the bar for that, where it fits.
                    final volumeButton = platform.isDesktop;
                    final volumeSlider = !volumeButton && player.isRemote && constraints.maxWidth >= 12 + 36 + 8 + 95;
                    final room =
                        constraints.maxWidth -
                        12 -
                        (volumeButton ? 40 : 0) -
                        (volumeSlider ? 36 + 8 + 95 : 0) -
                        (devices ? 40 : 0) -
                        40 -
                        8;
                    final showTag = !compact && track != null && room >= 125 * scale;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!compact && platform.isDesktop)
                            Flexible(
                              child: LayoutBuilder(
                                builder: (context, space) {
                                  final width = math.min(260.0, space.maxWidth - 14);
                                  if (width < 160) return const SizedBox.shrink();
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SpectrumVisualizer(
                                        bands: player.spectrum,
                                        color: colors.accent,
                                        highlight: colors.hover,
                                        width: width,
                                      ),
                                      const SizedBox(width: Gaps.medium),
                                    ],
                                  );
                                },
                              ),
                            ),
                          // The quality's tag alone, to keep the bar calm; its tooltip tells the bitrate and the BPM.
                          if (showTag) ...[
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: room),
                              // A click tells more: the file and the way it takes to the speakers.
                              child: GestureDetector(
                                onTap: () => showTrackInfo(context),
                                child: QualityTag(
                                  tier: track.format.tier,
                                  spec: track.format.tagSpec,
                                  details: [
                                    if (PlayerTags.bitrateShown(track.format))
                                      context.trf('BitrateKbps', [track.format.bitrateKbps]),
                                    if (track.bpm case final bpm? when bpm > 0) '$bpm BPM',
                                  ].join(' · '),
                                ),
                              ),
                            ),
                            const SizedBox(width: Gaps.small),
                          ],
                          if (volumeButton) const VolumeButton(iconSize: 19, dimension: 40),
                          const SleepTimerButton(iconSize: 19, dimension: 40),
                          if (devices) const DevicesButton(iconSize: 19, dimension: 40),
                          if (volumeSlider) const VolumeControl(sliderWidth: 95),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

enum _PlayerBarSlot { track, middle, right }

/// The player bar's layout: the transport and the seek bar in the middle of the bar, the spectrum, the quality and the
/// volume against its end, and the track from its start, as near the middle as the spectrum comes on the other side.
/// Never nearer than that, but always with the room of a 320 px title, and never past the middle.
class _PlayerBarLayout extends MultiChildLayoutDelegate {
  /// The cover, a 320 px title, the heart and the menu.
  static const double _trackWidth = 58 + 14 + 320 + 8 + 40 + 40;

  @override
  void performLayout(Size size) {
    final middle = layoutChild(_PlayerBarSlot.middle, BoxConstraints.loose(size));
    final side = math.max(0.0, (size.width - middle.width) / 2);
    final right = layoutChild(_PlayerBarSlot.right, BoxConstraints(maxWidth: side, maxHeight: size.height));
    final room = math.min(side, math.max(right.width, _trackWidth));
    final track = layoutChild(_PlayerBarSlot.track, BoxConstraints(maxWidth: room, maxHeight: size.height));
    positionChild(_PlayerBarSlot.track, Offset(0, (size.height - track.height) / 2));
    positionChild(_PlayerBarSlot.middle, Offset(side, (size.height - middle.height) / 2));
    positionChild(_PlayerBarSlot.right, Offset(size.width - right.width, (size.height - right.height) / 2));
  }

  @override
  bool shouldRelayout(_PlayerBarLayout oldDelegate) => false;
}

/// Two texts on a line with [separator] between them, as the artist and the album under the player bar's title: each
/// whole while both fit; else the shorter one whole when it needs less than half the line, the other cut to the rest;
/// else half each.
class _SharedLine extends MultiChildRenderObjectWidget {
  _SharedLine({required Widget first, required Widget separator, required Widget second})
    : super(children: [first, separator, second]);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSharedLine();
}

class _SharedLineParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSharedLine extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SharedLineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SharedLineParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SharedLineParentData) child.parentData = _SharedLineParentData();
  }

  @override
  void performLayout() {
    final first = firstChild!, separator = childAfter(first)!, second = childAfter(separator)!;
    double width(RenderBox child) => child.getDryLayout(const BoxConstraints()).width;
    separator.layout(BoxConstraints(maxWidth: constraints.maxWidth), parentUsesSize: true);
    final room = math.max(0.0, constraints.maxWidth - separator.size.width);
    final (wanted, other) = (width(first), width(second));
    final half = room / 2;
    final firstWidth = wanted + other <= room || wanted <= half ? wanted : (other <= half ? room - other : half);
    first.layout(BoxConstraints(maxWidth: math.min(firstWidth, room)), parentUsesSize: true);
    second.layout(BoxConstraints(maxWidth: room - first.size.width), parentUsesSize: true);
    final children = [first, separator, second];
    final height = children.map((child) => child.size.height).reduce(math.max);
    var x = 0.0;
    for (final child in children) {
      (child.parentData! as _SharedLineParentData).offset = Offset(x, (height - child.size.height) / 2);
      x += child.size.width;
    }
    size = constraints.constrain(Size(x, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// The cover of the current track, which opens and closes the queue: a dark veil with a chevron under the mouse or the
/// keyboard's focus (and while the queue is open), a small chevron at its foot on a touch screen, and a glow of the
/// accent while a track plays. It holds still.
class _QueueCover extends StatelessWidget {
  const _QueueCover();

  // It follows the player itself: as a const child it isn't rebuilt with the bar around it.
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: context.vm.player, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final player = context.vm.player;
    final colors = context.colors;
    final open = player.isQueueOpen;
    return Tooltip(
      message: context.tr('TipQueueToggle'),
      // A remote's arrows and the keyboard reach it too: the queue opens nowhere else on a wide screen. Queued music lands
      // on it.
      child: CoverFlightLanding(
        radius: Radii.medium,
        child: Pressable(
          onPressed: player.toggleQueue,
          builder: (context, lit) => AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(Radii.medium),
              boxShadow: [
                BoxShadow(
                  color: player.isPlaying ? colors.accent.withValues(alpha: 0.4) : colors.palette.shadow,
                  blurRadius: 18,
                  spreadRadius: -4,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(path: player.currentTrack?.coverArtPath, radius: 0),
                // At rest a shade at the cover's foot, under the arrow there; under the mouse, and while the queue is
                // open, a veil over all of it.
                AnimatedOpacity(
                  opacity: lit || open ? 0 : 1,
                  duration: const Duration(milliseconds: 180),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0x8C000000)],
                        stops: [0.45, 1],
                      ),
                    ),
                  ),
                ),
                AnimatedOpacity(
                  opacity: lit ? 1 : (open ? 0.85 : 0),
                  duration: const Duration(milliseconds: 180),
                  child: const ColoredBox(color: Color(0x8C000000)),
                ),
                // One arrow, so the queue and the lyrics are found without the mouse: small at the foot, it slides up to
                // the middle and grows under the mouse, and turns down while they are open.
                AnimatedAlign(
                  alignment: lit || open ? Alignment.center : Alignment.bottomCenter,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: lit || open ? 26 : 18),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (context, size, _) => AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                      child: Icon(Icons.keyboard_arrow_up_rounded, size: size, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Status line ─────────────────────────────────────────────────────────────────────────────────────

class _Footer extends StatelessWidget {
  const _Footer();

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    final compact = MediaQuery.sizeOf(context).width < WideLayout.compactWidth;
    return SizedBox(
      height: 30,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ListenableBuilder(
          listenable: vm.player,
          builder: (context, _) => Row(
            children: [
              if (vm.player.hasError) ...[
                Icon(Icons.error_outline_rounded, size: 14, color: colors.danger),
                const SizedBox(width: Gaps.small),
                Expanded(
                  child: Text(
                    vm.player.errorMessage!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: FontSizes.caption, fontWeight: FontWeight.w600, color: colors.danger),
                  ),
                ),
                Tooltip(
                  message: context.tr('TipDismissError'),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: vm.player.dismissError,
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: Icon(Icons.close_rounded, size: 12, color: colors.textMuted),
                    ),
                  ),
                ),
              ] else ...[
                _PulsingDot(color: colors.palette.success, size: 6, pulsing: vm.player.isPlaying),
                const SizedBox(width: Gaps.small),
                Expanded(
                  child: Text(
                    vm.statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: FontSizes.caption, fontWeight: FontWeight.w600, color: colors.textMuted),
                  ),
                ),
              ],
              if (!compact) ...[
                const SizedBox(width: Gaps.large),
                Text(
                  vm.rightFooterStatusText,
                  style: TextStyle(fontSize: FontSizes.caption, color: colors.textMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
