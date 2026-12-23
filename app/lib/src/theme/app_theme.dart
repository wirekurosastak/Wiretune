// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import 'palette.dart';

/// The palette and the accent (the colour of the song that plays, `Palette.accentOf`), reachable from any widget
/// through `context.colors`.
class WiretuneColors extends ThemeExtension<WiretuneColors> {
  const WiretuneColors(this.palette, this.accent);

  final Palette palette;
  final Color accent;

  Color get hover => palette.hoverOf(accent);
  Color get textMain => palette.textMain;
  Color get textMuted => palette.textMuted;
  Color get surface1 => palette.surface1;
  Color get surface2 => palette.surface2;
  Color get glassBorder => palette.glassBorder;
  Color get danger => palette.danger;
  Color get neutral => palette.neutral;
  Color get onAccent => palette.onAccent;

  /// The accent as a gradient, from its lighter hover shade to the accent itself (filled buttons, the active slider).
  Gradient get accentGradient =>
      LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hover, accent]);

  /// The coloured glow under an accent-filled control.
  List<BoxShadow> accentGlow([double strength = 1]) => [
    BoxShadow(
      color: accent.withValues(alpha: 0.45 * strength),
      blurRadius: 18 * strength,
      spreadRadius: -2,
      offset: Offset(0, 4 * strength),
    ),
  ];

  @override
  WiretuneColors copyWith({Palette? palette, Color? accent}) =>
      WiretuneColors(palette ?? this.palette, accent ?? this.accent);

  @override
  WiretuneColors lerp(WiretuneColors? other, double t) {
    if (other == null) return this;
    return WiretuneColors(t < 0.5 ? palette : other.palette, Color.lerp(accent, other.accent, t)!);
  }
}

extension WiretuneThemeContext on BuildContext {
  WiretuneColors get colors => Theme.of(this).extension<WiretuneColors>()!;

  /// The overlay of an icon that lights up by itself under the mouse: no ripple or circle there, which would make it
  /// look like a button again, but the focus of a keyboard or a remote still shows.
  WidgetStateProperty<Color?> get focusOnlyOverlay {
    final focus = Theme.of(this).focusColor;
    return WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused) ? focus : Colors.transparent);
  }
}

/// The corner radii, one scale for every screen: a corner takes the step of what it rounds.
abstract final class Radii {
  /// Tags and badges, the marks on a cover, the ink around a link of text.
  static const double tag = 4;

  /// A row's cover, an icon's square, a checkbox, a box of text inside a card, the scrollbar.
  static const double small = 8;

  /// Rows (a list's, the queue's, the sidebar's), fields, a tile's cover, the player bar's cover.
  static const double medium = 12;

  /// Cards and menus, a page's artwork, a banner.
  static const double card = 16;

  /// The floating panels and the player bar, dialogs and sheets.
  static const double panel = 20;

  /// A notice: a pill while it is one line.
  static const double notice = 30;

  /// Round ends: more than half the height of anything.
  static const double pill = 999;
}

/// The sizes of text, one scale for every screen: a text takes the step of what it says.
abstract final class FontSizes {
  /// Tags, the marks on a cover, a table's column headings, the equalizer's labels.
  static const double tag = 10;

  /// A group's heading in capitals, the times of a seek bar, a computer's status line, a phone's navigation.
  static const double caption = 11;

  /// What a setting does, a note under a field, a tile's or a computer row's second line.
  static const double small = 12;

  /// Running text, buttons, a table's cells, a phone row's second line.
  static const double body = 13;

  /// What something is called on a computer (a row, a tile), a setting, a dialog's text.
  static const double name = 14;

  /// What a phone's row is called, a text being typed.
  static const double large = 15;

  /// The title of a card, a sheet or a dialog, and a page's in the phone's bar.
  static const double title = 17;

  /// The song in the full-screen player, a line of its lyrics, an empty page's message.
  static const double heading = 20;

  /// The name on a phone's album, artist or playlist page, the best match of a search, a figure.
  static const double display = 24;

  /// A phone page's title.
  static const double phonePage = 28;

  /// A page's title.
  static const double page = 34;

  /// The name on an album, artist or playlist page.
  static const double hero = 46;
}

/// The gaps between things, one scale for every screen. What an eye or a finger lines up (a row's insets, a button's
/// size) keeps its own measure beside it.
abstract final class Gaps {
  /// Between a text and its second line, or a list's rows.
  static const double tiny = 4;

  /// Between buttons, or choices, side by side.
  static const double small = 8;

  /// Between an icon and its text, a title and what it is of, a field and the next.
  static const double medium = 12;

  /// Between the settings of a card, or a page's cards.
  static const double large = 16;

  /// Between the groups of a page.
  static const double section = 24;
}

final Map<(int, bool, bool), ThemeData> _themes = {};

