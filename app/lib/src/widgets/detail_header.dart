// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';
import 'cover_flight.dart';
import 'page_parts.dart';
import 'title_bars.dart';

/// A detail page's way back in its header, on a phone: room for the top bar's arrow, or without a bar the arrow itself,
/// [text] (where it leads) its tooltip. Elsewhere the row over the page has it ([PinnedTitleBar]).
class BackLink extends StatelessWidget {
  const BackLink({super.key, required this.text, required this.onPressed});

  final String text;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (PhoneChrome.isPhone(context)) {
      // The top bar's arrow stands here, as in TIDAL.
      if (PinnedTitleBar.hasBar(context)) return const SizedBox(height: PinnedTitleBar.height);
      // Without one, the arrow alone where the bar's would be; where it leads is its tooltip.
      return Padding(
        padding: const EdgeInsets.only(left: 4),
        child: SizedBox(
          height: PinnedTitleBar.height,
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox.square(
              dimension: 44,
              child: IconButton(
                tooltip: text,
                onPressed: onPressed,
                icon: Icon(Icons.arrow_back_rounded, size: 24, color: colors.textMain),
              ),
            ),
          ),
        ),
      );
    }
    return const SizedBox.shrink(); // the row over the page has it
  }
}

/// The header of a detail page: the [back] button, then the large artwork (with its [artworkBadge]) beside the labels,
/// the title, a line of details and the buttons (on a phone held upright the artwork sits above, centred, and the
/// labels are left out).
class DetailHeader extends StatelessWidget {
  const DetailHeader({
    super.key,
    required this.artwork,
    required this.tags,
    required this.title,
    this.artworkBadge,
    this.roundArtwork = false,
    this.artworkFlight,
    this.back,
    this.details = const [],
    this.secondaryDetails = const [],
    this.actions = const [],
    this.titleWidget,
  });

  final Widget artwork;

  /// Shown on the artwork's corner, as on the tiles: an album's or a playlist's quality tag.
  final Widget? artworkBadge;

  /// The artwork is round (an artist's picture): so is its shadow and glow.
  final bool roundArtwork;

  /// What the artwork shows, for the cover pressed on a tile or a row to fly into it ([CoverFlightTarget]).
  final String? artworkFlight;
  final Widget? back;

  /// The labels above the title on a wide screen ("ALBUM", "PLAYLIST").
  final List<Widget> tags;
  final String title;

  /// Replaces the title text (a playlist's name, which can be clicked to rename it).
  final Widget? titleWidget;

  /// The details under the title, followed by [secondaryDetails].
  final List<Widget> details;

  /// On an upright phone, the details on a line of their own under [details] when the two don't fit on one.
  final List<Widget> secondaryDetails;
  final List<Widget> actions;

  /// Below this width the artwork sits above the title; from it on (a phone held sideways, a narrow window) beside it,
  /// where the height it saves keeps the tracks in view.
  static const double sideBySideWidth = 600;

  /// Whether the page is narrower than [sideBySideWidth]: the header, and the page around it, are the upright phone's.
  static bool isNarrow(BuildContext context) => MediaQuery.sizeOf(context).width < sideBySideWidth;

  /// The framed artwork, with its shadow and its tag, as what a cover flies into: hidden whole until it lands, and the
  /// sharp artwork laid over the tile's smaller picture on the way.
  Widget _flight(Widget framed) {
    final tag = artworkFlight;
    return tag == null
        ? framed
        : CoverFlightTarget(tag: tag, radius: roundArtwork ? null : Radii.card, arrival: artwork, child: framed);
  }

