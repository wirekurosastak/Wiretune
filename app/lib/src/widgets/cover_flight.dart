// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme/app_theme.dart';
import 'cover_image.dart';

/// A cover that flies: from the tile or the row it was tapped on ([CoverFlightSource]) to the artwork of the page that
/// opens ([CoverFlightTarget]), and back to it when that page closes, if the tile is on the screen again; from where
/// it is into the player's cover when its music is queued ([toPlayer], [CoverFlightLanding]); and between the mini
/// player's cover and the full-screen player's, as far as the phone's player sheet is open ([CoverFlightBetween]). The
/// pages swap within one screen, so Flutter's own flights (between routes) can't do it.
abstract final class CoverFlight {
  /// The cover last pressed: what it shows, where it is, its corners, when.
  static ({String tag, Rect rect, double? radius, Widget cover, DateTime at})? _pressed;

  /// The covers on the screen that a flight can land on, by what they show (a preview's over its row's, for one).
  static final Map<String, List<_CoverFlightSourceState>> _sources = {};

  /// The cover showing [tag] on the screen, the last one built if there are several.
  static _CoverFlightSourceState? _source(String tag) {
    for (final source in (_sources[tag] ?? const <_CoverFlightSourceState>[]).reversed) {
      if (source.rect != null) return source;
    }
    return null;
  }

  static void _register(String tag, _CoverFlightSourceState source) => (_sources[tag] ??= []).add(source);

  /// The pages' artworks on the screen, by what they show (a queued page's flies from it).
  static final Map<String, _CoverFlightTargetState> _artworks = {};

  /// The player's cover, where queued music lands.
  static _CoverFlightLandingState? _player;

  /// The music [tag] shows (`album:<id>`, `track:<id>`) was queued: a small copy of its cover, from its tile, row or
  /// page on the screen, arcs into the player's cover, which gives a little bump as it lands. Nothing flies when
  /// neither is on the screen.
  static void toPlayer(String tag) {
    final player = _player;
    final to = player?.rect;
    if (player == null || to == null) return;
    BuildContext? from;
    Rect? rect;
    Widget? cover;
    double? radius;
    if (_source(tag) case final source?) {
      (from, rect, cover, radius) = (source.context, source.rect, source.widget.cover, source.widget.radius);
    } else {
      final artwork = _artworks[tag];
      final found = artwork != null && artwork.mounted ? _rectOf(artwork.context) : null;
      if (found != null) {
        (from, rect, cover, radius) = (
          artwork!.context,
          found,
          artwork.widget.arrival ?? artwork.widget.child,
          artwork.widget.radius,
        );
      }
    }
    if (from == null || rect == null || cover == null) return;
    _fly(
      Overlay.maybeOf(from, rootOverlay: true),
      cover,
      from: rect,
      to: () => player.mounted ? player.rect ?? to : to,
      fromRadius: radius,
      toRadius: player.widget.radius,
      duration: const Duration(milliseconds: 560),
      arc: 90,
      onLanded: () {
        if (!player.mounted) return;
        unawaited(HapticFeedback.lightImpact());
        player.bump();
      },
    );
  }

  static void _unregister(String tag, _CoverFlightSourceState source) {
    final sources = _sources[tag];
    if (sources == null) return;
    sources.remove(source);
    if (sources.isEmpty) _sources.remove(tag);
  }

  /// The tag of the cover a flight is landing on: it waits, hidden, for the flight. Set while a page closes (in the
  /// middle of a build), so the list built next has it hidden from the start; [_landed] tells it when to show again.
  static String? _landing;
  static final ValueNotifier<int> _landed = ValueNotifier(0);

  /// The cover of a page that just closed, flying back: the tile showing it ([tag]) carries it when it is built in the
  /// same frame, so that it is there from the first; else [_CoverFlightTargetState._flyBack] sends it a frame later.
  static ({String tag, Rect from, Widget cover, double? radius})? _returning;