/// [buildTheme], built once per accent and reused while it comes back (the same album's songs, its page opened again).
ThemeData cachedTheme({required Color accent, required bool isTv, bool desktopFonts = false}) {
  if (_themes.length > 16) _themes.clear();
  return _themes.putIfAbsent((
    accent.toARGB32(),
    isTv,
    desktopFonts,
  ), () => buildTheme(accent: accent, isTv: isTv, desktopFonts: desktopFonts));
}

/// The theme, in [accent] (`Palette.accentOf`).
ThemeData buildTheme({required Color accent, required bool isTv, bool desktopFonts = false}) {
  const palette = Palette.dark;
  // Text and icons on an accent-filled button: near-black on the bright accents.
  final onAccent = palette.onAccent;
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: Brightness.dark).copyWith(
    primary: accent,
    onPrimary: onAccent,
    secondary: accent,
    surface: palette.modal,
    onSurface: palette.textMain,
    error: palette.danger,
  );

  // A TV remote's focus shows only by this: there in the neutral colour, which reads over every cover's wash.
  final focus = isTv ? palette.neutral.withValues(alpha: 0.45) : accent.withValues(alpha: 0.25);
  // And round a button, an outline: a wash alone hardly shows on one that is filled.
  final focusRing = BorderSide(color: palette.neutral, width: 3, strokeAlign: BorderSide.strokeAlignOutside);
  const stadium = StadiumBorder();
  OutlineInputBorder field(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(Radii.medium),
    borderSide: BorderSide(color: color, width: width),
  );
  final textTheme = Typography.material2021(
    platform: TargetPlatform.android,
  ).englishLike.merge(Typography.whiteMountainView).apply(bodyColor: palette.textMain, displayColor: palette.textMain);
  return ThemeData(
    useMaterial3: true,
    // The font chain: Segoe UI Variable on Windows, Inter where installed, otherwise the system's sans-serif
    // (Noto Sans on most Linux desktops). Phones and TVs keep their own system font.
    fontFamily: desktopFonts ? 'Segoe UI Variable' : null,
    fontFamilyFallback: desktopFonts
        ? const ['Segoe UI', 'Inter', 'Noto Sans', 'Cantarell', 'DejaVu Sans', 'Arial']
        : null,
    colorScheme: scheme,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.modal,
    focusColor: focus,
    hoverColor: palette.surface1,
    splashFactory: InkRipple.splashFactory,
    visualDensity: isTv ? VisualDensity.comfortable : VisualDensity.standard,
    dividerColor: palette.glassBorder,
    // Text fields write in bodyLarge: 15 px, a step above the 13–14 px of the text around them, not two.
    // Set tighter than Material does, as text this small on a dark page reads.
    textTheme: textTheme.copyWith(
      bodyLarge: textTheme.bodyLarge!.copyWith(fontSize: FontSizes.large, letterSpacing: 0.1),
      bodyMedium: textTheme.bodyMedium!.copyWith(letterSpacing: 0.1),
    ),
    iconTheme: IconThemeData(color: palette.textMain),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      decoration: BoxDecoration(
        color: const Color(0xF22A2A34),
        borderRadius: BorderRadius.circular(Radii.small),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      textStyle: const TextStyle(color: Colors.white, fontSize: FontSizes.small, fontWeight: FontWeight.w500),
    ),
    // Sliders: a 4 px rail, the played part a glowing accent gradient, and a small white knob that grows while dragged.
    sliderTheme: SliderThemeData(
      // An arrow over it, as over the buttons (Flutter's turns the mouse into a hand only on the web).
      mouseCursor: WidgetStateMouseCursor.adaptiveClickable,
      trackHeight: 4,
      activeTrackColor: accent,
      inactiveTrackColor: palette.glassHighlight,
      thumbColor: accent,
      disabledThumbColor: palette.textMuted,
      disabledActiveTrackColor: palette.textMuted,
      disabledInactiveTrackColor: palette.glassHighlight,
      overlayColor: accent.withValues(alpha: 0.12),
      thumbShape: const KnobThumbShape(),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
      trackShape: const GlowTrackShape(),
      // A held slider's value (a seek bar's time) over its knob, solid and rounded as the popups are.
      showValueIndicator: ShowValueIndicator.onDrag,
      valueIndicatorShape: const RectangularSliderValueIndicatorShape(),
      valueIndicatorColor: palette.modal,
      valueIndicatorStrokeColor: palette.glassBorder,
      valueIndicatorTextStyle: TextStyle(
        fontSize: FontSizes.body,
        fontWeight: FontWeight.w600,
        color: palette.textMain,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    switchTheme: SwitchThemeData(
      // One that can't be changed now is dimmed, also while it is on.
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? palette.textDisabled
            : s.contains(WidgetState.selected)
            ? Colors.white
            : palette.textMuted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => !s.contains(WidgetState.selected)
            ? palette.surface2
            : s.contains(WidgetState.disabled)
            ? accent.withValues(alpha: 0.2)
            : accent,
      ),
      trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.tag)),
      side: BorderSide(color: palette.textMuted, width: 1.5),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.hovered) ? 8 : 5),
      radius: const Radius.circular(Radii.small),
      thumbColor: WidgetStateProperty.all(palette.glassHighlight),
      crossAxisMargin: 3,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: palette.surface1,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      hintStyle: TextStyle(color: palette.textMuted),
      border: field(palette.glassBorder),
      enabledBorder: field(palette.glassBorder),
      focusedBorder: field(accent, 1.6),
    ),
    // The "primary" and "secondary" buttons: 40 px pills, bold 13 px text; the primary one glows under the mouse.
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: onAccent,
            disabledBackgroundColor: palette.surface2,
            minimumSize: const Size(0, 40),
            textStyle: const TextStyle(fontSize: FontSizes.body, fontWeight: FontWeight.w700, letterSpacing: 0.1),
            shape: stadium,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          ).copyWith(
            overlayColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.pressed) ? palette.pressedOf(accent).withValues(alpha: 0.5) : null,
            ),
            backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.disabled)
                  ? palette.surface2
                  : s.contains(WidgetState.hovered)
                  ? palette.hoverOf(accent)
                  : accent,
            ),
            elevation: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.hovered) || s.contains(WidgetState.focused) ? 10 : 0,
            ),
            shadowColor: WidgetStateProperty.all(accent.withValues(alpha: 0.6)),
            side: WidgetStateProperty.resolveWith((s) => isTv && s.contains(WidgetState.focused) ? focusRing : null),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            foregroundColor: palette.textMain,
            backgroundColor: palette.surface1,
            minimumSize: const Size(0, 40),
            textStyle: const TextStyle(fontSize: FontSizes.body, fontWeight: FontWeight.w700, letterSpacing: 0.1),
            side: BorderSide(color: palette.glassBorder),
            shape: stadium,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          ).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith(
              (s) => s.contains(WidgetState.hovered) ? palette.surface2 : palette.surface1,
            ),
            side: WidgetStateProperty.resolveWith(
              (s) => isTv && s.contains(WidgetState.focused)
                  ? focusRing
                  : BorderSide(color: s.contains(WidgetState.hovered) ? palette.glassHighlight : palette.glassBorder),
            ),
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: accent, shape: stadium),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: accent, linearTrackColor: palette.surface2),
    dialogTheme: DialogThemeData(
      backgroundColor: palette.modal,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.panel),
        side: BorderSide(color: palette.glassBorder),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: palette.modal,
      elevation: 12,
      shadowColor: const Color(0x80000000),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Radii.card),
        side: BorderSide(color: palette.glassBorder),
      ),
    ),
    extensions: [WiretuneColors(palette, accent)],
  );
}