  /// The title, marked for the bar over the page: one of a line the bar takes over and shrinks into its own, a longer
  /// one (or a playlist's, which renames it) fades over to it. One too long for [maxLines] is set in [longSize], on a
  /// line more.
  Widget _pageTitle(
    BuildContext context,
    TextStyle style, {
    required int maxLines,
    required double longSize,
    TextAlign? textAlign,
  }) {
    if (titleWidget case final widget?) return PinnedTitleBar.pageTitle(context, widget);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Measured in the font it is drawn in (the app's, which a Text takes from around it).
        bool fits(String text, TextStyle style, int lines) {
          final painter = TextPainter(
            text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)),
            maxLines: lines,
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout(maxWidth: constraints.maxWidth);
          final fits = !painter.didExceedMaxLines;
          painter.dispose();
          return fits;
        }

        var lines = maxLines;
        var (:text, style: fitted) = wrapByWords(context, title, style, constraints.maxWidth);
        if (!fits(text, fitted, lines)) {
          lines++;
          (:text, style: fitted) = wrapByWords(
            context,
            title,
            style.copyWith(fontSize: longSize),
            constraints.maxWidth,
          );
        }
        return PinnedTitleBar.pageTitle(
          context,
          Text(text, textAlign: textAlign, maxLines: lines, overflow: TextOverflow.ellipsis, style: fitted),
          shrinkStyle: fits(text, fitted, 1) ? fitted : null,
        );
      },
    );
  }

  /// The wide header's title style; a playlist's editable title uses it too.
  static TextStyle titleStyle(BuildContext context) => TextStyle(
    fontSize: FontSizes.hero,
    height: 1.05,
    letterSpacing: -1.6,
    fontWeight: FontWeight.w900,
    color: context.colors.textMain,
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final narrow = isNarrow(context);
    final dot = Text('•', style: TextStyle(color: colors.textMuted));
    final shadow = [
      BoxShadow(color: colors.palette.shadow, blurRadius: 40, spreadRadius: -8, offset: const Offset(0, 20)),
    ];
    final frame = roundArtwork
        ? BoxDecoration(shape: BoxShape.circle, boxShadow: shadow)
        : BoxDecoration(borderRadius: BorderRadius.circular(Radii.card), boxShadow: shadow);
    final badge = artworkBadge;
    final framed = badge == null
        ? artwork
        : Stack(
            fit: StackFit.expand,
            children: [
              artwork,
              Positioned(left: 10, bottom: 10, child: badge),
            ],
          );
    Widget buildRow(List<Widget> items) => Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: narrow ? WrapAlignment.center : WrapAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[if (i > 0) dot, items[i]],
      ],
    );
    final allDetails = [...details, ...secondaryDetails];
    if (narrow) {
      // The phone's top bar takes the name over once it has reached it: one of a line shrinks into the bar's title,
      // a longer one (or a playlist's, which renames it) fades over to it.
      final titleStyle = TextStyle(
        fontSize: FontSizes.display,
        letterSpacing: -0.6,
        fontWeight: FontWeight.w800,
        color: colors.textMain,
      );
      final narrowTitle = _pageTitle(
        context,
        titleStyle,
        maxLines: 3,
        longSize: FontSizes.heading,
        textAlign: TextAlign.center,
      );
      final detailContent = details.isNotEmpty && secondaryDetails.isNotEmpty
          ? _DetailLines(
              first: buildRow(details),
              separator: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: dot),
              second: buildRow(secondaryDetails),
            )
          : allDetails.isEmpty
          ? null
          : buildRow(allDetails);
      // The phone's header: the 230 px artwork with a glow, the title and the details centred, and a line of buttons
      // as tall as Play (see PlayShuffleButtons), Play over the ⋮ of the rows below.
      return SafeArea(
        bottom: false,
        child: Column(
          children: [
            ?back,
            Padding(
              padding: EdgeInsets.fromLTRB(16, back == null ? 12 : 0, 16, 0),
              child: Column(
                children: [
                  PhoneArtworkStretch(
                    child: _flight(Container(width: 230, height: 230, decoration: frame, child: framed)),
                  ),
                  const SizedBox(height: Gaps.section),
                  // The cover flying up into the artwork goes past them: they come on as it lands.
                  CoverFlightAfter(
                    tag: artworkFlight,
                    child: Column(
                      children: [
                        if (actions.isEmpty) PinnedTitleBar.anchor(context, narrowTitle) else narrowTitle,
                        if (detailContent != null) ...[const SizedBox(height: 6), detailContent],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, PhoneChrome.playEndPadding, 0),
                child: PinnedTitleBar.anchor(
                  context,
                  CoverFlightAfter(
                    tag: artworkFlight,
                    child: SizedBox(
                      height: PhoneChrome.playSize,
                      child: Row(children: [for (final action in actions) Expanded(child: action)]),
                    ),
                  ),
                ),
              ),
            const SizedBox(height: Gaps.small),
          ],
        ),
      );
    }
    final detailRow = allDetails.isEmpty ? null : buildRow(allDetails);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: tags),
        const SizedBox(height: Gaps.medium),
        _pageTitle(context, titleStyle(context), maxLines: 2, longSize: FontSizes.page),
        if (detailRow != null) ...[const SizedBox(height: Gaps.medium), detailRow],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: Gaps.section),
          PinnedTitleBar.anchor(context, Wrap(spacing: 12, runSpacing: 8, children: actions)),
        ],
      ],
    );
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?back,
        Padding(
          padding: EdgeInsets.fromLTRB(30, back == null ? 28 : 6, 30, 28),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _flight(Container(width: 210, height: 210, decoration: frame, child: framed)),
              const SizedBox(width: Gaps.section),
              // The cover flying in from a tile may go past them: they come on as it lands, as on a phone.
              Expanded(
                child: CoverFlightAfter(tag: artworkFlight, child: text),
              ),
            ],
          ),
        ),
      ],
    );
    // The phone's pages reach under the status bar (and, held sideways, a camera's cutout); the wide layout's page
    // never does.
    return PhoneChrome.isPhone(context) ? SafeArea(bottom: false, child: header) : header;
  }
}