  /// The artwork of a page that just closed, and where it was on the screen, for the frame it closes in: the page that
  /// opens in its place from a pressed cover shows it in its own artwork's place until that cover has flown in over it,
  /// rather than an empty place (an album opened from its artist's page, over the artist's picture).
  static ({Rect rect, Widget artwork})? _leftBehind;

  static void _land(String tag) {
    if (_landing != tag) return;
    _landing = null;
    _landed.value++;
  }

  /// How long a cover takes to fly [distance] pixels: longer the further it goes, so that it moves at most about
  /// 90 px a frame at 60 fps (the most Linux draws), where a fixed time made a flight across the screen jump.
  static Duration _durationFor(double distance) =>
      Duration(milliseconds: (300 + 0.12 * distance).clamp(300.0, 520.0).round());

  /// A press opens the page within this long, or the cover doesn't fly.
  static const Duration _pressToOpen = Duration(milliseconds: 1500);

  /// Where [context]'s box is on the screen; null for one not laid out, or not placed on the screen at all (a list's
  /// row kept alive out of sight has no place: its transform is zero).
  static Rect? _rectOf(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    return rect.isFinite ? rect : null;
  }

  /// [cover] flies over everything in [overlay] (none: it lands at once), as a [_Flight] in an entry of its own: for
  /// flights set off by an event (queued music). A page's flights are carried by what is built in the frame the page
  /// changes in (its artwork, the tile it lands on), as that frame can't add to the overlay.
  static void _fly(
    OverlayState? overlay,
    Widget cover, {
    required Rect from,
    required Rect? Function() to,
    required double? fromRadius,
    required double? toRadius,
    required VoidCallback onLanded,
    Duration? duration,
    double arc = 0,
  }) {
    if (overlay == null || !overlay.mounted) {
      onLanded();
      return;
    }
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => _Flight(
        cover: cover,
        from: from,
        to: to,
        fromRadius: fromRadius,
        toRadius: toRadius,
        duration: duration,
        arc: arc,
        onLanded: () {
          entry.remove();
          entry.dispose();
          onLanded();
        },
      ),
    );
    overlay.insert(entry);
  }
}

/// A cover a flight can start from and come back to: [builder] draws the tile or the row with it (a press anywhere on
/// them counts), [cover] being what flies.
class CoverFlightSource extends StatefulWidget {
  const CoverFlightSource({
    super.key,
    required this.tag,
    required this.radius,
    required this.cover,
    required this.builder,
  });

  /// What the cover shows (`album:<id>`), the same as its page's [CoverFlightTarget.tag].
  final String tag;

  /// The cover's corners (null: it is round).
  final double? radius;
  final Widget cover;
  final Widget Function(BuildContext context, Widget cover) builder;

  @override
  State<CoverFlightSource> createState() => _CoverFlightSourceState();
}

class _CoverFlightSourceState extends State<CoverFlightSource> {
  final GlobalKey _cover = GlobalKey();
  final OverlayPortalController _flight = OverlayPortalController();

  /// The cover flying back onto this one from the page that closed, while it does.
  ({String tag, Rect from, Widget cover, double? radius})? _returning;

  /// Under [NoCoverFlights]: only measured, never shown, so just the cover.
  late final bool _measuredOnly = context.getInheritedWidgetOfExactType<NoCoverFlights>() != null;

  @override
  void initState() {
    super.initState();
    if (!_measuredOnly) CoverFlight._register(widget.tag, this);
  }

