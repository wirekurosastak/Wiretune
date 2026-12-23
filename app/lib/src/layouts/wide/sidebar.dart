// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../pages/section_page.dart';
import '../../platform.dart';
import '../../theme/app_theme.dart';
import '../../view_models/app_section.dart';
import '../../view_models/main_view_model.dart';
import '../../widgets/buttons.dart';
import '../wide_layout.dart';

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

class WideSidebar extends StatelessWidget {
  const WideSidebar({super.key});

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