/// The phone header's two groups of details: on one line, [separator] between them, when that fits in the width; else
/// [second] on a line under [first], without the separator. Each line is centred.
class _DetailLines extends MultiChildRenderObjectWidget {
  _DetailLines({required Widget first, required Widget separator, required Widget second})
    : super(children: [first, separator, second]);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderDetailLines();
}

class _DetailLinesParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderDetailLines extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _DetailLinesParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _DetailLinesParentData> {
  /// The space between the two lines, as between a [Wrap]'s runs in the header.
  static const double _lineGap = 4;

  bool _oneLine = true;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _DetailLinesParentData) child.parentData = _DetailLinesParentData();
  }

  @override
  void performLayout() {
    final first = firstChild!, separator = childAfter(first)!, second = childAfter(separator)!;
    // Their widths unwrapped decide; then they are laid out in the width there is.
    double width(RenderBox child) => child.getDryLayout(const BoxConstraints()).width;
    _oneLine = width(first) + width(separator) + width(second) <= constraints.maxWidth;
    final loose = BoxConstraints(maxWidth: constraints.maxWidth);
    for (final child in [first, separator, second]) {
      child.layout(loose, parentUsesSize: true);
    }
    final Size size;
    if (_oneLine) {
      final lineWidth = first.size.width + separator.size.width + second.size.width;
      final height = [first.size.height, separator.size.height, second.size.height].reduce(math.max);
      size = constraints.constrain(Size(lineWidth, height));
      var x = (size.width - lineWidth) / 2;
      for (final child in [first, separator, second]) {
        (child.parentData! as _DetailLinesParentData).offset = Offset(x, (height - child.size.height) / 2);
        x += child.size.width;
      }
    } else {
      size = constraints.constrain(
        Size(math.max(first.size.width, second.size.width), first.size.height + _lineGap + second.size.height),
      );
      (first.parentData! as _DetailLinesParentData).offset = Offset((size.width - first.size.width) / 2, 0);
      (second.parentData! as _DetailLinesParentData).offset = Offset(
        (size.width - second.size.width) / 2,
        first.size.height + _lineGap,
      );
    }
    this.size = size;
  }

  /// The children on show: all three on one line, else the two groups.
  Iterable<RenderBox> get _shown sync* {
    final first = firstChild!, separator = childAfter(first)!;
    yield first;
    if (_oneLine) yield separator;
    yield childAfter(separator)!;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in _shown) {
      context.paintChild(child, (child.parentData! as _DetailLinesParentData).offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in _shown.toList().reversed) {
      final offset = (child.parentData! as _DetailLinesParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, transformed) => child.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => _shown.forEach(visitor);
}

/// One of the details under a detail page's title: a count, a release year, a length.
class DetailText extends StatelessWidget {
  const DetailText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(fontSize: FontSizes.body, fontWeight: FontWeight.w500, color: context.colors.textMuted),
  );
}
