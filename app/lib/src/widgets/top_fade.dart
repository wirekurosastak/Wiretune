// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../platform.dart';

/// The top edge of a list under a header that stays: once the list has scrolled, what goes under it fades out, as at
/// the page's bottom edge; at the list's top nothing does, nor while a table's headers are pinned there
/// ([PinnedColumnHeaders]), under which its rows fade instead. Not on a TV, as at the page's edges.
class TopFade extends StatefulWidget {
  const TopFade({super.key, this.top = 0, required this.child});

  /// What stands over the list's top (a row of its own): what scrolls under it goes, and the fade is below it.
  final double top;

  final Widget child;

  static const double height = 24;

  @override
  State<TopFade> createState() => _TopFadeState();
}

class _TopFadeState extends State<TopFade> {
  /// How much of the fade is there, 0 to 1: it comes in over the first [TopFade.height] of the scroll; and how much of
  /// it is left below [TopFade.top] by the tables' headers pinned there.
  final ValueNotifier<(double, double)> _shown = ValueNotifier((0, 1));

  /// The tables' headers in the list, which take the edge over once they reach it.
  final Set<_PinnedColumnHeadersState> _pinned = {};

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  // The metrics' also tell where a list brought back to its place starts.
  bool _onScroll(Notification notification) {
    final (depth, metrics) = switch (notification) {
      ScrollNotification(:final depth, :final metrics) => (depth, metrics),
      ScrollMetricsNotification(:final depth, :final metrics) => (depth, metrics),
      _ => (-1, null),
    };
    if (depth == 0 && metrics != null) {
      final scrolled = metrics.pixels - metrics.minScrollExtent;
      var below = 1.0;
      for (final headers in _pinned) {
        // Gone as they reach the edge, so as not to fade them.
        if (headers.pinsAt case final pinsAt?) {
          final distance = pinsAt - metrics.minScrollExtent - widget.top - scrolled;
          below = math.min(below, (distance / TopFade.height).clamp(0.0, 1.0));
        }
      }
      _shown.value = ((scrolled / TopFade.height).clamp(0.0, 1.0), below);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (AppPlatform.current.isTv) return widget.child;
    return NotificationListener<Notification>(
      onNotification: _onScroll,
      child: _TopFadeScope(
        state: this,
        child: ValueListenableBuilder<(double, double)>(
          valueListenable: _shown,
          builder: (context, shown, child) => ShaderMask(
            shaderCallback: (rect) {
              final (t, below) = shown;
              final top = (widget.top / rect.height).clamp(0.0, 1.0);
              return LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 1 - t),
                  Colors.black.withValues(alpha: 1 - t),
                  Colors.black.withValues(alpha: 1 - t * below),
                  Colors.black,
                ],
                stops: [0, top, top, ((widget.top + TopFade.height) / rect.height).clamp(top, 1.0)],
              ).createShader(rect);
            },
            blendMode: BlendMode.dstIn,
            child: child,
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

class _TopFadeScope extends InheritedWidget {
  const _TopFadeScope({required this.state, required super.child});

  final _TopFadeState state;

  @override
  bool updateShouldNotify(_TopFadeScope oldWidget) => state != oldWidget.state;
}

/// A table's column headers over its [rows], as slivers: once they reach the top of the list they stay there while
/// the rows go on under them, fading out below them as at the list's edge; at the table's end they go up with it. On a TV
/// they scroll away with the rows: Flutter brings the row a remote goes down to a pinned header's height short of into
/// view.
class PinnedColumnHeaders extends StatefulWidget {
  const PinnedColumnHeaders({super.key, required this.headers, required this.rows});

  final Widget headers;
  final Widget rows;

  @override
  State<PinnedColumnHeaders> createState() => _PinnedColumnHeadersState();
}

class _PinnedColumnHeadersState extends State<PinnedColumnHeaders> {
  final GlobalKey _headers = GlobalKey();
  _TopFadeState? _fade;

  /// The scroll at which the headers reach the top of the list; null before they are laid out.
  double? get pinsAt {
    final sliver = _headers.currentContext?.findRenderObject() as RenderSliver?;
    if (sliver == null || !sliver.attached || sliver.geometry == null) return null;
    return sliver.constraints.precedingScrollExtent;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fade = context.getInheritedWidgetOfExactType<_TopFadeScope>()?.state;
    if (fade == _fade) return;
    _fade?._pinned.remove(this);
    _fade = fade?.._pinned.add(this);
  }

  @override
  void dispose() {
    _fade?._pinned.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SliverMainAxisGroup(
    slivers: [
      if (AppPlatform.current.isTv)
        SliverToBoxAdapter(child: widget.headers)
      else
        PinnedHeaderSliver(key: _headers, child: widget.headers),
      _FadeUnder(sliver: widget.rows),
    ],
  );
}

/// [sliver], fading out where something pinned over it covers it (its overlap), and below that over [TopFade.height].
class _FadeUnder extends SingleChildRenderObjectWidget {
  const _FadeUnder({required Widget sliver}) : super(child: sliver);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderFadeUnder();
}

class _RenderFadeUnder extends RenderProxySliver {
  double _overlap = 0;

  @override
  bool get alwaysNeedsCompositing => child != null;

  @override
  void performLayout() {
    super.performLayout();
    if (constraints.overlap != _overlap) {
      _overlap = constraints.overlap;
      markNeedsPaint();
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null || !geometry!.visible) return;
    final height = geometry!.paintExtent;
    if (_overlap <= 0 || height <= 0 || constraints.axis != Axis.vertical) {
      layer = null;
      context.paintChild(child, offset);
      return;
    }
    final size = Size(constraints.crossAxisExtent, height);
    // Wholly under what covers it; from there coming in, the fade growing as it slides under.
    final covered = (_overlap / height).clamp(0.0, 1.0);
    final clear = ((_overlap + TopFade.height) / height).clamp(covered, 1.0);
    final start = 1 - (_overlap / TopFade.height).clamp(0.0, 1.0);
    final mask = (layer as ShaderMaskLayer?) ?? ShaderMaskLayer();
    mask
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.transparent,
          Colors.black.withValues(alpha: start),
          Colors.black,
        ],
        stops: [0, covered, covered, clear],
      ).createShader(Offset.zero & size)
      ..maskRect = offset & size
      ..blendMode = BlendMode.dstIn;
    layer = mask;
    context.pushLayer(mask, (context, offset) => context.paintChild(child, offset), offset);
  }
}
