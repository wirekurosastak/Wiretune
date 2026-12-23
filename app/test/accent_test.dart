// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/layouts/phone_layout.dart';
import 'package:wiretune/src/layouts/wide_layout.dart';
import 'package:wiretune/src/pages/library_pages.dart';
import 'package:wiretune/src/pages/now_playing_page.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/theme/app_theme.dart';
import 'package:wiretune/src/theme/palette.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/widgets/ambient.dart';
import 'package:wiretune/src/widgets/buttons.dart';
import 'package:wiretune/src/widgets/player_controls.dart';

import 'support.dart';
import 'shell_support.dart';

/// Which colour the interface has: the playing song's, the open album's or artist's, or none.
void main() {
  setUpShell();

  testWidgets("the full-screen player has the playing track's colours, though another album's page is open under it", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final playing = TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue')
        ..coverArtPath = '/covers/kind-of-blue.jpg';
      final other = TestSupport.makeTrack('2', 'Opening', artist: 'Daft Punk', album: 'Random Access Memories')
        ..coverArtPath = '/covers/ram.jpg';
      final library = createLibrary([playing, other]);
      library.initialize();
      return createMainViewModel(library);
    });
    String? washIn(Finder page) =>
        tester.widget<AmbientArtwork>(find.descendant(of: page, matching: find.byType(AmbientArtwork))).path;

    vm.player.playQueue([vm.library.getTrack('1')!]);
    vm.player.togglePlayPause();
    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Random Access Memories'));
    await settle(tester);
    expect(washIn(find.byType(PhoneLayout)), '/covers/ram.jpg', reason: "the open album's page");
    vm.openNowPlaying();
    await settle(tester);
    expect(washIn(find.byType(NowPlayingPage)), '/covers/kind-of-blue.jpg');
  });

  testWidgets("the accent is the colour of the song that plays; an open album's page has its own; a favourite is red", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'android');
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      // A red cover for the song that plays, a blue one for another album.
      Future<String> cover(String name, Color colour) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(colour, BlendMode.src);
        final image = await recorder.endRecording().toImage(8, 8);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        return (File(
          '${Directory.systemTemp.createTempSync('wiretune_accent_').path}/$name.png',
        )..writeAsBytesSync(png!.buffer.asUint8List())).path;
      }

      final red = await cover('red', const Color(0xFFFF0000));
      final blue = await cover('blue', const Color(0xFF0000FF));
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What', album: 'Red')..coverArtPath = red,
        TestSupport.makeTrack('2', 'Naima', album: 'Blue')..coverArtPath = blue,
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    final palette = tester.element(find.byType(PhoneLayout)).colors.palette;
    expect(tester.element(find.byType(PhoneLayout)).colors.accent, palette.neutral, reason: 'nothing plays');
    Color playColor(Finder player) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: find.descendant(of: player, matching: find.byType(PlayButton)),
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration!
                as BoxDecoration)
            .gradient!
            .colors
            .last;

    vm.player.playQueue([vm.library.getTrack('1')!]);
    await loadCovers(tester, washOf(find.byType(PhoneLayout)));
    final red = palette.accentOf(const Color(0xFFFF0000));
    await pumpUntil(tester, () => playColor(find.byType(PhoneLayout)) == red);
    expect(playColor(find.byType(PhoneLayout)), red, reason: "the mini player's");

    // An album's page has its own cover's colour, as its wash does; the players around it keep the song's.
    final pagePlay = find.descendant(of: find.byType(ListPlayButton), matching: find.byType(FilledButton));
    vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == 'Blue'));
    await loadCovers(tester, find.byType(ListPlayButton));
    final blue = palette.accentOf(const Color(0xFF0000FF));
    await pumpUntil(tester, () => tester.element(pagePlay).colors.accent == blue);
    expect(tester.element(pagePlay).colors.accent, blue, reason: "the blue album's Play");
    expect(playColor(find.byType(PhoneLayout)), red, reason: 'the mini player, over the blue album');

    vm.openNowPlaying();
    await loadCovers(tester, washOf(find.byType(NowPlayingPage)));
    expect(playColor(find.byType(NowPlayingPage)), red, reason: "the full-screen player's");
    vm.library.toggleFavorite('1');
    await settle(tester);
    final heart = find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(HeartIcon));
    expect(tester.widget<HeartIcon>(heart).color, palette.favorite);
  });

  testWidgets(
    "in the Dark theme a phone's pages are black, an album's washed and in its own cover's colour; the players keep the song's",
    (tester) async {
      AppPlatform.forTesting(system: 'android');
      final colours = {'red': const Color(0xFFFF0000), 'blue': const Color(0xFF0000FF)};
      final vm = await pumpApp(tester, const Size(400, 860), () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'So What', album: 'red')..coverArtPath = await colourCover('red', colours['red']!),
          TestSupport.makeTrack('2', 'Naima', album: 'blue')
            ..coverArtPath = await colourCover('blue', colours['blue']!),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      final palette = tester.element(find.byType(PhoneLayout)).colors.palette;
      final red = palette.accentOf(colours['red']);
      final blue = palette.accentOf(colours['blue']);
      final pagePlay = find.descendant(of: find.byType(ListPlayButton), matching: find.byType(FilledButton));
      final black = find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_BlackPage');
      // The pages' backdrop in the song's colours (the full-screen player has one of its own).
      final backdrop = find.byWidgetPredicate((widget) => widget is AmbientBackdrop && !widget.nowPlaying);
      String? washed(Finder area) =>
          tester.widget<AmbientArtwork>(find.descendant(of: area, matching: find.byType(AmbientArtwork)).first).path;
      Future<void> pageTurns(Color colour) => pumpUntil(tester, () => tester.element(pagePlay).colors.accent == colour);

      vm.player.playQueue([vm.library.getTrack('1')!]);
      await loadCovers(tester, washOf(find.byType(PhoneLayout)));
      vm.setTheme(WiretuneTheme.dark, persist: false);
      await settle(tester);
      expect(black, findsOneWidget, reason: 'a list page on black');
      expect(backdrop, findsNothing);
      expect(washed(find.byType(FrameWash)), isNull, reason: 'no album open');

      final album = vm.library.albums.firstWhere((album) => album.title == 'blue');
      vm.openAlbum(album);
      await loadCovers(tester, find.byType(ListPlayButton));
      await pageTurns(blue);
      expect(tester.element(pagePlay).colors.accent, blue, reason: "the blue album's Play");
      expect(tester.element(find.byType(PhoneLayout)).colors.accent, red, reason: 'the players around it');
      expect(black, findsOneWidget);
      expect(washed(find.byType(FrameWash)), album.coverArtPath, reason: "the album's cover at the page's top");

      // Pulled down past its top, the page gives; the wash stays at the top and stretches down with it, no black above.
      final wash = find.descendant(of: find.byType(FrameWash), matching: find.byType(ShaderMask));
      final still = tester.getRect(wash);
      final pull = await tester.startGesture(tester.getRect(find.byType(AlbumDetail)).center);
      await pull.moveBy(const Offset(0, 40));
      await pull.moveBy(const Offset(0, 120));
      await tester.pump();
      final pulled = tester.getRect(wash);
      expect(pulled.top, still.top);
      expect(pulled.height, greaterThan(still.height + 20));
      await pull.up();
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100)); // the page bounces back
      }
      expect(tester.getRect(wash), still, reason: 'back in place');

      // Airy: the album's page on the backdrop, still in its own cover's colour.
      vm.setTheme(WiretuneTheme.airy, persist: false);
      await settle(tester);
      expect(tester.element(pagePlay).colors.accent, blue);
      expect(black, findsNothing);
      expect(backdrop, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
    },
  );

  testWidgets("an album opened from its artist's page blends on from the artist's accent, never through the song's", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'android');
    final colours = {'red': const Color(0xFFFF0000), 'blue': const Color(0xFF0000FF), 'green': const Color(0xFF00FF00)};
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      // A red song plays; an artist has a blue album and a green one.
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What', artist: 'Miles', album: 'red')
          ..coverArtPath = await colourCover('red', colours['red']!),
        TestSupport.makeTrack('2', 'Naima', artist: 'Trane', album: 'blue')
          ..coverArtPath = await colourCover('blue', colours['blue']!),
        TestSupport.makeTrack('3', 'Giant Steps', artist: 'Trane', album: 'green')
          ..coverArtPath = await colourCover('green', colours['green']!),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    final palette = tester.element(find.byType(PhoneLayout)).colors.palette;
    vm.player.playQueue([vm.library.getTrack('1')!]);
    await loadCovers(tester, washOf(find.byType(PhoneLayout)));
    final song = palette.accentOf(colours['red']);

    // The artist's page in the colour of its first album's cover (it has no picture of its own).
    final artist = vm.library.artists.firstWhere((artist) => artist.name == 'Trane');
    final artistColour = palette.accentOf(colours[artist.albums.first.title]);
    final other = artist.albums.firstWhere((album) => album != artist.albums.first);
    final albumColour = palette.accentOf(colours[other.title]);
    vm.openArtist(artist);
    await pumpUntil(tester, () => tester.element(find.byType(ArtistsPage)).colors.accent == artistColour);
    expect(tester.element(find.byType(ArtistsPage)).colors.accent, artistColour);

    // Its other album, in the Albums section: from the artist's colour to the album's, at every frame.
    vm.openAlbum(other);
    final shown = <Color>[];
    for (var i = 0; i < 200 && shown.lastOrNull != albumColour; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 16));
      shown.add(tester.element(find.byType(AlbumsPage)).colors.accent);
    }
    expect(shown.last, albumColour);
    for (final colour in shown) {
      expect(colour, isNot(song));
      expect(
        colour.r,
        lessThanOrEqualTo(math.max(artistColour.r, albumColour.r) + 0.01),
        reason: "the song's red: $colour",
      );
    }
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets(
    "in the Dark theme a computer's page is framed in black, an album's cover washing its top and leaving with it, the window the song's",
    (tester) async {
      final vm = await pumpApp(tester, const Size(1400, 900), () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'So What', album: 'Red')..coverArtPath = '/covers/red.png',
          for (var i = 0; i < 40; i++)
            TestSupport.makeTrack('b$i', 'Naima $i', album: 'Blue')..coverArtPath = '/covers/blue.png',
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      String? washed(Finder area) =>
          tester.widget<AmbientArtwork>(find.descendant(of: area, matching: find.byType(AmbientArtwork)).first).path;
      final window = find.descendant(of: find.byType(WideLayout), matching: find.byType(AmbientBackdrop));
      final tracksPage = find.byType(TracksPage);
      final frame = find.ancestor(
        of: tracksPage,
        matching: find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_PageFrame'),
      );
      bool framed() =>
          tester
              .widget<DecoratedBox>(find.descendant(of: frame, matching: find.byType(DecoratedBox)).first)
              .decoration !=
          const BoxDecoration();

      vm.player.playQueue([vm.library.getTrack('1')!]);
      vm.navigateTo(AppSection.tracks);
      await settle(tester);
      expect(framed(), isFalse, reason: 'Airy');
      expect(find.byType(FrameWash), findsNothing);
      // The page keeps its place, so changing the theme leaves it as it was.
      final page = tester.element(tracksPage);

      vm.setTheme(WiretuneTheme.dark, persist: false);
      await settle(tester);
      expect(tester.element(tracksPage), same(page));
      expect(framed(), isTrue);
      expect(washed(find.byType(FrameWash)), isNull, reason: 'a page of no album or artist');

      vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == 'Blue'));
      await settle(tester);
      expect(washed(find.byType(FrameWash)), '/covers/blue.png');
      expect(washed(window), '/covers/red.png');

      // Scrolled, the wash goes up with the page's header; another album's page starts it at the top again.
      double washMoved() => tester
          .widget<Transform>(find.descendant(of: find.byType(FrameWash), matching: find.byType(Transform)).first)
          .transform
          .getTranslation()
          .y;
      final list = tester.state<ScrollableState>(
        find.descendant(of: find.byType(AlbumDetail), matching: find.byType(Scrollable)).first,
      );
      list.position.jumpTo(300);
      await tester.pump();
      expect(list.position.pixels, 300);
      expect(washMoved(), -300);
      vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == 'Red'));
      await settle(tester);
      expect(washMoved(), 0);
      vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == 'Blue'));
      await settle(tester);

      vm.setTheme(WiretuneTheme.airy, persist: false);
      await settle(tester);
      expect(washed(window), '/covers/blue.png', reason: "Airy: the open album's cover washes the window");
    },
  );

  test(
    "a cover's colour is the one most of it has that is a colour, not a tinted grey or the dark; a grey one or a speck of colour has none",
    () async {
      // [counts] pixels of each colour, as a decoded cover's.
      ByteData cover(Map<(int, int, int), int> counts) {
        final colours = [
          for (final MapEntry(key: (r, g, b), :value) in counts.entries)
            for (var i = 0; i < value; i++) (r << 24) | (g << 16) | (b << 8) | 0xFF,
        ];
        final bytes = ByteData(colours.length * 4);
        for (final (i, rgba) in colours.indexed) {
          bytes.setUint32(i * 4, rgba);
        }
        return bytes;
      }

      // Mostly red with some blue: red, not the purple of the average.
      final mostlyRed = (await CoverColor.of(cover({(220, 20, 30): 60, (20, 40, 200): 30, (128, 128, 128): 10})))!;
      expect(HSLColor.fromColor(mostlyRed).hue, anyOf(lessThan(10), greaterThan(350)));
      expect(await CoverColor.of(cover({(120, 120, 124): 90, (40, 40, 40): 10})), isNull);
      expect(await CoverColor.of(cover({(128, 128, 128): 99, (255, 0, 0): 1})), isNull);
      // A dark cover of a clear colour keeps it; a black one, whatever its noise, has none; a tinted grey is grey.
      final darkRed = (await CoverColor.of(cover({(110, 20, 30): 70, (10, 10, 10): 30})))!;
      expect(HSLColor.fromColor(darkRed).hue, anyOf(lessThan(10), greaterThan(350)));
      expect(await CoverColor.of(cover({(14, 6, 9): 50, (6, 14, 8): 50})), isNull);
      expect(await CoverColor.of(cover({(130, 124, 120): 100})), isNull);
      // Its own colour, not one drawn from the dark: a red tent on a dark teal-tinted night is red.
      final tent = (await CoverColor.of(cover({(200, 40, 40): 20, (240, 240, 240): 20, (12, 26, 30): 60})))!;
      expect(HSLColor.fromColor(tent).hue, anyOf(lessThan(15), greaterThan(345)));

      // None (nothing plays, or its cover is grey): the neutral.
      expect(Palette.dark.accentOf(null), Palette.dark.neutral);
      // Every hue readable: light enough on the dark background (to the 8-bit channels), a yellow too.
      for (final hue in [0.0, 50, 60, 120, 180, 240, 300]) {
        final source = HSLColor.fromAHSL(1, hue.toDouble(), 0.8, 0.5).toColor();
        expect(Palette.dark.accentOf(source).computeLuminance(), inInclusiveRange(0.27, 0.61), reason: '$hue');
        expect(Palette.dark.accentOf(source), isNot(Palette.dark.neutral), reason: '$hue');
      }
    },
  );

  test("a TV's focus is in the neutral colour whatever plays; a computer's keyboard focus is in the accent", () {
    const red = Color(0xFFE53935);
    expect(buildTheme(accent: red, isTv: true).focusColor, Palette.dark.neutral.withValues(alpha: 0.45));
    expect(buildTheme(accent: red, isTv: false).focusColor, red.withValues(alpha: 0.25));
  });
}
