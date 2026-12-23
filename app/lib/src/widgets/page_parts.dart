// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A sliver built for the width it is laid out in. A [SliverLayoutBuilder]'s constraints carry the scroll, so it builds
/// again at every step of it (every row of a table, every tile of a grid, at every frame); this one only when the width
/// changes, or when it is rebuilt itself. With [keyOf], only when what that takes from the width changes (a table's
/// columns): a width that changes by the frame (the sidebar sliding in, the window resized) lays it out again, but
/// doesn't build it again; what it builds must then fit any width of the same key.
class SliverWidthBuilder extends StatefulWidget {
  const SliverWidthBuilder({super.key, required this.builder, this.keyOf});

  final Widget Function(BuildContext context, double width) builder;
  final Object? Function(double width)? keyOf;

  @override
  State<SliverWidthBuilder> createState() => _SliverWidthBuilderState();
}

class _SliverWidthBuilderState extends State<SliverWidthBuilder> {
  Object? _key;
  Widget? _sliver;

  @override
  void didUpdateWidget(SliverWidthBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sliver = null;
  }

  @override
  Widget build(BuildContext context) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.crossAxisExtent;
      final key = widget.keyOf?.call(width) ?? width;
      if (key != _key || _sliver == null) {
        _key = key;
        // In a context of its own, which what it looks up (the theme, the phone's chrome) rebuilds when that changes.
        _sliver = Builder(builder: (context) => widget.builder(context, width));
      }
      return _sliver!;
    },
  );
}

/// A [LayoutBuilder] that builds again only when what [keyOf] takes from the constraints changes, or when it is rebuilt
/// itself: in a page whose width changes by the frame (the sidebar sliding in, the window resized), what depends on the
/// height alone, or on a width's threshold, is laid out again but not built again.
class KeyedLayoutBuilder<K> extends StatefulWidget {
  const KeyedLayoutBuilder({super.key, required this.keyOf, required this.builder});

  final K Function(BoxConstraints constraints) keyOf;
  final Widget Function(BuildContext context, K key) builder;

  @override
  State<KeyedLayoutBuilder<K>> createState() => _KeyedLayoutBuilderState<K>();
}

class _KeyedLayoutBuilderState<K> extends State<KeyedLayoutBuilder<K>> {
  K? _key;
  Widget? _child;

  @override
  void didUpdateWidget(KeyedLayoutBuilder<K> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _child = null;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final key = widget.keyOf(constraints);
      if (key != _key || _child == null) {
        _key = key;
        _child = Builder(builder: (context) => widget.builder(context, key));
      }
      return _child!;
    },
  );
}

/// Marks the phone layout, whose pages draw the phone's headers and full-width buttons.
class PhoneChrome extends InheritedWidget {
  const PhoneChrome({super.key, required super.child});

  static bool isPhone(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PhoneChrome>() != null;

  /// The height of every button in a phone's page and detail headers but Play (shuffle, the sort, a filter, a
  /// download, the menu), so a line of them is even.
  static const double controlHeight = 44;

  /// The space at a phone page's sides: its title, its buttons' line and its rows' pictures stand this far in.
  static const double edge = 16;

  /// A list's Play on a phone: a little larger than the buttons beside it, as in Spotify.
  static const double playSize = 48;

  /// How far from the right edge a phone page's Play is centred: over the ⋮ that ends the rows of its list (the list's
  /// 8 px padding, the row's 8 px and half of the 48 px button).
  static const double playCenterInset = 40;

  /// The room right of a phone page's Play: 16 px, as at every phone page's edges.
  static const double playEndPadding = playCenterInset - playSize / 2;

  @override
  bool updateShouldNotify(PhoneChrome oldWidget) => false;
}

/// A small heading over a group of items ("ALBUMS", "LIBRARY").
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.padding = const EdgeInsets.fromLTRB(4, 16, 4, 12)});

  final String text;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: FontSizes.caption,
        letterSpacing: 1.5,
        fontWeight: FontWeight.w800,
        color: context.colors.textMuted,
      ),
    ),
  );
}