  @override
  void didUpdateWidget(CoverFlightSource oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_measuredOnly || oldWidget.tag == widget.tag) return;
    CoverFlight._unregister(oldWidget.tag, this);
    CoverFlight._register(widget.tag, this);
  }

  @override
  void dispose() {
    if (!_measuredOnly) {
      if (_returning != null) {
        // Gone with its list in mid-flight. The other tiles hear of it after the frame: in it, the tree is locked.
        final tag = widget.tag;
        WidgetsBinding.instance.addPostFrameCallback((_) => CoverFlight._land(tag));
      }
      CoverFlight._unregister(widget.tag, this);
    }
    super.dispose();
  }

  void _landed() {
    if (!mounted) return;
    CoverFlight._land(widget.tag);
    _flight.hide();
    setState(() => _returning = null);
  }

  Rect? get rect {
    final context = _cover.currentContext;
    return context == null ? null : CoverFlight._rectOf(context);
  }

  @override
  Widget build(BuildContext context) {
    if (_measuredOnly) return widget.builder(context, widget.cover);
    // Built as the page that showed this cover closes: the flight back is this cover's to carry, from this frame on.
    if (CoverFlight._returning case final flight? when flight.tag == widget.tag) {
      CoverFlight._returning = null;
      _returning = flight;
      _flight.show();
    }
    return Listener(
      onPointerDown: (_) {
        final rect = this.rect;
        if (rect == null) return;
        CoverFlight._pressed = (
          tag: widget.tag,
          rect: rect,
          radius: widget.radius,
          cover: widget.cover,
          at: DateTime.now(),
        );
      },
      child: OverlayPortal(
        overlayLocation: OverlayChildLocation.rootOverlay,
        controller: _flight,
        overlayChildBuilder: (context) {
          final flight = _returning!;
          return _Flight(
            cover: flight.cover,
            from: flight.from,
            // The list grows into place as it comes back, and this cover with it.
            to: () => rect ?? CoverFlight._source(widget.tag)?.rect,
            fromRadius: flight.radius,
            toRadius: widget.radius,
            onLanded: _landed,
          );
        },
        child: widget.builder(
          context,
          KeyedSubtree(
            key: _cover,
            child: ValueListenableBuilder<int>(
              valueListenable: CoverFlight._landed,
              builder: (context, _, child) =>
                  Opacity(opacity: CoverFlight._landing == widget.tag ? 0 : 1, child: child),
              child: widget.cover,
            ),
          ),
        ),
      ),
    );
  }
}

/// Covers under it neither start a flight nor take one: a list's prototype row, which is only measured.
class NoCoverFlights extends InheritedWidget {
  const NoCoverFlights({super.key, required super.child});

  @override
  bool updateShouldNotify(NoCoverFlights oldWidget) => false;
}

/// A page's artwork that a cover flies into when it opens from a press on that cover ([CoverFlightSource]), and back
/// out of when it closes. Hidden while the cover is on its way.
class CoverFlightTarget extends StatefulWidget {
  const CoverFlightTarget({super.key, required this.tag, required this.radius, this.arrival, required this.child});

  final String tag;

  /// The artwork's corners (null: it is round).
  final double? radius;

  /// The artwork alone, sharp, laid over the flying cover (the tile's smaller picture) as it loads.
  final Widget? arrival;
  final Widget child;

  @override
  State<CoverFlightTarget> createState() => _CoverFlightTargetState();
}

class _CoverFlightTargetState extends State<CoverFlightTarget> {
  bool _waiting = false;
  ScrollPosition? _position;
  final OverlayPortalController _flight = OverlayPortalController();

  /// The pressed cover flying in, while it does: what it shows, where from, its corners.
  ({Widget cover, Rect from, double? radius})? _arriving;

  /// How far through its flight the cover flying in is: 1 once it has landed, or when none flies in
  /// ([CoverFlightAfter]).
  final ValueNotifier<double> _flown = ValueNotifier(1);

  /// The artwork of the page this one replaced ([CoverFlight._leftBehind]), in this one's place while the pressed cover
  /// flies in over it.
  ({Rect rect, Widget artwork})? _standIn;

  /// Where the artwork is on the screen, kept up to date while the page scrolls: a closed page can't be measured.
  Rect? _rect;

  /// What flew in, to fly back out; a page opened otherwise (by a link, from the search) sends its
  /// [CoverFlightTarget.arrival] to its tile.
  Widget? _cover;

