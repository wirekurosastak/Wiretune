// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../platform.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../widgets/friends.dart';
import '../../widgets/nav_visualizer.dart';
import '../../widgets/player_controls.dart';
import '../wide_layout.dart';

class WideHeader extends StatelessWidget {
  const WideHeader({super.key});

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