/// A message in place of a list that has nothing to show.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.hint, this.actions = const []});

  final IconData icon;
  final String title;
  final String? hint;

  /// Buttons under the message, side by side (wrapping on a narrow screen).
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    // Centers the empty state block naturally on the screen.
    // Anchoring to a consistent reference height (260px) guarantees that:
    // 1. Every empty page (Favorites, Playlists, Albums, etc.) has its icon, title and hint at the exact same vertical level.
    // 2. The block sits comfortably in the true visual center of the window instead of sinking towards the bottom.
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final usableHeight = availableHeight - bottomInset;
        final topSpacing = usableHeight.isFinite ? math.max(20.0, (usableHeight - 260.0) / 2) : 48.0;

        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(32, topSpacing, 32, 32 + bottomInset),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The icon in an orb of the accent: a soft halo, a glass disc and a thin ring.
                  Container(
                    width: 112,
                    height: 112,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [colors.accent.withValues(alpha: 0.28), colors.accent.withValues(alpha: 0)],
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.palette.panel,
                        border: Border.all(color: colors.accent.withValues(alpha: 0.45)),
                        boxShadow: colors.accentGlow(0.8),
                      ),
                      child: Icon(icon, size: 34, color: colors.accent),
                    ),
                  ),
                  const SizedBox(height: Gaps.large),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: FontSizes.heading,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: colors.textMain,
                    ),
                  ),
                  if (hint != null) ...[
                    const SizedBox(height: Gaps.small),
                    Text(
                      hint!,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: FontSizes.body, height: 1.45, color: colors.textMuted),
                    ),
                  ],
                  if (actions.isNotEmpty) ...[
                    const SizedBox(height: Gaps.section),
                    Wrap(spacing: 12, runSpacing: 10, alignment: WrapAlignment.center, children: actions),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// The space at the end of a page: a little air, and the room the phone's floating bars cover.
class PageEndSpace extends StatelessWidget {
  const PageEndSpace({super.key});

  @override
  Widget build(BuildContext context) =>
      SliverToBoxAdapter(child: SizedBox(height: 28 + MediaQuery.paddingOf(context).bottom));
}

/// [title] and [style] for a title over several lines in [width] that breaks only between words, never inside one: each
/// of its bracketed tags ("(Legacy Edition)", "[Remastered]") that fits on a line kept whole (its spaces no-break
/// spaces), so that it goes onto the next line rather than splitting; a longer one breaks between its words; and a word
/// wider than the whole line makes the title just small enough for it.
({String text, TextStyle style}) wrapByWords(BuildContext context, String title, TextStyle style, double width) {
  if (!width.isFinite) return (text: title, style: style);
  final around = DefaultTextStyle.of(context).style;
  final direction = Directionality.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  // Measured in the font it is drawn in (the app's, which a Text takes from around it).
  double widthOf(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: around.merge(style)),
      maxLines: 1,
      textDirection: direction,
      textScaler: scaler,
    )..layout();
    final measured = painter.width;
    painter.dispose();
    return measured;
  }

  final words = title.split(RegExp(r'\s+'));
  double widest(TextStyle style) => words.fold(0.0, (most, word) => math.max(most, widthOf(word, style)));
  var fitted = style;
  final wide = widest(style);
  if (wide > width) {
    // About as much smaller as the word is too wide, then a step at a time until it fits.
    var size = ((around.merge(style).fontSize ?? 14) * width / wide).floorToDouble();
    fitted = style.copyWith(fontSize: size);
    while (size > 8 && widest(fitted) > width) {
      fitted = style.copyWith(fontSize: --size);
    }
  }
  final text = title.replaceAllMapped(_bracketedTag, (match) {
    final tag = match[0]!;
    return widthOf(tag, fitted) <= width ? tag.replaceAll(' ', '\u00A0') : tag;
  });
  return (text: text, style: fitted);
}

final RegExp _bracketedTag = RegExp(r'\([^()]*\)|\[[^\[\]]*\]');