  /// The screen's overlay, the flights' sky: kept, as a closing page can't look it up.
  OverlayState? _overlay;

  /// The screen's size, kept for the same reason.
  Size? _screen;

  @override
  void initState() {
    super.initState();
    CoverFlight._artworks[widget.tag] = this;
    final pressed = CoverFlight._pressed;
    if (pressed != null &&
        pressed.tag == widget.tag &&
        DateTime.now().difference(pressed.at) < CoverFlight._pressToOpen) {
      CoverFlight._pressed = null;
      _waiting = true;
      _cover = pressed.cover;
      final arrival = widget.arrival;
      _arriving = (
        cover: arrival == null
            ? pressed.cover
            : Stack(fit: StackFit.expand, children: [pressed.cover, CoverImage.withoutPlaceholders(arrival)]),
        from: pressed.rect,
        radius: pressed.radius,
      );
      _standIn = CoverFlight._leftBehind;
      _flown.value = 0;
      _flight.show();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });
  }

  void _arrived() {
    if (!mounted) return;
    _measure();
    _flight.hide();
    _flown.value = 1;
    setState(() {
      _waiting = false;
      _arriving = null;
      _standIn = null;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _overlay = Overlay.maybeOf(context, rootOverlay: true);
    _screen = MediaQuery.maybeSizeOf(context);
    final position = Scrollable.maybeOf(context)?.position;
    if (position == _position) return;
    _position?.removeListener(_measure);
    _position = position?..addListener(_measure);
  }

  void _measure() => _rect = CoverFlight._rectOf(context) ?? _rect;

  @override
  void deactivate() {
    _leaveBehind();
    _flyBack();
    super.deactivate();
  }

  /// The page closes: its artwork, if it was on the screen, stays for the page that opens in its place in this frame
  /// ([CoverFlight._leftBehind]).
  void _leaveBehind() {
    final rect = _rect;
    final screen = _screen;
    if (rect == null || screen == null || !rect.overlaps(Offset.zero & screen)) return;
    final left = (rect: rect, artwork: widget.child);
    CoverFlight._leftBehind = left;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (identical(CoverFlight._leftBehind, left)) CoverFlight._leftBehind = null;
    });
  }

  @override
  void dispose() {
    _position?.removeListener(_measure);
    if (CoverFlight._artworks[widget.tag] == this) CoverFlight._artworks.remove(widget.tag);
    _flown.dispose();
    super.dispose();
  }

  /// The page closes: the cover flies back to its tile, if the tile is on the screen. A tile built in this frame (the
  /// list coming back) carries it from the start ([CoverFlight._returning]); one that was there already, a frame later.
  void _flyBack() {
    final from = _rect;
    final cover = _cover ?? widget.arrival;
    if (from == null || cover == null) return;
    _cover = null;
    final tag = widget.tag;
    final radius = widget.radius;
    final overlay = _overlay;
    if (overlay == null || !overlay.mounted) return;
    CoverFlight._landing = tag;
    final flight = (tag: tag, from: from, cover: cover, radius: radius);
    CoverFlight._returning = flight;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!identical(CoverFlight._returning, flight)) return; // a tile took it
      CoverFlight._returning = null;
      final source = CoverFlight._source(tag);
      final to = source?.rect;
      final screen = overlay.mounted ? MediaQuery.maybeSizeOf(overlay.context) : null;
      void landed() => CoverFlight._land(tag);

      final onScreen = screen == null ? null : Offset.zero & screen;
      if (source == null ||
          to == null ||
          onScreen == null ||
          !onScreen.overlaps(to) ||
          !onScreen.overlaps(from) ||
          !overlay.mounted) {
        landed();
        return;
      }
      CoverFlight._fly(
        overlay,
        cover,
        from: from,
        // The list grows into place as it comes back, and its tile with it.
        to: () => CoverFlight._source(tag)?.rect ?? to,
        fromRadius: radius,
        toRadius: source.widget.radius,
        onLanded: landed,
      );
    });
  }

  @override
  Widget build(BuildContext context) => OverlayPortal(
    overlayLocation: OverlayChildLocation.rootOverlay,
    controller: _flight,
    overlayChildBuilder: (context) {
      final arriving = _arriving!;
      return _Flight(
        cover: arriving.cover,
        from: arriving.from,
        // Towards where the artwork is when it gets there: the page grows into place as it comes in.
        to: () => mounted ? CoverFlight._rectOf(this.context) ?? _rect : _rect,
        fromRadius: arriving.radius,
        toRadius: widget.radius,
        onProgress: (progress) => _flown.value = progress,
        onLanded: _arrived,
      );
    },
    child: Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Opacity(opacity: _waiting ? 0 : 1, child: widget.child),
        if (_standIn case final standIn? when _waiting)
          Positioned.fill(
            child: IgnorePointer(
              child: FittedBox(
                child: SizedBox.fromSize(size: standIn.rect.size, child: standIn.artwork),
              ),
            ),
          ),
      ],
    ),
  );
}