/// The slider's rail: the played part is a gradient of the active colour, brightest at the knob, over a soft glow of
/// the same colour.
class GlowTrackShape extends RoundedRectSliderTrackShape {
  const GlowTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    if (rect.isEmpty) return;
    final canvas = context.canvas;
    final radius = Radius.circular(rect.height / 2);
    final inactive = ColorTween(
      begin: sliderTheme.disabledInactiveTrackColor,
      end: sliderTheme.inactiveTrackColor,
    ).evaluate(enableAnimation)!;
    final active = ColorTween(
      begin: sliderTheme.disabledActiveTrackColor,
      end: sliderTheme.activeTrackColor,
    ).evaluate(enableAnimation)!;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), Paint()..color = inactive);

    final ltr = textDirection == TextDirection.ltr;
    final played = ltr
        ? Rect.fromLTRB(rect.left, rect.top, thumbCenter.dx.clamp(rect.left, rect.right), rect.bottom)
        : Rect.fromLTRB(thumbCenter.dx.clamp(rect.left, rect.right), rect.top, rect.right, rect.bottom);
    if (played.width <= 0) return;
    final shape = RRect.fromRectAndRadius(played, radius);
    if (isEnabled) {
      canvas.drawRRect(
        shape,
        Paint()
          ..color = active.withValues(alpha: active.a * 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }
    final faded = active.withValues(alpha: active.a * 0.55);
    canvas.drawRRect(
      shape,
      Paint()..shader = LinearGradient(colors: ltr ? [faded, active] : [active, faded]).createShader(played),
    );
  }
}

/// The slider's knob: a white dot with a soft shadow, a little larger while it is held.
class KnobThumbShape extends SliderComponentShape {
  const KnobThumbShape();

  static const double radius = 7;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size.fromRadius(radius + 4);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    // Larger under the finger that holds it.
    final r = radius + 4 * activationAnimation.value;
    final color = Color.lerp(sliderTheme.disabledThumbColor, Colors.white, enableAnimation.value)!;
    canvas.drawCircle(
      center.translate(0, 1),
      r,
      Paint()
        ..color = const Color(0x59000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    canvas.drawCircle(center, r, Paint()..color = color);
  }
}