/// A list whose rows fade out towards its top and bottom edges, over a tenth of its height each, as the lyrics' lines
/// do; an edge with nothing past it (the list at its top, or at its end) fades nothing, so the row there shows whole.
class EdgeFade extends StatefulWidget {
  const EdgeFade({super.key, required this.child});

  /// The list (a vertical scroll view).
  final Widget child;

  /// How much of the height each fade takes.
  static const double share = 0.1;

  @override
  State<EdgeFade> createState() => _EdgeFadeState();
}

class _EdgeFadeState extends State<EdgeFade> {
  /// How far each fade has come in, 0 to 1: the top's and the bottom's. The list's measures come a frame after it is
  /// first shown, so until then it is as a list at its top with more below: no frame without the bottom's fade.
  final ValueNotifier<(double, double)> _shown = ValueNotifier((0, 1));

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  // The metrics' also come when the list is first laid out, and when it changes length.
  bool _onScroll(Notification notification) {
    final metrics = switch (notification) {
      ScrollNotification(depth: 0, :final metrics) || ScrollMetricsNotification(depth: 0, :final metrics) => metrics,
      _ => null,
    };
    if (metrics == null || metrics.axis != Axis.vertical || !metrics.hasContentDimensions) return false;
    // Each fade comes in over as much scroll as it is tall.
    final size = math.max(1.0, metrics.viewportDimension * EdgeFade.share);
    _shown.value = (
      ((metrics.pixels - metrics.minScrollExtent) / size).clamp(0.0, 1.0),
      ((metrics.maxScrollExtent - metrics.pixels) / size).clamp(0.0, 1.0),
    );
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<Notification>(
    onNotification: _onScroll,
    child: ValueListenableBuilder<(double, double)>(
      valueListenable: _shown,
      builder: (context, shown, child) {
        final (top, bottom) = shown;
        return ShaderMask(
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 1 - top),
              Colors.black,
              Colors.black,
              Colors.black.withValues(alpha: 1 - bottom),
            ],
            stops: const [0, EdgeFade.share, 1 - EdgeFade.share, 1],
          ).createShader(rect),
          blendMode: BlendMode.dstIn,
          child: child,
        );
      },
      child: widget.child,
    ),
  );
}

/// A rounded card of glass: a faint sheen from its top-left corner and a hairline edge.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.padding, this.hoverColor, this.opaque = false});

  final Widget child;

  /// The space inside the card: 24 px, 18 on a phone, unless given.
  final EdgeInsets? padding;

  /// The border's colour under the mouse (the section's accent); none keeps it unchanged.
  final Color? hoverColor;

  /// A solid card with the panels' edge (the settings), rather than translucent glass.
  final bool opaque;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(Radii.panel);
    return _HoverBorder(
      hoverColor: hoverColor,
      builder: (border) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: opaque ? colors.palette.modal : null,
          gradient: opaque
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [colors.surface2, colors.surface1, colors.palette.glassBackground],
                  stops: const [0, 0.35, 1],
                ),
        ),
        // A Material, so the ink of the tiles and buttons inside is painted on the card.
        child: Material(
          type: MaterialType.transparency,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(color: opaque ? colors.palette.panelBorder : border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(padding: padding ?? EdgeInsets.all(PhoneChrome.isPhone(context) ? 18 : 24), child: child),
        ),
      ),
    );
  }
}

/// Rebuilds [builder] with the border colour for the mouse's state.
class _HoverBorder extends StatefulWidget {
  const _HoverBorder({required this.hoverColor, required this.builder});

  final Color? hoverColor;
  final Widget Function(Color border) builder;

  @override
  State<_HoverBorder> createState() => _HoverBorderState();
}

class _HoverBorderState extends State<_HoverBorder> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final border = _hover && widget.hoverColor != null ? widget.hoverColor! : context.colors.glassBorder;
    if (widget.hoverColor == null) return widget.builder(border);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: widget.builder(border),
    );
  }
}