/// [child], under the artwork that shows [tag] on a page, kept out of sight while the pressed cover flies into that
/// artwork over it, as in YouTube Music's player: it comes on as the cover lands, once it has gone past. Just [child]
/// when no cover flies in.
class CoverFlightAfter extends StatelessWidget {
  const CoverFlightAfter({super.key, required this.tag, required this.child});

  /// The artwork's, as its [CoverFlightTarget] has it; null: none flies.
  final String? tag;
  final Widget child;

  /// How far through its flight it comes on: the cover, flying in from below, is about to land and past it.
  static const double _from = 0.8;

  @override
  Widget build(BuildContext context) {
    // Built after the artwork above it, which took the flight on in that frame.
    final flown = CoverFlight._artworks[tag]?._flown;
    if (flown == null) return child;
    return ValueListenableBuilder<double>(
      valueListenable: flown,
      builder: (context, progress, child) => AnimatedOpacity(
        opacity: progress >= _from ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        child: child,
      ),
      child: child,
    );
  }
}

/// The player's cover (the mini player's, the player bar's), where the cover of queued music lands
/// ([CoverFlight.toPlayer]): it gives a little bump when one does.
class CoverFlightLanding extends StatefulWidget {
  const CoverFlightLanding({super.key, required this.radius, required this.child});

  /// The cover's corners.
  final double radius;
  final Widget child;

  @override
  State<CoverFlightLanding> createState() => _CoverFlightLandingState();
}

class _CoverFlightLandingState extends State<CoverFlightLanding> with SingleTickerProviderStateMixin {
  late final AnimationController _bump = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));

  @override
  void initState() {
    super.initState();
    CoverFlight._player = this;
  }

  @override
  void dispose() {
    if (CoverFlight._player == this) CoverFlight._player = null;
    _bump.dispose();
    super.dispose();
  }

  Rect? get rect => CoverFlight._rectOf(context);

  void bump() => _bump.forward(from: 0);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _bump,
    builder: (context, child) => Transform.scale(scale: 1 + 0.14 * math.sin(math.pi * _bump.value), child: child),
    child: widget.child,
  );
}

/// A cover in flight held by something other than a clock: [progress] of the way from [from] (0) to [to] (1), such as
/// the phone's player sheet under a finger or on its way. Its corners round from [fromRadius] to [toRadius]; each frame
/// shows it blurred along the way it went since the last, as a flight is, but drawn straight from its picture ([image];
/// without one, in its placeholder's colour): all the blur's copies in one layer, where a flight's widget takes a layer
/// for each, more than a phone draws in a frame at a full-screen player's cover's size. In a [Stack].
class CoverFlightBetween extends StatefulWidget {
  const CoverFlightBetween({
    super.key,
    required this.progress,
    required this.from,
    required this.to,
    this.rise = 0,
    required this.fromRadius,
    required this.toRadius,
    required this.image,
  });

