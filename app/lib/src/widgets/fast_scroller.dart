// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../theme/app_theme.dart';
import 'title_bars.dart';

/// A long list's thumb at a phone's right edge, as the music apps have: it shows while the list scrolls and fades a
/// moment after it stops; dragged, it takes the list there, a bubble saying where ([label]: the first letter of the row
/// there, ticking as it changes). Only a list some screens long has it, and only the thumb itself takes a touch: the
/// rows' buttons under the edge stay within reach.
class FastScroller extends StatefulWidget {
  const FastScroller({super.key, required this.label, required this.child});

  final String? Function(double fraction) label;
  final Widget child;

  /// How many screens long a list is at least to have it.
  static const double longEnough = 4;

  @override
  State<FastScroller> createState() => _FastScrollerState();
}

class _FastScrollerState extends State<FastScroller> {
  /// The bar keeps [_edgeGap] from the screen's edge; the touch reaches [_touchWidth] in, to be easy to catch.
  static const double _thumbHeight = 52, _touchWidth = 36, _edgeGap = 3, _bubble = 60;

  ScrollPosition? _position;

  /// How far down the list is, and whether the thumb shows; the thumb follows them, the list doesn't build again.
  final ValueNotifier<double> _fraction = ValueNotifier(0);
  final ValueNotifier<bool> _shown = ValueNotifier(false);

  /// What the bubble says while the thumb is held; null while it isn't.
  final ValueNotifier<String?> _bubbleText = ValueNotifier(null);
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    _fraction.dispose();
    _shown.dispose();
    _bubbleText.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (notification.depth != 0 || metrics.axis != Axis.vertical) return false;
    final context = notification.context;
    if (context != null) _position = Scrollable.maybeOf(context)?.position;
    if (metrics.maxScrollExtent < metrics.viewportDimension * FastScroller.longEnough) {
      _shown.value = false;
      return false;
    }
    _fraction.value = (metrics.pixels / metrics.maxScrollExtent).clamp(0.0, 1.0);
    if (notification is ScrollUpdateNotification || _bubbleText.value != null) {
      _shown.value = true;
      _hideLater();
    }
    return false;
  }

  void _hideLater() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1400), () {
      if (_bubbleText.value == null) _shown.value = false;
    });
  }

  /// Where the thumb's top was when the finger took it, and where the finger was then (on the screen).
  double _grabTop = 0, _grabY = 0;

  void _grab(double top, double fingerY) {
    _grabTop = top;
    _grabY = fingerY;
  }

  /// The finger is at [fingerY] on the screen: the thumb follows it 1:1 from where it was taken, along [track].
  void _drag(double fingerY, double track) {
    final position = _position;
    if (position == null || !position.hasContentDimensions) return;
    final top = _grabTop + fingerY - _grabY;
    final fraction = (top / math.max(1, track - _thumbHeight)).clamp(0.0, 1.0);
    position.jumpTo(fraction * position.maxScrollExtent);
    final text = widget.label(fraction);
    if (text != _bubbleText.value && _bubbleText.value != null) unawaited(HapticFeedback.selectionClick());
    _bubbleText.value = text ?? '';
  }

  void _release() {
    _bubbleText.value = null;
    _hideLater();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final padding = MediaQuery.paddingOf(context);
    final top = padding.top + PinnedTitleBar.height + 8;
    final bottom = padding.bottom + 8;
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Stack(
        children: [
          widget.child,
          Positioned(
            top: top,
            bottom: bottom,
            right: 0,
            width: _touchWidth + _bubble + 16,
            child: LayoutBuilder(
              builder: (context, box) => ValueListenableBuilder<bool>(
                valueListenable: _shown,
                builder: (context, shown, _) => IgnorePointer(
                  ignoring: !shown,
                  child: AnimatedOpacity(
                    opacity: shown ? 1 : 0,
                    duration: const Duration(milliseconds: 220),
                    child: ValueListenableBuilder<double>(
                      valueListenable: _fraction,
                      builder: (context, fraction, _) {
                        final y = fraction * math.max(0, box.maxHeight - _thumbHeight);
                        return Stack(
                          children: [
                            Positioned(
                              right: 0,
                              top: y,
                              width: _touchWidth,
                              height: _thumbHeight,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                // From where the finger came down, so the thumb keeps under it from the first move.
                                dragStartBehavior: DragStartBehavior.down,
                                onVerticalDragStart: (details) {
                                  _grab(y, details.globalPosition.dy);
                                  _drag(details.globalPosition.dy, box.maxHeight);
                                },
                                onVerticalDragUpdate: (details) => _drag(details.globalPosition.dy, box.maxHeight),
                                onVerticalDragEnd: (_) => _release(),
                                onVerticalDragCancel: _release,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: ValueListenableBuilder<String?>(
                                    valueListenable: _bubbleText,
                                    builder: (context, held, _) => Container(
                                      width: 6,
                                      height: _thumbHeight - 8,
                                      margin: const EdgeInsets.only(right: _edgeGap),
                                      decoration: BoxDecoration(
                                        color: held != null ? colors.accent : colors.textMuted.withValues(alpha: 0.7),
                                        borderRadius: BorderRadius.circular(3),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            ValueListenableBuilder<String?>(
                              valueListenable: _bubbleText,
                              builder: (context, text, _) => text == null || text.isEmpty
                                  ? const SizedBox.shrink()
                                  : Positioned(
                                      right: _touchWidth + 8,
                                      // Beside the thumb, but kept inside the area at the ends, where it would be cut.
                                      top: (y + _thumbHeight / 2 - _bubble / 2).clamp(
                                        0.0,
                                        math.max(0.0, box.maxHeight - _bubble),
                                      ),
                                      width: _bubble,
                                      height: _bubble,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(color: colors.accent, shape: BoxShape.circle),
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          // A year fits too.
                                          child: FittedBox(
                                            child: Text(
                                              text,
                                              maxLines: 1,
                                              style: TextStyle(
                                                fontSize: FontSizes.display,
                                                fontWeight: FontWeight.w800,
                                                color: colors.onAccent,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The letter a list of names shows for [text] while dragged by its thumb: its first, without accents, in capitals; # for
/// one that starts with a digit or a sign.
String scrollLetter(String text) {
  final folded = foldForSearch(text.trim());
  if (folded.isEmpty) return '#';
  final first = folded[0].toUpperCase();
  return RegExp(r'\p{L}', unicode: true).hasMatch(first) ? first : '#';
}