  final double progress;
  final Rect from;
  final Rect to;

  /// How far down [from] and [to] lie at the start, rising with the flight to where they are at its end: the place of
  /// both in a phone's player rising as it opens.
  final double rise;
  final double fromRadius;
  final double toRadius;
  final ImageProvider? image;

  @override
  State<CoverFlightBetween> createState() => _CoverFlightBetweenState();
}

class _CoverFlightBetweenState extends State<CoverFlightBetween> {
  // When the last frame was, how far along then, and how much of the way the blur spans.
  var _lastAt = Duration.zero;
  var _last = 0.0;
  var _span = 0.0;

  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(_loaded);
  ui.Image? _picture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(CoverFlightBetween oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.image != oldWidget.image) _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _picture?.dispose();
    super.dispose();
  }

  /// The picture: at once from the cache, where the cover it flies to keeps it.
  void _resolve() {
    final stream = widget.image?.resolve(createLocalImageConfiguration(context));
    if (stream != null && stream.key == _stream?.key) return;
    _stream?.removeListener(_listener);
    _stream = stream;
    _picture?.dispose();
    _picture = null;
    stream?.addListener(_listener);
  }

  void _loaded(ImageInfo info, bool synchronousCall) {
    final picture = info.image.clone();
    info.dispose();
    if (!mounted) {
      picture.dispose();
      return;
    }
    // From the cache it comes while this is being built.
    void take() {
      _picture?.dispose();
      _picture = picture;
    }

    synchronousCall ? take() : setState(take);
  }

  @override
  Widget build(BuildContext context) {
    final progress = widget.progress;
    final now = SchedulerBinding.instance.currentSystemFrameTimeStamp;
    if (now != _lastAt) {
      // The step since the last frame: none after frames stopped coming for a while (a finger held still).
      _span = _lastAt == Duration.zero || now - _lastAt > const Duration(milliseconds: 50) ? 0 : progress - _last;
      _lastAt = now;
      _last = progress;
    }
    Rect at(double progress) {
      final p = progress.clamp(0.0, 1.0);
      return Rect.lerp(widget.from, widget.to, p)!.shift(Offset(0, widget.rise * (1 - p)));
    }

    final rect = at(progress);
    return Positioned.fromRect(
      rect: rect,
      child: IgnorePointer(
        child: CustomPaint(
          painter: _BlurredCover(
            picture: _picture,
            colour: context.colors.surface2,
            from: at(progress - _span / 2).shift(-rect.topLeft),
            to: at(progress + _span / 2).shift(-rect.topLeft),
            radius: ui.lerpDouble(widget.fromRadius, widget.toRadius, progress)!,
          ),
        ),
      ),
    );
  }
}

/// A cover's [picture] (none: its [colour]) over its box with rounded corners, painted as the average of where it is
/// over a frame's time, from [from] to [to], as [_MotionBlur] paints a flight; but all the copies in one layer.
class _BlurredCover extends CustomPainter {
  const _BlurredCover({
    required this.picture,
    required this.colour,
    required this.from,
    required this.to,
    required this.radius,
  });

  final ui.Image? picture;
  final Color colour;
  final Rect from;
  final Rect to;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final moved = math.max((to.topLeft - from.topLeft).distance, (to.bottomRight - from.bottomRight).distance);
    final copies = (moved / _RenderMotionBlur._step).ceil().clamp(1, _RenderMotionBlur._copies);
    final paint = Paint()..color = colour;
    final picture = this.picture;
    if (picture != null) {
      // The picture filling the box, as a cover's does its square.
      final scale = math.max(size.width / picture.width, size.height / picture.height);
      final dx = (size.width - picture.width * scale) / 2, dy = (size.height - picture.height * scale) / 2;
      paint
        ..color = const Color(0xFF000000)
        ..shader = ImageShader(
          picture,
          TileMode.clamp,
          TileMode.clamp,
          Float64List.fromList([scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, dx, dy, 0, 1]),
          filterQuality: FilterQuality.medium,
        );
    }
    final box = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    // A copy where [rect] is: the box, moved and scaled there.
    void copy(Rect rect) => canvas
      ..save()
      ..translate(rect.left, rect.top)
      ..scale(rect.width / size.width, rect.height / size.height)
      ..drawRRect(box, paint)
      ..restore();
    if (copies == 1) {
      copy(Rect.lerp(from, to, 0.5)!);
      return;
    }
    // Each copy adds its share, so that together they make the average, see-through where only some of them are.
    paint
      ..blendMode = BlendMode.plus
      ..color = paint.color.withValues(alpha: paint.color.a / copies);
    canvas.saveLayer(from.expandToInclude(to).inflate(1), Paint());
    for (var i = 0; i < copies; i++) {
      copy(Rect.lerp(from, to, (i + 0.5) / copies)!);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BlurredCover oldDelegate) =>
      picture != oldDelegate.picture ||
      colour != oldDelegate.colour ||
      from != oldDelegate.from ||
      to != oldDelegate.to ||
      radius != oldDelegate.radius;
}

/// A cover in flight, in an overlay: from [from] to where [to] is (asked every frame: the page under it may still be
/// settling), its corners rounding from [fromRadius] to [toRadius] (null: round, as it is); then [onLanded]. With an
/// [arc] it rises that high on the way, as if thrown. Its first frame shows it where it sets off, so that it is there
/// the moment the page under it changes; it moves once that frame is laid out and its way known, taking [duration] or
/// as long as its distance asks ([CoverFlight._durationFor]), and lands at once when either end is off the screen. Its
/// speed rises and falls gently (an ease in and out whose top speed is 1.7 times the average, where a cubic one's is
/// 2.8). Each frame shows it blurred along the way it went since the last ([_MotionBlur]), so that it glides even where
/// frames are few and far between.
class _Flight extends StatefulWidget {
  const _Flight({
    required this.cover,
    required this.from,
    required this.to,
    required this.fromRadius,
    required this.toRadius,
    required this.onLanded,
    this.onProgress,
    this.duration,
    this.arc = 0,
  });

  final Widget cover;
  final Rect from;
  final Rect? Function() to;
  final double? fromRadius;
  final double? toRadius;
  final VoidCallback onLanded;

  /// How far through it is, each frame it moves.
  final ValueChanged<double>? onProgress;
  final Duration? duration;
  final double arc;

  @override
  State<_Flight> createState() => _FlightState();
}

class _FlightState extends State<_Flight> with SingleTickerProviderStateMixin {
  /// Started in the frame the cover appears in, so that its clock runs from that frame.
  late final Ticker _clock = createTicker(_tick);

  /// How long it takes, known once that frame is laid out (and so where it goes); a frame's share of it at 60 fps.
  Duration? _time;
  var _frame = 0.0;

  var _progress = 0.0;

  // When the last frame was, how far through the flight then, and how much of it the blur spans.
  var _lastAt = Duration.zero;
  var _lastProgress = 0.0;
  var _span = 0.0;

  @override
  void initState() {
    super.initState();
    _clock.start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final to = widget.to();
      final size = MediaQuery.maybeSizeOf(context);
      final screen = size == null ? null : Offset.zero & size;
      if (to == null || screen == null || !screen.overlaps(to) || !screen.overlaps(widget.from)) {
        _clock.stop();
        widget.onLanded();
        return;
      }
      final time = _time = widget.duration ?? CoverFlight._durationFor((to.center - widget.from.center).distance);
      _frame = 16.7 / time.inMilliseconds;
    });
  }

  void _tick(Duration elapsed) {
    final time = _time;
    if (time == null) return;
    final progress = math.min(1.0, elapsed.inMicroseconds / time.inMicroseconds);
    // The blur spans a frame's time, centred on now: the last frame's step (one frame at 60 fps for the first, or
    // after frames stopped coming for a while).
    final gap = elapsed - _lastAt;
    _span = _lastAt == Duration.zero || gap > const Duration(milliseconds: 50) ? _frame : progress - _lastProgress;
    _lastAt = elapsed;
    _lastProgress = progress;
    setState(() => _progress = progress);
    widget.onProgress?.call(progress);
    if (progress == 1) {
      _clock.stop();
      widget.onLanded();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final target = widget.to() ?? widget.from;
    Rect at(double progress) {
      final t = Curves.easeInOut.transform(progress.clamp(0.0, 1.0));
      return Rect.lerp(widget.from, target, t)!.shift(Offset(0, -widget.arc * math.sin(math.pi * t)));
    }

    final rect = at(progress);
    final fromRadius = widget.fromRadius, toRadius = widget.toRadius;
    final radius = fromRadius == null || toRadius == null ? null : ui.lerpDouble(fromRadius, toRadius, progress)!;
    final cover = IgnorePointer(child: widget.cover);
    return Positioned.fromRect(
      rect: rect,
      child: _MotionBlur(
        from: at(progress - _span / 2).shift(-rect.topLeft),
        to: at(progress + _span / 2).shift(-rect.topLeft),
        child: radius == null ? cover : ClipRRect(borderRadius: BorderRadius.circular(radius), child: cover),
      ),
    );
  }
}

/// Its child, painted as the average of where it is over a frame's time: from [from] to [to] (where it is then, by its
/// own box), as a film camera's shutter blurs what moves while it is open. A cover crossing the screen in a few dozen
/// frames then glides instead of jumping from one place to the next; one hardly moving is painted once, sharp.
class _MotionBlur extends SingleChildRenderObjectWidget {
  const _MotionBlur({required this.from, required this.to, required super.child});

  final Rect from;
  final Rect to;

  @override
  _RenderMotionBlur createRenderObject(BuildContext context) => _RenderMotionBlur(from, to);

  @override
  void updateRenderObject(BuildContext context, _RenderMotionBlur renderObject) => renderObject
    ..from = from
    ..to = to;
}

class _RenderMotionBlur extends RenderProxyBox {
  _RenderMotionBlur(this._from, this._to);

  /// How far apart the copies the blur is made of may be, in pixels: closer than the eye tells apart in a moving
  /// cover.
  static const double _step = 4;

  /// The most copies a frame paints: a cover moving further than this many steps a frame is blurred in coarser
  /// steps.
  static const int _copies = 12;

  Rect _from;
  set from(Rect value) {
    if (value == _from) return;
    _from = value;
    markNeedsPaint();
  }

  Rect _to;
  set to(Rect value) {
    if (value == _to) return;
    _to = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    final moved = math.max((_to.topLeft - _from.topLeft).distance, (_to.bottomRight - _from.bottomRight).distance);
    final copies = (moved / _step).ceil().clamp(1, _copies);
    // Painted more than once only when the child is a plain picture (a cover is); layers can't be.
    if (copies == 1 || child.needsCompositing) {
      context.paintChild(child, offset);
      return;
    }
    final canvas = context.canvas;
    final bounds = _from.expandToInclude(_to).shift(offset).inflate(1);
    // Each copy adds its share, so that together they make the average, see-through where only some of them are.
    final share = Paint()
      ..blendMode = BlendMode.plus
      ..color = Color.fromRGBO(0, 0, 0, 1 / copies);
    canvas.saveLayer(bounds, Paint());
    for (var i = 0; i < copies; i++) {
      final rect = Rect.lerp(_from, _to, (i + 0.5) / copies)!;
      canvas
        ..saveLayer(bounds, share)
        ..translate(offset.dx + rect.left, offset.dy + rect.top)
        ..scale(rect.width / size.width, rect.height / size.height);
      context.paintChild(child, Offset.zero);
      canvas.restore();
    }
    canvas.restore();
  }
}
