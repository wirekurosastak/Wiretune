// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:wiretune/src/app.dart';
import 'package:wiretune/src/layouts/phone_layout.dart';
import 'package:wiretune/src/layouts/wide_layout.dart';
import 'package:wiretune/src/pages/library_pages.dart';
import 'package:wiretune/src/pages/now_playing_page.dart';
import 'package:wiretune/src/pages/queue_panel.dart';
import 'package:wiretune/src/pages/section_page.dart';
import 'package:wiretune/src/pages/settings/settings_parts.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/theme/app_theme.dart';
import 'package:wiretune/src/theme/palette.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/view_models/library_view_models.dart';
import 'package:wiretune/src/view_models/main_view_model.dart';
import 'package:wiretune/src/widgets/ambient.dart';
import 'package:wiretune/src/widgets/app_icons.dart';
import 'package:wiretune/src/widgets/badges.dart';
import 'package:wiretune/src/widgets/buttons.dart';
import 'package:wiretune/src/widgets/cards.dart';
import 'package:wiretune/src/widgets/cover_flight.dart';
import 'package:wiretune/src/widgets/cover_image.dart';
import 'package:wiretune/src/widgets/detail_header.dart';
import 'package:wiretune/src/widgets/devices.dart';
import 'package:wiretune/src/widgets/dialogs.dart';
import 'package:wiretune/src/widgets/fast_scroller.dart';
import 'package:wiretune/src/widgets/links.dart';
import 'package:wiretune/src/widgets/page_parts.dart';
import 'package:wiretune/src/widgets/player_controls.dart';
import 'package:wiretune/src/widgets/player_sheet.dart';
import 'package:wiretune/src/widgets/scrolling_text.dart';
import 'package:wiretune/src/widgets/sort_buttons.dart';
import 'package:wiretune/src/widgets/spectrum_visualizer.dart';
import 'package:wiretune/src/widgets/tab_page_list.dart';
import 'package:wiretune/src/widgets/title_bars.dart';
import 'package:wiretune/src/widgets/track_list.dart';
import 'package:wiretune/src/widgets/tv_focus.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// The whole interface rendered: which layout a screen gets, and that the navigation, the search, the full-screen
/// player and the back button work through the widgets (not just the view model).
void main() {
  setUpAll(useTempDataDirectory);
  setUp(() {
    Localizer.instance.setLanguage('en');
    AppPlatform.forTesting();
  });

  Future<MainViewModel> create() async {
    final library = createLibrary([
      TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 1),
      TestSupport.makeTrack('2', 'Blue in Green', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 2),
      TestSupport.makeTrack('3', 'Opening', artist: 'Daft Punk', album: 'Random Access Memories', trackNumber: 1),
    ]);
    library.initialize();
    return createMainViewModel(library);
  }

  // A local album beside a server's, as a player signed in to a server has them: only the server's can be downloaded.
  Future<MainViewModel> createWithServer() async {
    final library = createLibrary([
      TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 1),
      TestSupport.makeServerTrack('s1', 'Giant Steps', artist: 'John Coltrane', album: 'Giant Steps'),
      TestSupport.makeServerTrack('s2', 'Naima', artist: 'John Coltrane', album: 'Giant Steps', trackNumber: 2),
    ]);
    library.initialize();
    return createMainViewModel(library);
  }

  Future<MainViewModel> pumpApp(WidgetTester tester, Size size, [Future<MainViewModel> Function()? build]) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vm = await tester.runAsync(build ?? create);
    await tester.pumpWidget(WiretuneApp(vm: vm!));
    await tester.pump(const Duration(milliseconds: 400));
    return vm;
  }

  // Covers are read from disk and decoded for real, in steps that each need the real event loop: until [shown] finds
  // the result. Then the transitions run out, and those their ends set off (a control easing into the wash colour as
  // its fade ends).
  /// Lets the real time pass that decoding a cover and reading its colour take (off the test's clock, and slow on a busy
  /// CI runner), a [frame] at a time, until [done]: at most about 10 s.
  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() done, {
    Duration frame = const Duration(milliseconds: 50),
  }) async {
    for (var i = 0; i < 200 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(frame);
    }
  }

  Future<void> loadCovers(WidgetTester tester, Finder shown) async {
    await pumpUntil(tester, () => shown.evaluate().isNotEmpty, frame: Duration.zero);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(); // what the ends of the transitions set off
  }

  // The colours of the playing cover in the backdrop of [page].
  Finder washOf(Finder page) => find.descendant(
    of: find.descendant(of: page, matching: find.byType(AmbientBackdrop)),
    matching: find.byType(RawImage),
  );

  testWidgets('a desktop window gets the wide layout, and the sidebar navigates', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.isSidebarPinned = true; // beside the page, as a tablet's
    await tester.pump();
    expect(find.byType(WideLayout), findsOneWidget);
    expect(find.text('WIRETUNE'), findsOneWidget);

    await tester.tap(find.text(Localizer.get('NavAlbums')).first);
    await settle(tester);
    expect(vm.selectedSection, AppSection.albums);
    expect(find.text('Kind of Blue'), findsWidgets);

    await tester.tap(find.text(Localizer.get('NavTracks')).first);
    await settle(tester);
    expect(vm.selectedSection, AppSection.tracks);
    expect(find.text('Blue in Green'), findsOneWidget);
  });

  testWidgets(
    "the queue or the lyrics over a section's page close with that section's own button, the page as it was",
    (tester) async {
      final vm = await pumpApp(tester, const Size(1400, 900));
      vm.isSidebarPinned = true;
      final album = vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue');
      vm.navigateTo(AppSection.albums);
      vm.openAlbum(album);
      vm.player.playQueue(album.tracks);
      await settle(tester);
      expect((vm.selectedTab, vm.selectedSection), (AppSection.albums, AppSection.albums));

      for (final tab in [NowPlayingTab.queue, NowPlayingTab.lyrics]) {
        vm.nowPlayingTab = tab;
        await settle(tester);
        expect(find.byType(QueueLyricsPanel), findsOneWidget, reason: '$tab');
        await tester.tap(find.text(Localizer.get('NavAlbums')).first);
        await settle(tester);
        expect(find.byType(QueueLyricsPanel), findsNothing, reason: '$tab closed');
        expect(vm.albums.selectedAlbum, album, reason: 'the album still open, not back at the list');
      }
      // With nothing over it, the button goes back to the list, as before.
      await tester.tap(find.text(Localizer.get('NavAlbums')).first);
      await settle(tester);
      expect(vm.albums.selectedAlbum, isNull);
    },
  );

  testWidgets("a computer's sidebar keeps its section lit under the queue, a click doesn't move its icon, and the "
      "playing song shows its arrow to the queue", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.isSidebarPinned = true;
    vm.navigateTo(AppSection.albums);
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    final label = find.text(Localizer.get('NavAlbums')).first;
    FontWeight? weight() => tester.widget<Text>(label).style?.fontWeight;
    expect(weight(), FontWeight.w700, reason: 'lit');
    vm.player.isQueueOpen = true;
    await settle(tester);
    expect(weight(), FontWeight.w700, reason: 'still lit under the queue');
    vm.player.isQueueOpen = false;
    await settle(tester);

    // Under the mouse the icon grows; a click leaves it so.
    final scale = find.ancestor(
      of: find.byIcon(sectionIcon(AppSection.tracks)).first,
      matching: find.byType(AnimatedScale),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text(Localizer.get('NavTracks')).first));
    addTearDown(mouse.removePointer);
    await settle(tester);
    expect(tester.widget<AnimatedScale>(scale.first).scale, greaterThan(1));
    await tester.tap(find.text(Localizer.get('NavTracks')).first, kind: PointerDeviceKind.mouse);
    await settle(tester);
    expect(vm.selectedSection, AppSection.tracks);
    expect(tester.widget<AnimatedScale>(scale.first).scale, greaterThan(1), reason: 'no jump on the click');

    // The arrow at the cover's foot without the mouse over it; in the middle (as under the mouse) once the queue is open.
    await mouse.moveTo(const Offset(700, 300));
    await settle(tester);
    final cover = find.byTooltip(Localizer.get('TipQueueToggle'));
    final arrow = find.descendant(of: cover, matching: find.byIcon(Icons.keyboard_arrow_up_rounded));
    expect(arrow, findsOneWidget);
    Alignment place() =>
        tester.widget<AnimatedAlign>(find.descendant(of: cover, matching: find.byType(AnimatedAlign))).alignment
            as Alignment;
    expect(place(), Alignment.bottomCenter);
    vm.player.isQueueOpen = true;
    await settle(tester);
    expect(place(), Alignment.center);
  });

  testWidgets("the favorites' header has a list's queue buttons on a wide screen, not on a phone, and no playlist's", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.library.toggleFavorite('1');
    vm.navigateTo(AppSection.favorites);
    for (final (size, shown) in const [(Size(1400, 900), true), (Size(400, 860), false)]) {
      tester.view.physicalSize = size;
      await settle(tester);
      for (final key in ['PlayNext', 'AddToQueue']) {
        final button = find.descendant(of: find.byType(PageHeader), matching: find.byTooltip(Localizer.get(key)));
        expect(button, shown ? findsOneWidget : findsNothing, reason: '$size $key');
      }
      final playlist = find.descendant(
        of: find.byType(PageHeader),
        matching: find.byTooltip(Localizer.get('AddToPlaylist')),
      );
      expect(playlist, findsNothing, reason: '$size');
    }
    tester.view.physicalSize = const Size(1400, 900);
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(PageHeader), matching: find.byTooltip(Localizer.get('PlayNext'))));
    await settle(tester);
    expect(vm.player.queueTracks.map((t) => t.id), ['1']);
  });

  testWidgets('favoriting a track dynamically updates the count next to Favorites in the sidebar', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final navFavorites = Localizer.get('NavFavorites');
    expect(find.text(navFavorites), findsOneWidget);
    expect(vm.favorites.tracks, isEmpty);

    final favoritesItem = find.ancestor(of: find.text(navFavorites), matching: find.byType(InkWell));
    expect(find.descendant(of: favoritesItem, matching: find.text('0')), findsOneWidget);

    vm.library.toggleFavorite('1');
    await tester.pump();
    await settle(tester);

    expect(vm.favorites.tracks, hasLength(1));
    expect(find.descendant(of: favoritesItem, matching: find.text('1')), findsOneWidget);

    vm.library.toggleFavorite('1');
    await tester.pump();
    await settle(tester);

    expect(vm.favorites.tracks, isEmpty);
    expect(find.descendant(of: favoritesItem, matching: find.text('0')), findsOneWidget);
  });

  testWidgets("a desktop's keys play, skip, seek and set the volume, but leave a text field's typing alone", (
    tester,
  ) async {
    final driver = FakeAudioDriver();
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What'),
        TestSupport.makeTrack('2', 'Blue in Green'),
      ]);
      library.initialize();
      return createMainViewModel(library, TestSupport.createEngine(driver));
    });
    final player = vm.player;
    final tracks = vm.library.tracks.toList();
    player.playQueue(tracks, tracks.first);
    await settle(tester);
    Future<void> press(LogicalKeyboardKey key, {LogicalKeyboardKey? modifier}) async {
      if (modifier != null) await tester.sendKeyDownEvent(modifier);
      await tester.sendKeyEvent(key);
      if (modifier != null) await tester.sendKeyUpEvent(modifier);
      await tester.pump();
    }

    await press(LogicalKeyboardKey.space);
    expect(player.isPlaying, isFalse);
    await press(LogicalKeyboardKey.space);
    expect(player.isPlaying, isTrue);
    await press(LogicalKeyboardKey.arrowRight, modifier: LogicalKeyboardKey.shiftLeft);
    expect(player.position.value, const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 300)); // the seek goes out
    final volume = player.volume;
    await press(LogicalKeyboardKey.arrowDown, modifier: LogicalKeyboardKey.controlLeft);
    expect(player.volume, volume - 5);
    await press(LogicalKeyboardKey.arrowRight, modifier: LogicalKeyboardKey.controlLeft);
    expect(player.currentTrack, tracks[1]);

    await press(LogicalKeyboardKey.keyF, modifier: LogicalKeyboardKey.controlLeft);
    final field = find.byType(EditableText).first;
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    await press(LogicalKeyboardKey.space);
    await press(LogicalKeyboardKey.arrowLeft, modifier: LogicalKeyboardKey.controlLeft);
    expect(player.isPlaying, isTrue, reason: 'the keys belong to the field');
    expect(player.currentTrack, tracks[1]);
  });

  testWidgets("an album of two discs shows each disc's heading over its tracks, in its own order only", (tester) async {
    for (final size in [const Size(1400, 900), const Size(400, 860)]) {
      final vm = await pumpApp(tester, size, () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'Intro', album: 'Double', trackNumber: 1),
          TestSupport.makeTrack('2', 'Closer', album: 'Double', trackNumber: 2),
          TestSupport.makeTrack('3', 'Second Start', album: 'Double', trackNumber: 1, discNumber: 2),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      vm.openAlbum(vm.library.albums.single);
      await settle(tester);
      expect(find.text(Localizer.format('DiscNumber', [1])), findsOneWidget);
      expect(find.text(Localizer.format('DiscNumber', [2])), findsOneWidget);
      expect(
        tester.getTopLeft(find.text(Localizer.format('DiscNumber', [2]))).dy,
        allOf(
          greaterThan(tester.getTopLeft(find.text('Closer')).dy),
          lessThan(tester.getTopLeft(find.text('Second Start')).dy),
        ),
      );

      if (size.width > 1000) {
        await tester.tap(find.text(Localizer.get('ColTitle')));
        await settle(tester);
        expect(find.text(Localizer.format('DiscNumber', [1])), findsNothing, reason: 'sorted by title the discs mix');
      }
    }
  });

  testWidgets('Escape closes a dialog first, and only then steps back', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.albums);
    vm.navigateTo(AppSection.playlists);
    await settle(tester);
    await tester.tap(find.text(Localizer.get('PlaylistNew')).first);
    await settle(tester);
    expect(find.text(Localizer.get('PlaylistNamePlaceholder')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.text(Localizer.get('PlaylistNamePlaceholder')), findsNothing);
    expect(vm.selectedSection, AppSection.playlists, reason: 'the page under the dialog stays');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(vm.selectedSection, AppSection.albums);
  });

  testWidgets(
    'typing in the search shows the results and its clear button; Escape steps out, empties it and leaves it',
    (tester) async {
      final vm = await pumpApp(tester, const Size(1400, 900));
      final clear = find.byTooltip(Localizer.get('TipClearSearch'));
      Finder field() => find.byType(TextField).first;
      bool focused() => tester.widget<TextField>(field()).focusNode!.hasFocus;
      expect(clear, findsNothing);

      await tester.enterText(field(), 'daft');
      await settle(tester);
      expect(vm.isSearchActive, isTrue);
      expect(find.text('Random Access Memories'), findsWidgets);
      expect(clear, findsOneWidget);
      expect(focused(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(vm.isSearchActive, isFalse);
      expect(clear, findsNothing);
      expect(tester.widget<TextField>(field()).controller!.text, isEmpty);
      expect(focused(), isFalse, reason: 'the cursor leaves the field');

      // In the field with nothing typed, Escape leaves the field; the album open under it stays.
      vm.openAlbum(vm.library.albums.first);
      await settle(tester);
      vm.focusSearch();
      await settle(tester);
      expect(focused(), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(focused(), isFalse);
      expect(vm.albums.isAlbumDetailOpen, isTrue);

      tester.view.physicalSize = const Size(400, 860);
      vm.openSearch();
      await settle(tester);
      await tester.enterText(field(), 'miles');
      await settle(tester);
      expect(clear, findsOneWidget);
      await tester.tap(clear);
      await settle(tester);
      expect(clear, findsNothing);
      expect(vm.searchQuery, isEmpty);
    },
  );

  testWidgets("a search emptied in the header's field is over: the sidebar's section closes the open album again", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.isSidebarPinned = true; // beside the page, as a tablet's
    await tester.pump();
    Finder field() => find.byType(TextField).first;
    Future<void> openAlbum() async {
      vm.navigateTo(AppSection.albums);
      vm.openAlbum(vm.library.albums.first);
      await settle(tester);
    }

    Future<void> tapAlbums() async {
      await tester.tap(find.text(Localizer.get('NavAlbums')).first);
      await settle(tester);
    }

    // Cleared with its button...
    await openAlbum();
    await tester.enterText(field(), 'daft');
    await settle(tester);
    await tester.tap(find.byTooltip(Localizer.get('TipClearSearch')));
    await settle(tester);
    expect(vm.albums.isAlbumDetailOpen, isTrue);
    await tapAlbums();
    expect(vm.albums.isAlbumDetailOpen, isFalse);

    // ...or by deleting what was typed.
    await openAlbum();
    await tester.enterText(field(), 'daft');
    await settle(tester);
    await tester.enterText(field(), '');
    await settle(tester);
    await tapAlbums();
    expect(vm.albums.isAlbumDetailOpen, isFalse);
  });

  testWidgets('a narrow window gets the phone layout with the bottom navigation', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    expect(find.byType(PhoneLayout), findsOneWidget);
    expect(find.text(Localizer.get('NavTracks')), findsOneWidget); // the bottom navigation's label

    await tester.tap(find.text(Localizer.get('NavTracks')));
    await settle(tester);
    expect(vm.selectedSection, AppSection.tracks);
    expect(find.text('So What'), findsOneWidget);
  });

  testWidgets(
    "the full-screen player's Queue and Lyrics buttons open them over the track, the cover flying to its row",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860));
      vm.player.playQueue(vm.library.tracks);
      vm.openNowPlaying();
      await settle(tester);
      final page = find.byType(NowPlayingPage);
      Finder button(String key) => find.descendant(of: page, matching: find.byTooltip(Localizer.get(key)));
      final flying = find.descendant(of: page, matching: find.byType(CoverFlightBetween));
      // The lyrics are at the top right, beside the devices; lit while open.
      final lyricsButton = button('TabLyrics');
      Future<void> lyrics() => tester.tap(lyricsButton);
      bool lit() =>
          tester
              .widget<IconButton>(
                find.ancestor(of: find.byIcon(Icons.lyrics_outlined), matching: find.byType(IconButton)),
              )
              .isSelected ??
          false;
      expect(tester.getCenter(lyricsButton).dy, lessThan(100), reason: 'in the top row');

      expect(find.byType(QueueList), findsNothing);

      await tester.tap(button('Queue'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(flying, findsOneWidget, reason: 'the cover on its way to the row over the queue');
      await settle(tester);
      expect(flying, findsNothing);
      expect(vm.nowPlayingTab, NowPlayingTab.queue);
      expect(find.byType(QueueList), findsOneWidget);

      // From the queue to the lyrics the row stays: no flight.
      await lyrics();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(flying, findsNothing);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.lyrics);
      expect(lit(), isTrue);
      expect(find.byType(LyricsView), findsOneWidget);

      // Chosen again, back to the track, the cover flying back out.
      await lyrics();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(flying, findsOneWidget);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.track);
      expect(find.byType(LyricsView), findsNothing);

      // The row over a list leads back too.
      await tester.tap(button('Queue'));
      await settle(tester);
      await settle(tester); // the cover's flight
      await tester.tap(find.descendant(of: page, matching: find.text(vm.player.nowPlayingTitle)).first);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.track);
    },
  );

  testWidgets(
    "a drag up over the player's track brings the queue up with the finger, one down over its row the track",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860));
      vm.player.playQueue(vm.library.tracks);
      vm.openNowPlaying();
      await settle(tester);
      final page = find.byType(NowPlayingPage);
      final flying = find.descendant(of: page, matching: find.byType(CoverFlightBetween));
      final cover = tester.getCenter(find.descendant(of: page, matching: find.byType(CoverImage)).first);

      // A little way: the cover follows the finger, and goes back when let go.
      var gesture = await tester.startGesture(cover);
      await gesture.moveBy(const Offset(0, -20));
      await gesture.moveBy(const Offset(0, -60));
      await tester.pump();
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      expect(flying, findsOneWidget, reason: 'on its way with the finger');
      await gesture.up();
      await settle(tester);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.track);
      expect(flying, findsNothing);
      expect(find.byType(QueueList), findsNothing);

      // A tap on the cover does nothing (the Queue button and the swipe up are the ways there); the row's title leads
      // back.
      await tester.tapAt(cover);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.track);
      await tester.tap(find.descendant(of: page, matching: find.byTooltip(Localizer.get('Queue'))));
      await settle(tester);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.queue);
      await tester.tap(find.descendant(of: page, matching: find.text(vm.player.nowPlayingTitle)).first);
      await settle(tester);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.track);

      // Past half the way: the queue.
      gesture = await tester.startGesture(cover);
      await gesture.moveBy(const Offset(0, -20));
      await gesture.moveBy(const Offset(0, -300));
      await tester.pump();
      await gesture.up();
      await settle(tester);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.queue);
      expect(flying, findsNothing, reason: 'landed');
      expect(vm.isNowPlayingOpen, isTrue, reason: 'the player stays up');

      // Down over the row: the track again, the player still up.
      final row = tester.getCenter(find.descendant(of: page, matching: find.text(vm.player.nowPlayingTitle)).first);
      gesture = await tester.startGesture(row);
      await gesture.moveBy(const Offset(0, 20));
      await gesture.moveBy(const Offset(0, 300));
      await tester.pump();
      await gesture.up();
      await settle(tester);
      await settle(tester);
      expect(vm.nowPlayingTab, NowPlayingTab.track);
      expect(vm.isNowPlayingOpen, isTrue);
    },
  );

  testWidgets("the full-screen player says what it plays from, and only that it plays when that isn't known", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    final album = vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue');
    vm.albums.playAlbum(album);
    vm.openNowPlaying();
    await settle(tester);
    final page = find.byType(NowPlayingPage);
    expect(find.descendant(of: page, matching: find.text(Localizer.get('PlayingFrom'))), findsOneWidget);
    expect(find.descendant(of: page, matching: find.text('Kind of Blue')), findsWidgets);

    // A single track from the search's best match: from nothing in particular.
    vm.player.playQueue([album.tracks.last], album.tracks.last);
    await settle(tester);
    expect(find.descendant(of: page, matching: find.text(Localizer.get('NowPlaying'))), findsOneWidget);
  });

  testWidgets('the mini player opens the full-screen player, and back closes it', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    expect(find.byType(NowPlayingPage), findsNothing);

    vm.player.currentTrack = vm.library.tracks.first;
    await settle(tester);
    final miniTitle = find.descendant(of: find.byType(Scaffold), matching: find.text(vm.library.tracks.first.title));
    expect(miniTitle, findsOneWidget);

    await tester.tap(miniTitle);
    await settle(tester);
    expect(vm.isNowPlayingOpen, isTrue);
    expect(find.byType(NowPlayingPage), findsOneWidget);

    await tester.tap(find.byTooltip(Localizer.get('Queue')));
    await settle(tester);
    expect(vm.nowPlayingTab, NowPlayingTab.queue);

    // The system back button (Android) arrives as a pop of the route: from the queue it returns to the player, then
    // closes it.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(vm.isNowPlayingOpen, isTrue);
    expect(vm.nowPlayingTab, NowPlayingTab.track);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(vm.isNowPlayingOpen, isFalse);
  });

  testWidgets("the mini player's cover flies into the full-screen player's as it rises, and back as it goes down", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.currentTrack = vm.library.tracks.first;
    await settle(tester);
    final sheet = tester.widget<PlayerSheetScope>(find.byType(PlayerSheetScope)).sheet;
    final flying = find.byType(CoverFlightBetween);
    Finder end({required bool own}) => find.byWidgetPredicate((w) => w is PlayerSheetCover && w.own == own);
    double shown({required bool own}) => tester
        .widget<Opacity>(
          find
              .descendant(
                of: end(own: own),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;
    final mini = tester.getCenter(find.byKey(sheet.miniCover));

    vm.openNowPlaying();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(flying, findsOneWidget, reason: 'on its way');
    expect((shown(own: false), shown(own: true)), (0, 0), reason: 'the flying one shows for both ends');
    final between = tester.getCenter(flying).dy;
    await settle(tester);
    expect((flying.evaluate().isEmpty, shown(own: true)), (true, 1), reason: 'landed');
    expect(between, inExclusiveRange(tester.getCenter(end(own: true)).dy, mini.dy), reason: 'up from the mini player');

    vm.closeNowPlaying();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(flying, findsOneWidget, reason: 'on its way back');
    await settle(tester);
    expect((flying.evaluate().isEmpty, shown(own: false)), (true, 1), reason: 'home');
  });

  testWidgets("a phone's mini player skips by a swipe anywhere over it up to Play, beside a short title too", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    final tracks = vm.library.tracks.take(2).toList();
    vm.player.playQueue(tracks, tracks.first);
    await settle(tester);
    final sheet = tester.widget<PlayerSheetScope>(find.byType(PlayerSheetScope)).sheet;
    final title = tester.getRect(
      find.descendant(of: find.byKey(sheet.miniBar), matching: find.text(tracks.first.title)),
    );
    final play = tester.getRect(find.descendant(of: find.byKey(sheet.miniBar), matching: find.byType(PlayButton)));
    // In the empty room between the title's end and Play.
    final empty = Offset((title.right + play.left) / 2, title.center.dy);
    expect(empty.dx, greaterThan(title.right + 10));

    await tester.flingFrom(empty, const Offset(-200, 0), 1000);
    await settle(tester);
    expect(vm.player.currentTrack, same(tracks.last));
  });

  testWidgets("a phone's mini player slides the next track in on the first skip by a button too", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    final tracks = vm.library.tracks.take(2).toList();
    vm.player.playQueue(tracks, tracks.first);
    await settle(tester);
    final sheet = tester.widget<PlayerSheetScope>(find.byType(PlayerSheetScope)).sheet;
    Finder inBar(String text) => find.descendant(of: find.byKey(sheet.miniBar), matching: find.text(text));

    vm.player.nextTrack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(inBar(tracks.first.title), findsOneWidget, reason: 'going out');
    expect(tester.getCenter(inBar(tracks.last.title)).dx, greaterThan(tester.getCenter(inBar(tracks.first.title)).dx));
    await settle(tester);
    expect(inBar(tracks.first.title), findsNothing);
  });

  testWidgets('a skip in the full-screen player shows the next track\'s title and cover', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    final tracks = vm.library.tracks.take(2).toList();
    for (final track in tracks) {
      track.coverArtPath = '/covers/${track.id}.jpg';
    }
    final page = find.byType(NowPlayingPage);
    Finder onPage(Finder finder) => find.descendant(of: page, matching: finder);
    String? coverOnPage() => tester.widget<CoverImage>(onPage(find.byType(CoverImage))).path;

    vm.player.playQueue(tracks, tracks.first);
    vm.openNowPlaying();
    await settle(tester);
    expect(onPage(find.text(tracks.first.title)), findsOneWidget);
    expect(coverOnPage(), tracks.first.coverArtPath);

    vm.player.nextTrack();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // A button's skip slides as a swipe does: the next track's page comes in from the right, the old one going out.
    expect(onPage(find.text(tracks.first.title)), findsOneWidget, reason: 'going out');
    expect(
      tester.getCenter(onPage(find.text(tracks.last.title))).dx,
      greaterThan(tester.getCenter(onPage(find.text(tracks.first.title))).dx),
      reason: 'coming in from the right',
    );
    await settle(tester);

    expect(onPage(find.text(tracks.last.title)), findsOneWidget);
    expect(onPage(find.text(tracks.first.title)), findsNothing);
    expect(coverOnPage(), tracks.last.coverArtPath);
  });

  testWidgets('the search box is centred on the window, and stays put when a mode lights up', (tester) async {
    // The test font draws every letter as a full square, so the header needs a wider window than real text does.
    final vm = await pumpApp(tester, const Size(1920, 1000));
    final search = find.byType(TextField).first;
    expect(tester.getCenter(search).dx, closeTo(960, 0.5));
    final before = tester.getRect(search);

    await tester.runAsync(vm.player.toggleExclusiveMode);
    await settle(tester);

    expect(vm.player.isExclusiveMode, isTrue);
    expect(tester.getRect(search), before);
  });

  testWidgets('on a phone the lyric being sung, drawn larger, still fits the width', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final driver = FakeAudioDriver();
    final vm = (await tester.runAsync(() async {
      final library = createLibrary([TestSupport.makeTrack('1', 'Song')]);
      library.initialize();
      return createMainViewModel(library, TestSupport.createEngine(driver));
    }))!;
    const line = "(La, la, la) I'm caught up in the rapture of love, nothing else can compare";
    vm.lyrics.own = (_) async => '[00:00.50]$line\n[00:30.00]When I feel the magic of you';
    await tester.pumpWidget(WiretuneApp(vm: vm));

    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    vm.nowPlayingTab = NowPlayingTab.lyrics;
    await tester.runAsync(() async {
      await until(() => vm.lyrics.isSynced);
      await driver.seek(const Duration(seconds: 1));
    });
    await settle(tester);

    expect(vm.lyrics.currentLine.value, 0);
    final list = tester.getRect(find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(ListView)));
    final sung = tester.getRect(find.text(line));
    expect(sung.left, greaterThanOrEqualTo(list.left));
    expect(sung.right, lessThanOrEqualTo(list.right));
  });

  testWidgets("the lyrics follow a jump far ahead in the song to its line, which wasn't built yet", (tester) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final driver = FakeAudioDriver();
    final vm = (await tester.runAsync(() async {
      final library = createLibrary([TestSupport.makeTrack('1', 'Song', minutes: 6)]);
      library.initialize();
      return createMainViewModel(library, TestSupport.createEngine(driver));
    }))!;
    // A line every five seconds, as far as five minutes.
    vm.lyrics.own = (_) async => [
      for (var i = 0; i < 60; i++)
        '[${(i * 5 ~/ 60).toString().padLeft(2, '0')}:${(i * 5 % 60).toString().padLeft(2, '0')}.00]Line $i',
    ].join('\n');
    await tester.pumpWidget(WiretuneApp(vm: vm));
    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    vm.nowPlayingTab = NowPlayingTab.lyrics;
    await tester.runAsync(() async {
      await until(() => vm.lyrics.isSynced);
      await driver.seek(const Duration(seconds: 1));
    });
    await settle(tester);
    expect(find.text('Line 55'), findsNothing, reason: 'far down, not built');

    await tester.runAsync(() => driver.seek(const Duration(seconds: 55 * 5 + 1)));
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(vm.lyrics.currentLine.value, 55);
    final list = tester.getRect(find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(ListView)));
    final sung = tester.getRect(find.text('Line 55'));
    expect(sung.top, greaterThanOrEqualTo(list.top));
    expect(sung.bottom, lessThanOrEqualTo(list.bottom), reason: 'scrolled to it');
  });

  testWidgets("a table row shows the heart and a menu with the rest, which a right click opens with the heart's", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final favorite = vm.library.tracks.first;
    vm.library.toggleFavorite(favorite.id);
    vm.navigateTo(AppSection.favorites);
    await settle(tester);

    Finder inList(IconData icon) => find.descendant(of: find.byType(TrackSliver), matching: find.byIcon(icon));
    expect(inList(Icons.playlist_add_rounded), findsNothing);
    expect(inList(Icons.visibility_off_outlined), findsNothing);
    expect(
      tester.getCenter(inList(Icons.favorite_rounded)).dx,
      lessThan(tester.getCenter(inList(Icons.more_vert_rounded)).dx),
    );

    await tester.tap(inList(Icons.more_vert_rounded));
    await settle(tester);
    expect(find.text(Localizer.get('AddToPlaylist')), findsOneWidget);
    expect(find.text(Localizer.get('RemoveFromFavorites')), findsNothing, reason: 'the heart beside it has it');
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);

    await tester.tap(find.text(favorite.title), buttons: kSecondaryButton);
    await settle(tester);
    // Removing is red, as in every menu; hiding isn't.
    final danger = tester.element(find.text(favorite.title).first).colors.danger;
    Color? colorOf(String key) => tester.widget<Text>(find.text(Localizer.get(key)).last).style?.color;
    expect(colorOf('RemoveFromFavorites'), danger);
    expect(colorOf('HideTrack'), isNot(danger));
    await tester.tap(find.text(Localizer.get('RemoveFromFavorites')).last);
    await settle(tester);
    // Taken away only once asked, as TIDAL asks.
    final asked = find.text(Localizer.format('UnfavoriteConfirm', [favorite.title]));
    expect(asked, findsOneWidget);
    await tester.tap(find.text(Localizer.get('Cancel')));
    await settle(tester);
    expect(vm.library.isFavorite(favorite.id), isTrue);
    final heart = find.descendant(of: find.byType(TrackSliver), matching: find.byIcon(Icons.favorite_rounded));
    await tester.tap(heart.first);
    await settle(tester);
    expect(asked, findsOneWidget, reason: "the row's heart asks too");
    await tester.tap(find.text(Localizer.get('Remove')));
    await settle(tester);
    expect(vm.library.isFavorite(favorite.id), isFalse);
  });

  testWidgets("a phone's track row ends with its menu alone, the favourite in it, so the title has the room", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final row = find.ancestor(of: find.text('So What'), matching: find.byType(InkWell)).first;
    expect(find.descendant(of: row, matching: find.byType(HeartIcon)), findsNothing);
    await tester.tap(find.descendant(of: row, matching: find.byIcon(Icons.more_vert_rounded)));
    await settle(tester);
    await tester.tap(find.text(Localizer.get('Favorite')));
    await settle(tester);
    expect(vm.library.isFavorite('1'), isTrue);
  });

  testWidgets("the mini player's cover and Play stand over the nav's Artists and Playlists icons", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([TestSupport.makeTrack('1', 'So What', album: 'Kind of Blue')]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.player.playQueue(vm.library.tracks);
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    double centre(Finder finder) => tester.getCenter(finder).dx;
    final cover = find.byWidgetPredicate((w) => w is CoverImage && w.size == 44);
    expect(centre(cover), moreOrLessEquals(centre(find.byIcon(Icons.person_rounded).last), epsilon: 0.5));
    expect(
      centre(find.byWidgetPredicate((w) => w is PlayButton && w.size == 38)),
      moreOrLessEquals(centre(find.byIcon(Icons.queue_music_rounded).last), epsilon: 0.5),
    );
  });

  testWidgets("renaming a playlist on a phone fits the field and its buttons on the screen", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    final playlist = vm.library.createPlaylist('My summer playlist');
    vm.navigateTo(AppSection.playlists);
    vm.playlists.openPlaylist(vm.library.getPlaylist(playlist.id));
    await settle(tester);
    vm.playlists.startRename();
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byTooltip(Localizer.get('Cancel'))).right, lessThanOrEqualTo(400));
    expect(tester.getSize(find.byType(TextField)).height, lessThan(56));
  });

  testWidgets('a phone lists albums and artists as rows, and a row opens its page', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    // Rows: one under the other, not tiles side by side.
    void expectRows(String first, String second) {
      final (a, b) = (tester.getTopLeft(find.text(first)), tester.getTopLeft(find.text(second)));
      expect(a.dx, b.dx);
      expect(a.dy, isNot(b.dy));
    }

    vm.navigateTo(AppSection.albums);
    await settle(tester);
    expectRows('Kind of Blue', 'Random Access Memories');
    expect(find.text(Localizer.format('AlbumCount', [2])), findsOneWidget); // under the title
    await tester.tap(find.text('Kind of Blue'));
    await settle(tester);
    expect(vm.albums.selectedAlbum?.title, 'Kind of Blue');

    vm.navigateTo(AppSection.artists);
    await settle(tester);
    expectRows('Daft Punk', 'Miles Davis');
    expect(find.text(Localizer.format('ArtistCount', [2])), findsOneWidget);
    expect(
      find.text('${Localizer.format('AlbumCount', [1])}  •  ${Localizer.format('TrackCount', [2])}'),
      findsOneWidget,
    );
    await tester.tap(find.text('Miles Davis'));
    await settle(tester);
    expect(vm.artists.selectedArtist?.name, 'Miles Davis');
  });

  testWidgets("the quality tag sits on an album's cover; a playlist has none", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    void expectOnCover(Finder page, Finder cover) {
      final tag = find.descendant(of: page, matching: find.byType(QualityTag));
      expect(tag, findsOneWidget); // and nowhere else on the page
      final (on, under) = (tester.getRect(tag), tester.getRect(cover));
      expect(under.intersect(on), on, reason: '$on lies inside $under');
    }

    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
    await settle(tester);
    final header = find.byType(DetailHeader);
    expectOnCover(header, find.descendant(of: header, matching: find.byType(CoverImage)));

    final playlist = (await tester.runAsync(() async {
      final created = vm.library.createPlaylist('Mix');
      vm.library.addTracksToPlaylist(created.id, [vm.library.tracks.first.id]);
      return vm.library.getPlaylist(created.id);
    }))!;
    vm.navigateTo(AppSection.playlists);
    await settle(tester);
    expect(find.text('Mix'), findsOneWidget);
    expect(find.byType(QualityTag), findsNothing); // nor in the list of playlists
    vm.playlists.openPlaylist(playlist);
    await settle(tester);
    expect(find.descendant(of: header, matching: find.byType(QualityTag)), findsNothing);
  });

  testWidgets('a phone shows quality tags in its album rows and leaves them out of its queue', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    expect(find.text('Kind of Blue'), findsOneWidget);
    expect(find.byType(QualityTag), findsWidgets);

    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    vm.nowPlayingTab = NowPlayingTab.queue;
    await settle(tester);
    expect(find.byType(QueueList), findsOneWidget);
    expect(find.descendant(of: find.byType(QueueList), matching: find.byType(QualityTag)), findsNothing);
  });

  testWidgets('a TV always gets the wide layout, whatever the reported size', (tester) async {
    AppPlatform.forTesting(tv: true);
    await pumpApp(tester, const Size(640, 360));
    expect(find.byType(WideLayout), findsOneWidget);
  });

  testWidgets('every section renders in both layouts, in both themes', (tester) async {
    for (final size in const [Size(1400, 900), Size(1000, 700), Size(400, 860)]) {
      final vm = await pumpApp(tester, size);
      vm.player.currentTrack = vm.library.tracks.first;
      for (final theme in WiretuneTheme.values) {
        vm.setTheme(theme, persist: false);
        for (final section in AppSection.values) {
          vm.navigateTo(section);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '$section at $size, $theme');
        }
        // An album's page too, where the Dark theme has its black page and its wash.
        vm.openAlbum(vm.library.albums.first);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'an album at $size, $theme');
      }
    }
  });

  testWidgets("a long press on a phone's track row opens its menu, but not in a playlist it reorders", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    await tester.longPress(find.text('So What').first);
    await settle(tester);
    expect(find.text(Localizer.get('PlayNext')), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await settle(tester);

    final mix = (await tester.runAsync(() async {
      final created = vm.library.createPlaylist('Mix');
      vm.library.addTracksToPlaylist(created.id, ['1', '2']);
      return created;
    }))!;
    vm.navigateTo(AppSection.playlists);
    vm.playlists.openPlaylist(vm.library.getPlaylist(mix.id));
    await settle(tester);
    await tester.longPress(find.text('So What').first);
    await settle(tester);
    expect(find.text(Localizer.get('PlayNext')), findsNothing, reason: 'there it lifts the row to move it');
  });

  testWidgets("a phone's favourites have a ⋮ in the download's place: queue them, or download them", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860), createWithServer);
    vm.library
      ..toggleFavorite('1')
      ..setFavorite('s1', true); // not signed in: as the server told it
    vm.navigateTo(AppSection.favorites);
    await settle(tester);
    final more = find.descendant(of: find.byType(PageHeader), matching: find.byIcon(Icons.more_vert_rounded));
    final sort = find.descendant(of: find.byType(PageHeader), matching: find.byType(SortButtons));
    expect(tester.getRect(sort).right, lessThanOrEqualTo(tester.getRect(more).left), reason: 'beside the sort');
    expect(find.descendant(of: find.byType(PageHeader), matching: find.byIcon(Icons.download_rounded)), findsNothing);

    await tester.tap(more);
    await settle(tester);
    Finder inSheet(String key) =>
        find.descendant(of: find.byType(BottomSheet), matching: find.text(Localizer.get(key)));
    for (final key in ['PlayNext', 'AddToQueue', 'Download']) {
      expect(inSheet(key), findsOneWidget, reason: key);
    }
    // Play and Shuffle are beside it already; the favourites need no playlist of their own.
    for (final key in ['Play', 'Shuffle', 'AddToPlaylist']) {
      expect(inSheet(key), findsNothing, reason: key);
    }
    await tester.tap(find.text(Localizer.get('AddToQueue')));
    await settle(tester);
    expect(vm.player.queueTracks.map((t) => t.id), contains('1'));
  });

  testWidgets("a phone's round Play button says to a screen reader what it does", (tester) async {
    final semantics = tester.ensureSemantics();
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.openAlbum(vm.library.albums.first);
    await settle(tester);
    final button = find.descendant(of: find.byType(ListPlayButton), matching: find.byType(FilledButton));
    expect(tester.getSemantics(button), isSemantics(label: Localizer.get('Play'), hasTapAction: true));
    await tester.tap(button);
    await settle(tester);
    expect(tester.getSemantics(button), isSemantics(label: Localizer.get('Pause'), hasTapAction: true));
    semantics.dispose();
  });

  testWidgets("a phone's full-screen player comes down solid, and its colours stay behind the mini player, fading", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    vm.openNowPlaying();
    await settle(tester);
    final wash = find.byWidgetPredicate((w) => w is AmbientBackdrop && w.nowPlaying && w.colour == 1);
    final player = find.byType(NowPlayingPage);

    vm.closeNowPlaying();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(player, findsOneWidget, reason: 'on its way down');
    expect(wash, findsOneWidget, reason: "the player's own");
    await tester.pump(const Duration(milliseconds: 100));
    expect(player, findsNothing, reason: 'landed');
    expect(wash, findsOneWidget, reason: 'behind the mini player');
    await tester.pump(const Duration(milliseconds: 150));
    final fading = tester.widget<Opacity>(find.ancestor(of: wash, matching: find.byType(Opacity)).first).opacity;
    expect(fading, inExclusiveRange(0, 1));
    await settle(tester);
    expect(wash, findsNothing, reason: 'faded, and no longer drawn');
  });

  testWidgets("a screen reader finds only the full-screen player while it is open, not the page under it", (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final vm = await pumpApp(tester, const Size(400, 860));
    final tab = find.semantics.byLabel(Localizer.get('NavAlbums'));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    expect(tab, findsOne);
    vm.openNowPlaying();
    await settle(tester);
    expect(tab, findsNothing);
    vm.closeNowPlaying();
    await settle(tester);
    expect(tab, findsOne);
    semantics.dispose();
  });

  testWidgets('a small phone, a 1080p TV and a small computer window render every section in every language with a '
      'large font without overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (language, size, tv) in [
      for (final LanguageInfo(code: language) in Localizer.languages)
        for (final (size, tv) in const [(Size(360, 640), false), (Size(960, 540), true), (Size(1280, 720), false)])
          (language, size, tv),
    ]) {
      Localizer.instance.setLanguage(language);
      AppPlatform.forTesting(tv: tv);
      // A server's album too: its download button stands beside Play and Shuffle.
      final vm = await pumpApp(tester, size, createWithServer);
      vm.library.setFavorite('s1', true); // not signed in: as the server told it
      vm.player.currentTrack = vm.library.tracks.first;
      for (final section in AppSection.values) {
        vm.navigateTo(section);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '$section at $size in $language');
      }
      for (final album in vm.library.albums) {
        vm.openAlbum(album);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: '${album.title} at $size in $language');
      }
      vm.openArtist(vm.library.artists.first);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: 'artist detail at $size in $language');
      if (!tv) {
        vm.openNowPlaying();
        for (final tab in NowPlayingTab.values) {
          vm.nowPlayingTab = tab;
          await settle(tester);
          expect(tester.takeException(), isNull, reason: 'now playing tab $tab at $size in $language');
        }
        vm.closeNowPlaying();
      }
    }
  });

  testWidgets("a small phone's Settings cards show all they hold in every language with a large font", (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    AppPlatform.forTesting(system: 'android');
    // An administrator's, on a phone that has mobile data: the most there is to show.
    final vm = await pumpApp(tester, const Size(360, 1600), () async {
      final library = createLibrary();
      library.initialize();
      return MainViewModel(
        TestSupport.createEngine(),
        library,
        await signedInSession(library, tracks: [TestSupport.makeServerTrack('s1', 'Naima')]),
        capabilities: const DeviceCapabilities(kind: DeviceKind.phone, mobileData: Stream.empty()),
      );
    });
    addTearDown(vm.dispose);
    vm.isEqualizerOn = true;
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    final titles = find.byIcon(Icons.expand_more_rounded, skipOffstage: false);
    for (var i = 0; i < titles.evaluate().length; i++) {
      await tester.ensureVisible(titles.at(i));
      await settle(tester);
      await tester.tap(titles.at(i));
      await settle(tester);
    }
    expect(find.text(Localizer.get('DownloadsSyncOnMobileData'), skipOffstage: false), findsOneWidget);
    for (final LanguageInfo(:code) in Localizer.languages) {
      vm.changeLanguage(code);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: code);
    }
    // Folded again, for the tests after this one.
    for (var i = titles.evaluate().length - 1; i >= 0; i--) {
      await tester.ensureVisible(titles.at(i));
      await settle(tester);
      await tester.tap(titles.at(i));
      await settle(tester);
    }
    await tester.runAsync(pumpEventQueue);
  });

  testWidgets('a name too long for its lines on an album’s page is set smaller, on a line more, and read whole', (
    tester,
  ) async {
    const long = 'Music for the Opening and the Closing of Doors, Volume Two';
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'Interlude', album: long),
        TestSupport.makeTrack('2', 'Other', album: 'Short'),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    Text name(String title) => tester.widget<Text>(
      find.descendant(
        of: find.byType(DetailHeader),
        matching: find.byWidgetPredicate((w) => w is Text && w.data?.replaceAll(' ', ' ') == title),
      ),
    );
    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Short'));
    await settle(tester);
    expect((name('Short').style!.fontSize, name('Short').maxLines), (FontSizes.hero, 2));
    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == long));
    await settle(tester);
    expect((name(long).style!.fontSize, name(long).maxLines), (FontSizes.page, 3));
  });

  testWidgets('the header of a playlist with nothing in it offers nothing to queue or add', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final empty = (await tester.runAsync(() async => vm.library.createPlaylist('Empty')))!;
    vm.navigateTo(AppSection.playlists);
    vm.playlists.openPlaylist(vm.library.getPlaylist(empty.id));
    await settle(tester);
    HeaderIconButton button(String tip) => tester.widget<HeaderIconButton>(
      find.byWidgetPredicate((w) => w is HeaderIconButton && w.tooltip == Localizer.get(tip)),
    );
    for (final tip in ['PlayNext', 'AddToQueue', 'AddToPlaylist']) {
      expect(button(tip).onPressed, isNull, reason: tip);
    }
    expect(button('PlaylistDeleteAction').onPressed, isNotNull);
  });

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

  group('on a phone, while music plays', () {
    // Each frame costs battery there: nothing may keep drawing frames on its own for as long as the music lasts.
    Future<(MainViewModel, FakeAudioDriver)> playWithCover(WidgetTester tester) async {
      AppPlatform.forTesting(system: 'android');
      tester.view.physicalSize = const Size(400, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final driver = FakeAudioDriver();
      final vm = (await tester.runAsync(() async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue'),
          TestSupport.makeTrack('2', 'Blue in Green', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 2),
        ]);
        library.initialize();
        return createMainViewModel(library, TestSupport.createEngine(driver));
      }))!;
      // The backdrop only has something to move once a cover is there.
      final cover = writeCover(Directory.systemTemp.createTempSync('wiretune_cover_'));
      for (final track in vm.library.tracks) {
        track.coverArtPath = cover;
      }
      await tester.pumpWidget(WiretuneApp(vm: vm));
      vm.player.playQueue(vm.library.tracks);
      await loadCovers(tester, washOf(find.byType(PhoneLayout)));
      expect(vm.player.isPlaying, isTrue);
      expect(washOf(find.byType(PhoneLayout)), findsWidgets); // so there is something that could move
      return (vm, driver);
    }

    testWidgets('nothing animates on its own, in the library or the full-screen player', (tester) async {
      final (vm, _) = await playWithCover(tester);
      expect(tester.binding.transientCallbackCount, 0);

      vm.openNowPlaying();
      await loadCovers(tester, washOf(find.byType(NowPlayingPage)));
      expect(washOf(find.byType(NowPlayingPage)), findsWidgets);
      expect(tester.binding.transientCallbackCount, 0);
    });

    testWidgets("the full-screen player rises with its cover's colours, which the page under it shows already", (
      tester,
    ) async {
      final (vm, _) = await playWithCover(tester);
      vm.openNowPlaying();
      await tester.pump();
      expect(washOf(find.byType(NowPlayingPage)), findsWidgets, reason: 'from its first frame, not faded in');
      await loadCovers(tester, find.byType(NowPlayingPage));
    });

    testWidgets('the progress is drawn once a second, not at every position update', (tester) async {
      final (vm, driver) = await playWithCover(tester);
      vm.openNowPlaying();
      await loadCovers(tester, washOf(find.byType(NowPlayingPage)));
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'full-screen player, before',
      ); // everything has come to rest
      final second = vm.player.position.value.inSeconds + 1;
      driver.positionChanged.emit(Duration(seconds: second, milliseconds: 100)); // a new second: drawn
      expect(tester.binding.hasScheduledFrame, isTrue, reason: 'full-screen player');
      await tester.pump();
      for (final ms in [250, 400, 550, 700, 850]) {
        driver.positionChanged.emit(Duration(seconds: second, milliseconds: ms)); // the rest of it: not
        expect(tester.binding.hasScheduledFrame, isFalse, reason: 'full-screen player, $ms ms');
      }
    });

    testWidgets("the full-screen player shows the spectrum between Queue and its menu, analysed only while it's seen", (
      tester,
    ) async {
      final (vm, driver) = await playWithCover(tester);
      expect(driver.spectrumShown, isFalse, reason: 'the mini player has none');
      vm.openNowPlaying();
      await settle(tester);
      final page = find.byType(NowPlayingPage);
      final spectrum = find.descendant(of: page, matching: find.byType(SpectrumVisualizer));
      expect(spectrum, findsOneWidget);
      expect(driver.spectrumShown, isTrue);
      final queue = tester.getRect(find.descendant(of: page, matching: find.byTooltip(Localizer.get('Queue'))));
      final menu = tester.getRect(find.descendant(of: page, matching: find.byTooltip(Localizer.get('TipMore'))));
      final bars = tester.getRect(spectrum);
      expect(bars.left, greaterThan(queue.right));
      expect(bars.right, lessThan(menu.left));
      expect(bars.center.dx, moreOrLessEquals(tester.getCenter(page).dx, epsilon: 1), reason: 'centred');

      // The screen off: nothing analysed; on again, it goes on.
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(driver.spectrumShown, isFalse);
      for (final state in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(driver.spectrumShown, isTrue);

      vm.closeNowPlaying();
      await settle(tester);
      await settle(tester);
      expect(driver.spectrumShown, isFalse, reason: 'the player down');
    });
  });

  testWidgets('a server album, a server track and the favourites download; a local album has nothing to', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900), createWithServer);
    final downloads = vm.downloads;
    final header = find.byType(DetailHeader);
    Finder inHeader(String tooltip) => find.descendant(of: header, matching: find.byTooltip(tooltip));
    Finder inRows(String tooltip) => find.descendant(of: find.byType(TrackSliver), matching: find.byTooltip(tooltip));

    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
    await settle(tester);
    expect(inHeader(Localizer.get('Download')), findsNothing);
    expect(tester.widget<PlayShuffleButtons>(find.byType(PlayShuffleButtons)).download, isNull, reason: 'no button');
    expect(inRows(Localizer.get('Download')), findsNothing);

    final album = vm.library.albums.firstWhere((a) => a.title == 'Giant Steps');
    vm.openAlbum(album);
    await settle(tester);
    await tester.tap(inHeader(Localizer.get('Download')));
    await settle(tester);
    expect(downloads.isAlbumDownloaded(album), isTrue);
    // On its way: the arrow in progress inside a ring that fills as the tracks arrive (none yet, out of two).
    expect(find.descendant(of: header, matching: find.byIcon(Icons.downloading_rounded)), findsOneWidget);
    final ring = tester.widget<CircularProgressIndicator>(
      find.descendant(of: header, matching: find.byType(CircularProgressIndicator)),
    );
    expect(ring.value, 0);
    // The album keeps its tracks: their own menus cannot let them go, and their rows show them coming.
    Future<void> openRowMenu(String title) async {
      final row = find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first;
      await tester.tap(find.descendant(of: row, matching: find.byIcon(Icons.more_vert_rounded)));
      await settle(tester);
    }

    await openRowMenu('Giant Steps');
    final keptByAlbum = find.ancestor(
      of: find.text(Localizer.get('TipDownloaded')),
      matching: find.byWidgetPredicate((w) => w is PopupMenuItem),
    );
    expect(tester.widget<PopupMenuItem<Object?>>(keptByAlbum).enabled, isFalse);
    await tester.tapAt(const Offset(5, 5)); // closes the menu
    await settle(tester);
    expect(album.tracks.map(downloads.isTrackDownloaded), [false, false]);
    expect(album.tracks.map(downloads.stateOf), everyElement(DownloadState.queued));
    expect(
      find.descendant(of: find.byType(TrackSliver), matching: find.byIcon(Icons.downloading_rounded)),
      findsNWidgets(2),
    );
    // Letting it go deletes its copies: asked first, and Cancel keeps it.
    final letGo = inHeader(Localizer.format('DownloadsListProgress', [0, 2]));
    await tester.tap(letGo);
    await settle(tester);
    await tester.tap(find.widgetWithText(TextButton, Localizer.get('Cancel')));
    await settle(tester);
    expect(downloads.isAlbumDownloaded(album), isTrue);
    await tester.tap(letGo);
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, Localizer.get('Delete')));
    await settle(tester);
    expect(downloads.isAlbumDownloaded(album), isFalse);

    // One track, from its row's menu.
    await openRowMenu('Giant Steps');
    await tester.tap(find.text(Localizer.get('Download')));
    await settle(tester);
    expect(downloads.isTrackDownloaded(vm.library.getTrack('s1')!), isTrue);

    // The favourites, from their page.
    vm.library.setFavorite('s2', true); // not signed in: as the server told it
    vm.navigateTo(AppSection.favorites);
    await settle(tester);
    await tester.tap(
      find.descendant(of: find.byType(PlayShuffleButtons), matching: find.byTooltip(Localizer.get('Download'))),
    );
    await settle(tester);
    expect(downloads.areFavoritesDownloaded, isTrue);

    // An artist's albums, from the artist's page.
    final coltrane = vm.library.getArtistByName('John Coltrane')!;
    vm.openArtist(coltrane);
    await settle(tester);
    await tester.tap(inHeader(Localizer.get('Download')));
    await settle(tester);
    expect(downloads.isArtistDownloaded(coltrane), isTrue);
  });

  testWidgets('on a phone a swipe up opens the full-screen player, whose menu adds the track to a playlist', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    await tester.fling(find.text(vm.player.nowPlayingTitle), const Offset(0, -120), 1000); // on the mini player
    await settle(tester);
    expect(vm.isNowPlayingOpen, isTrue);

    final player = find.byType(NowPlayingPage);
    await tester.tap(find.descendant(of: player, matching: find.byTooltip(Localizer.get('TipMore'))));
    await settle(tester);
    expect(find.text(Localizer.get('GoToArtist')), findsOneWidget);
    await tester.tap(find.text(Localizer.get('AddToPlaylist')));
    await settle(tester);
    expect(find.text(Localizer.get('PlaylistNew')), findsOneWidget); // the dialog's way to a new playlist
    // The dialog lies over the player: its button takes the tap, and the player stays open.
    await tester.tap(find.text(Localizer.get('Cancel')));
    await settle(tester);
    expect(find.text(Localizer.get('PlaylistNew')), findsNothing);
    expect(vm.isNowPlayingOpen, isTrue);

    // A swipe down over the cover closes the player.
    await tester.fling(find.descendant(of: player, matching: find.byType(CoverImage)), const Offset(0, 200), 1000);
    await settle(tester);
    expect(vm.isNowPlayingOpen, isFalse);
  });

  testWidgets(
    "a phone's full-screen player rises out of the mini player as the navigation goes down, its controls coming on last",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860));
      vm.player.playQueue(vm.library.tracks);
      await settle(tester);
      Finder named(String type) => find.byWidgetPredicate((widget) => '${widget.runtimeType}' == type);
      final sheet = tester.widget<PlayerSheetScope>(find.byType(PlayerSheetScope)).sheet;
      final nav = find.text(Localizer.get('NavAlbums'));
      final navAt = tester.getRect(nav).top;
      final miniTop = sheet.travel(860);
      final navigation = tester.getRect(find.byKey(sheet.navigation));

      sheet.position.value = 0.4;
      await tester.pump();
      await tester.pump();
      final clip = tester.renderObject<RenderClipRect>(
        find.descendant(of: find.byType(RisingPlayer), matching: find.byType(ClipRect)).first,
      );
      final window = clip.clipper!.getClip(clip.size);
      expect(window.top, moreOrLessEquals(miniTop * 0.6, epsilon: 1), reason: 'its top 40 % of the way up');
      // All of it rides up with its top, as YouTube Music's: its top row as well, not waiting at the screen's top.
      expect(tester.getRect(find.byType(NowPlayingPage)).top, moreOrLessEquals(window.top, epsilon: 1));
      // Its bottom a pixel into the navigation going down, so no hairline shows between them.
      expect(window.bottom, moreOrLessEquals(navigation.top + navigation.height * 0.4 + 1, epsilon: 0.01));
      expect(tester.getRect(nav).top, moreOrLessEquals(navAt + navigation.height * 0.4, epsilon: 1));
      FadeTransition controls() => tester.widget<FadeTransition>(
        find.descendant(of: named('_ShownOpen'), matching: find.byType(FadeTransition)).first,
      );
      expect(controls().opacity.value, 0, reason: 'the controls only on the last half of the way');

      vm.openNowPlaying();
      await settle(tester);
      expect(sheet.position.value, 1);
      expect(controls().opacity.value, 1);
      expect(tester.getRect(nav).top, greaterThanOrEqualTo(860), reason: 'the navigation out of sight');
    },
  );

  testWidgets('on a phone the full-screen player follows the finger, then goes on or back where it is let go', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    final page = find.byType(NowPlayingPage);
    // Its top as drawn: it grows out of the mini player, its top going from the mini player's (closed) to the screen's
    // (open).
    final sheet = tester.widget<PlayerSheetScope>(find.byType(PlayerSheetScope)).sheet;
    final travel = sheet.travel(860);
    expect(travel, moreOrLessEquals(tester.getRect(find.text(vm.player.nowPlayingTitle)).top - 4, epsilon: 20));
    double top() => travel * (1 - sheet.position.value);
    // A test gesture's moves carry no time: let go, it is still, not flung.
    Future<void> drag(Finder from, double dy, {required double whileHeld}) async {
      final finger = await tester.startGesture(tester.getCenter(from));
      await finger.moveBy(Offset(0, dy.sign * 20)); // past the slop: the drag starts here
      await finger.moveBy(Offset(0, dy));
      await tester.pump();
      expect(top(), moreOrLessEquals(whileHeld, epsilon: 1), reason: 'with the finger');
      await finger.up();
      await settle(tester);
    }

    // Up from the mini player, short of half the way: it comes up with the finger, and sinks back.
    final mini = find.text(vm.player.nowPlayingTitle);
    await drag(mini, -250, whileHeld: travel - 250);
    expect((vm.isNowPlayingOpen, page.evaluate().isEmpty), (false, true));

    // Past half: it goes on up, and is open.
    await drag(mini, -450, whileHeld: travel - 450);
    expect((vm.isNowPlayingOpen, top()), (true, 0));

    // Down from the open player, a little: it goes back up, still open.
    await drag(find.descendant(of: page, matching: find.byType(CoverImage)), 200, whileHeld: 200);
    expect((vm.isNowPlayingOpen, top()), (true, 0));
  });

  testWidgets('a phone stays upright; a tablet turns', (tester) async {
    AppPlatform.forTesting(system: 'android');
    final orientations = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') orientations.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));

    await pumpApp(tester, const Size(400, 860));
    expect(orientations.last, ['DeviceOrientation.portraitUp']);
    tester.view.physicalSize = const Size(1280, 800);
    await settle(tester);
    expect(orientations.last, isEmpty, reason: 'every way the system allows');
  });

  testWidgets('the system is told the app wants back exactly while it has somewhere to go back to', (tester) async {
    // Android 16 sends a back gesture to the app only if told so beforehand; else it closes the app.
    final handlesBack = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.setFrameworkHandlesBack') handlesBack.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    vm.albums.openAlbum(vm.albums.displayedAlbums.first);
    await settle(tester);
    expect(handlesBack.last, isTrue, reason: 'an album is open');

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(vm.albums.isAlbumDetailOpen, isFalse);
    expect(handlesBack.last, isTrue, reason: 'back returns to the tab before');

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(vm.selectedSection, isNot(AppSection.albums));
    expect(handlesBack.last, isFalse, reason: 'nothing is left: the system leaves the app');
  });

  testWidgets("a track's menu puts it next in the queue, and says so in green", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    vm.player.playQueue(vm.library.tracks.where((t) => t.title != 'Opening'));
    await settle(tester);
    final menu = find.descendant(
      of: find.ancestor(of: find.text('Opening'), matching: find.byType(InkWell)).first,
      matching: find.byIcon(Icons.more_vert_rounded),
    );

    await tester.tap(menu);
    await settle(tester);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('Opening')), findsOneWidget);
    expect(find.text(Localizer.get('AddToQueue')), findsOneWidget);
    await tester.tap(find.text(Localizer.get('PlayNext')));
    await settle(tester);
    expect(vm.player.queueTracks[vm.player.currentQueueIndex + 1].title, 'Opening');
    expect(find.text(Localizer.format('QueuedNext', ['Opening'])), findsOneWidget);
    final done = tester.widget<Icon>(find.byIcon(Icons.check_circle_outline_rounded));
    expect(
      done.color,
      tester.element(find.byType(PhoneLayout)).colors.palette.success,
      reason: 'green, not the accent',
    );
    await tester.tap(find.text(Localizer.get('Undo')));
    await settle(tester);
    expect(vm.player.queueTracks.map((t) => t.title), isNot(contains('Opening')));
  });

  testWidgets("an album's Add to queue button queues it, and says so", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    final album = vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue');
    vm.player.playQueue(vm.library.tracks.where((t) => t.album != album.title));
    vm.openAlbum(album);
    await settle(tester);
    await tester.tap(find.byTooltip(Localizer.get('AddToQueue')));
    await settle(tester);
    expect(vm.player.queueTracks.skip(1).map((t) => t.album), [album.title, album.title]);
    expect(find.text(Localizer.format('QueuedLast', [album.title])), findsOneWidget);
  });

  testWidgets("on a phone a track's menu downloads it, and the row shows that it is kept", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860), createWithServer);
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    Finder menuOf(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(InkWell)).first,
      matching: find.byIcon(Icons.more_vert_rounded),
    );

    // A local file has nothing to download.
    await tester.tap(menuOf('So What'));
    await settle(tester);
    expect(find.text(Localizer.get('GoToAlbum')), findsOneWidget);
    expect(find.text(Localizer.get('Download')), findsNothing);
    await tester.tapAt(const Offset(10, 10)); // closes the menu
    await settle(tester);

    expect(
      find.descendant(of: find.byType(TrackSliver), matching: find.byIcon(Icons.downloading_rounded)),
      findsNothing,
    );
    await tester.tap(menuOf('Giant Steps'));
    await settle(tester);
    expect(find.text(Localizer.get('AddToPlaylist')), findsOneWidget);
    await tester.tap(find.text(Localizer.get('Download')));
    await settle(tester);
    expect(vm.downloads.isTrackDownloaded(vm.library.getTrack('s1')!), isTrue);
    // Waiting for its turn (the downloads have not started in this test): the arrow in progress beside the artist.
    expect(
      find.descendant(of: find.byType(TrackSliver), matching: find.byIcon(Icons.downloading_rounded)),
      findsOneWidget,
    );
  });

  testWidgets('another device of the account can be chosen from the phone, which then shows what plays there', (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'android');
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hub = FakeRemoteHub();
    final vm = (await tester.runAsync(() async {
      final vm = await createWithServer();
      final session = await signedInSession(vm.library);
      final remote = RemoteClient(session, connector: hub.connect);
      final withRemote = createMainViewModel(vm.library, null, session, remote);
      remote.configure(id: 'phone', name: '', kind: DeviceKind.phone, enabled: true);
      await until(() => remote.isConnected);
      return withRemote;
    }))!;
    await tester.pumpWidget(WiretuneApp(vm: vm));
    await settle(tester);
    // Online, but nobody else is: the button is there, and its menu says what to do.
    await tester.tap(find.byTooltip(Localizer.get('TipDevices')));
    await settle(tester);
    expect(find.textContaining(Localizer.get('DevicesNone')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await settle(tester);

    await tester.runAsync(() async {
      hub.devices([('desk', 'Desk', DeviceKind.desktop)]);
      hub.state('desk', RemotePlayback(track: vm.library.tracks.first, playing: true, queue: ['1'], queueIndex: 0));
      await pumpEventQueue();
    });
    await settle(tester);
    await tester.tap(find.byTooltip(Localizer.get('TipDevices')));
    await settle(tester);
    // A phone's menu is a sheet, as its sort's is.
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text(Localizer.get('DevicesThisDevice')), findsOneWidget);
    expect(find.text('So What • Miles Davis'), findsOneWidget);
    await tester.tap(find.ancestor(of: find.text('Desk'), matching: find.byType(ListTile)));
    await settle(tester);

    expect(vm.player.isRemote, isTrue);
    expect(
      find.text(Localizer.format('PlayingOn', ['Desk'])),
      findsOneWidget,
    ); // in the mini player, in place of the artist
    // With the mini player there, the way to the devices is in the full-screen player, not in the page's header.
    final devices = find.byTooltip(Localizer.format('PlayingOn', ['Desk']));
    expect(find.descendant(of: find.byType(PageHeader), matching: devices), findsNothing);
    expect(find.text('So What'), findsWidgets);
    await tester.tap(find.byTooltip(Localizer.get('Pause')));
    await settle(tester);
    expect(hub.commandsTo('desk'), [
      {'action': 'toggle'},
    ]);
    vm.openNowPlaying();
    await settle(tester);
    expect(find.descendant(of: find.byType(NowPlayingPage), matching: devices), findsOneWidget);
    vm.dispose();
  });

  testWidgets("another device's volume is set from a phone's player and a tablet's bar, which leave their own alone", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'android');
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hub = FakeRemoteHub();
    final vm = (await tester.runAsync(() async {
      final vm = await createWithServer();
      final session = await signedInSession(vm.library);
      final remote = RemoteClient(session, connector: hub.connect);
      final withRemote = createMainViewModel(vm.library, null, session, remote);
      remote.configure(id: 'phone', name: '', kind: DeviceKind.phone, enabled: true);
      await until(() => remote.isConnected);
      hub.devices([('desk', 'Desk', DeviceKind.desktop)]);
      hub.state('desk', RemotePlayback(track: vm.library.tracks.first, volume: 80, queue: ['1'], queueIndex: 0));
      await pumpEventQueue();
      return withRemote;
    }))!;
    await tester.pumpWidget(WiretuneApp(vm: vm));
    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    await settle(tester);
    // Playing here: the phone's own buttons set its volume.
    expect(find.byType(VolumeControl), findsNothing);

    vm.player.selectDevice('desk');
    await settle(tester);
    // Between Queue and the menu, where the spectrum is while the phone plays.
    final page = find.byType(NowPlayingPage);
    final volume = tester.getRect(find.byType(VolumeControl));
    final queue = tester.getRect(find.descendant(of: page, matching: find.byTooltip(Localizer.get('Queue'))));
    final menu = tester.getRect(find.descendant(of: page, matching: find.byTooltip(Localizer.get('TipMore'))));
    expect((volume.left >= queue.right, volume.right <= menu.left), (true, true));
    expect(find.byType(SpectrumVisualizer), findsNothing);
    final slider = find.descendant(of: find.byType(VolumeControl), matching: find.byType(Slider));
    expect(tester.widget<Slider>(slider).value, 80);
    await tester.tap(slider); // its middle
    await settle(tester);
    final volumes = [
      for (final command in hub.commandsTo('desk'))
        if (command case {'action': 'volume', 'volume': final volume}) volume,
    ];
    expect(volumes, [moreOrLessEquals(50, epsilon: 1)]);

    vm.closeNowPlaying();
    tester.view.physicalSize = const Size(1280, 800);
    await settle(tester);
    expect(find.byType(WideLayout), findsOneWidget);
    expect(find.byType(VolumeControl), findsOneWidget);
    vm.player.selectDevice(null);
    await settle(tester);
    expect(find.byType(VolumeControl), findsNothing);
    vm.dispose();
  });

  testWidgets('signed in, the settings show the downloads and remote control', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    expect(find.text(Localizer.get('RemoteControl')), findsNothing); // signed out: nothing to control

    // An app keeps its view model for life: a signed-in one is another app.
    await tester.pumpWidget(const SizedBox());
    final session = (await tester.runAsync(() => signedInSession(vm.library)))!;
    final signedIn = createMainViewModel(vm.library, null, session)..navigateTo(AppSection.settings);
    await tester.pumpWidget(WiretuneApp(vm: signedIn));
    await settle(tester);
    expect(find.text(Localizer.get('Downloads')), findsOneWidget);
    expect(find.textContaining('No downloads yet'), findsOneWidget);
    expect(find.text(Localizer.get('RemoteControl')), findsOneWidget);
    final toggle = find.descendant(
      of: find.ancestor(of: find.text(Localizer.get('RemoteControl')), matching: find.byType(Row)).first,
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(toggle).value, isFalse, reason: 'the start-up turns it on; this test never started');
    await tester.ensureVisible(toggle);
    await settle(tester);
    await tester.tap(toggle);
    await settle(tester);
    expect(signedIn.isRemoteEnabled, isTrue);
    signedIn.dispose();
  });

  testWidgets("a phone's Settings cards fold, the account's open, and stay as left; a computer's are all open", (
    tester,
  ) async {
    var vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    final appearance = find.text(Localizer.get('SettingsAppearanceSection'));
    final theme = find.text(Localizer.get('ThemeAiry'));
    expect(find.text(Localizer.get('AccountAndConnection')), findsOneWidget);
    // Each title's chevron at its right end.
    Rect titleOf(Finder text) => tester.getRect(find.ancestor(of: text, matching: find.byType(CardTitle)));
    final chevron = find.descendant(
      of: find.ancestor(of: appearance, matching: find.byType(InkWell)).first,
      matching: find.byIcon(Icons.expand_more_rounded),
    );
    final chevronCircle = find.ancestor(of: chevron, matching: find.byType(AnimatedContainer)).first;
    expect(tester.getRect(chevronCircle).right, closeTo(titleOf(appearance).right, 1));
    expect(theme, findsNothing, reason: 'folded');

    // The server's cards, then this device's, each under its name; the hidden ones are the account's.
    double topOf(String text) => tester.getRect(find.text(Localizer.get(text).toUpperCase(), skipOffstage: false)).top;
    double cardTop(String title) => tester.getRect(find.text(Localizer.get(title), skipOffstage: false)).top;
    expect(topOf('SettingsServerGroup'), lessThan(cardTop('AccountAndConnection')));
    expect(cardTop('HiddenContent'), lessThan(topOf('SettingsDeviceGroup')));
    expect(topOf('SettingsDeviceGroup'), lessThan(cardTop('SettingsAppearanceSection')));

    // A finger on the title lights its chevron, not the whole row; anywhere on it folds the card open.
    await tester.ensureVisible(appearance);
    await settle(tester);
    Color? circle() => (tester.widget<AnimatedContainer>(chevronCircle).decoration as BoxDecoration?)?.color;
    expect(circle(), Colors.transparent);
    final finger = await tester.startGesture(tester.getCenter(appearance));
    await tester.pump(const Duration(milliseconds: 200));
    expect(circle(), isNot(Colors.transparent));
    expect(
      tester.widget<InkWell>(find.ancestor(of: appearance, matching: find.byType(InkWell)).first).highlightColor,
      Colors.transparent,
    );
    await finger.cancel();
    await settle(tester);
    await tester.ensureVisible(appearance);
    await settle(tester);
    await tester.tap(appearance);
    await settle(tester);
    expect(theme, findsOneWidget);

    // Left open: another section and back, and it is still open.
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    await tester.ensureVisible(appearance);
    await settle(tester);
    expect(theme, findsOneWidget);
    await tester.tap(appearance);
    await settle(tester);
    expect(theme, findsNothing, reason: 'folded again');

    vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    expect(find.text(Localizer.get('ThemeAiry'), skipOffstage: false), findsOneWidget, reason: 'every card open');
    // The account card's status badge at its title's right end.
    final badge = find.text(vm.serverSettings.serverStatusBadge);
    expect(
      tester.getRect(find.ancestor(of: badge, matching: find.byType(Container)).first).right,
      closeTo(titleOf(find.text(Localizer.get('AccountAndConnection'))).right, 1),
    );
  });

  testWidgets('the equalizer shows ten sliders and the presets once it is on, and fits a phone', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    // A phone's Settings cards are folded: the audio card opens with a tap on its title.
    final audio = find.text(Localizer.get('SettingsAudioSection'));
    await tester.ensureVisible(audio);
    await settle(tester);
    await tester.tap(audio);
    await settle(tester);
    final heading = find.text(Localizer.get('SettingsEqualizer'));
    await tester.ensureVisible(heading);
    await settle(tester);
    expect(find.byType(Slider), findsNothing, reason: 'off to begin with');

    final toggle = find.descendant(
      of: find.ancestor(of: heading, matching: find.byType(Row)).first,
      matching: find.byType(Switch),
    );
    await tester.tap(toggle);
    await settle(tester);
    expect(vm.isEqualizerOn, isTrue);
    expect(find.byType(Slider), findsNWidgets(10));
    expect(tester.takeException(), isNull, reason: 'ten columns fit the width');

    final bass = find.text(Localizer.get('EqualizerBass'));
    await tester.ensureVisible(bass);
    await settle(tester);
    await tester.tap(bass);
    await settle(tester);
    expect(vm.equalizer.gains, Equalizer.presets['bass']);
    expect(tester.widgetList<Slider>(find.byType(Slider)).first.value, 6);

    // A drag on a slider moves its band.
    final slider = find.byType(Slider).at(5);
    await tester.ensureVisible(slider);
    await settle(tester);
    final before = vm.equalizer.gains[5];
    await tester.drag(slider, const Offset(0, -40)); // up, on a slider turned a quarter
    await settle(tester);
    expect(vm.equalizer.gains[5], greaterThan(before));
  });

  testWidgets('Audio settings has the streaming quality, which a choice sets and bit-perfect locks', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    final saver = find.text(Localizer.get('StreamingDataSaver'));
    await tester.ensureVisible(saver);
    await settle(tester);
    expect(vm.streamingQuality, StreamingQuality.original);
    expect(find.text(Localizer.get('SettingsStreamingQuality')), findsOneWidget);

    await tester.tap(saver);
    await settle(tester);
    expect(vm.streamingQuality, StreamingQuality.dataSaver);

    final original = find.text(Localizer.get('StreamingOriginal'));
    expect(original, findsOneWidget);
    await tester.ensureVisible(original);
    await settle(tester);
    await tester.tap(original);
    await settle(tester);
    expect(vm.streamingQuality, StreamingQuality.original);
  });

  testWidgets("an Android phone's About card shares the log; a computer's has no such button", (tester) async {
    final calls = <MethodCall>[];
    Object? refusal;
    const channel = MethodChannel('wiretune/platform');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (refusal != null) throw PlatformException(code: 'failed', message: '$refusal');
      return null;
    });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
    );
    final share = find.text(Localizer.get('ShareLog'));

    var vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    expect(share, findsNothing);

    AppPlatform.forTesting(system: 'android');
    await tester.pumpWidget(const SizedBox());
    vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    // A phone's Settings cards fold: About opens with a tap on its title.
    final about = find.text(Localizer.get('SettingsAboutSection'));
    await tester.ensureVisible(about);
    await settle(tester);
    if (share.evaluate().isEmpty) {
      await tester.tap(about);
      await settle(tester);
    }
    await tester.ensureVisible(share);
    await settle(tester);
    await tester.tap(share);
    await settle(tester);
    expect([for (final c in calls.where((c) => c.method == 'shareLog')) c.arguments], [WiretuneLog.logPath]);

    refusal = 'No activity found';
    await tester.tap(share);
    await settle(tester);
    expect(find.textContaining("The log can't be shared: No activity found"), findsOneWidget);
  });

  testWidgets("Settings say when the server is older than the player, and when it can't convert", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    await tester.pumpWidget(const SizedBox());
    Future<void> showSettingsOf(ServerInfo? info) async {
      final session = (await tester.runAsync(
        () => signedInSession(
          vm.library,
          respond: (request) => request.url.path != '/api/server'
              ? null
              : (info == null ? http.Response('', 404) : http.Response(jsonEncode(info.toJson()), 200)),
        ),
      ))!;
      final signedIn = createMainViewModel(vm.library, null, session)..navigateTo(AppSection.settings);
      addTearDown(signedIn.dispose);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(WiretuneApp(vm: signedIn));
      await settle(tester);
    }

    await showSettingsOf(ServerInfo(UpdateCheck.currentVersion));
    expect(find.text(Localizer.get('ErrorUnknownRoute')), findsNothing);
    expect(find.text(Localizer.get('StreamingNoConversion')), findsNothing);

    // The first release has no such route; a server without ffmpeg says so.
    await showSettingsOf(null);
    expect(find.text(Localizer.get('ErrorUnknownRoute')), findsOneWidget);
    await showSettingsOf(ServerInfo(UpdateCheck.currentVersion, converts: false));
    expect(find.text(Localizer.get('ErrorUnknownRoute')), findsNothing);
    expect(find.text(Localizer.get('StreamingNoConversion')), findsOneWidget);
  });

  testWidgets('the password dialog starts in its first field; Enter goes on to the second, and there saves', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    await tester.pumpWidget(const SizedBox());
    final session = (await tester.runAsync(() => signedInSession(vm.library)))!;
    final signedIn = createMainViewModel(vm.library, null, session)..navigateTo(AppSection.settings);
    await tester.pumpWidget(WiretuneApp(vm: signedIn));
    await settle(tester);
    final open = find.text(Localizer.get('ChangePassword'));
    await tester.ensureVisible(open);
    await settle(tester);
    await tester.tap(open);
    await settle(tester);

    // Typed where the caret is, with no tap first.
    tester.testTextInput.enterText('first-password');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await settle(tester);
    tester.testTextInput.enterText('other-password');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
    expect(find.text(Localizer.get('PasswordsDontMatch')), findsOneWidget, reason: 'saving checked what was typed');
    signedIn.dispose();
  });

  testWidgets('a sortable column takes a click anywhere it lights up, not just on the letters', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));

    // The padding beside a column's name.
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final arrows = find.byWidgetPredicate(
      (w) => w is Icon && (w.icon == Icons.north_rounded || w.icon == Icons.south_rounded),
    );
    final artist = tester.getRect(find.text(Localizer.get('ColArtist')).first);
    final before = tester.widgetList<Icon>(arrows).map((i) => i.icon).toList();
    await tester.tapAt(Offset(artist.left - 6, artist.center.dy));
    await settle(tester);
    final artistArrow = find.descendant(
      of: find.ancestor(of: find.text(Localizer.get('ColArtist')).first, matching: find.byType(Row)).first,
      matching: arrows,
    );
    expect(artistArrow, findsOneWidget, reason: 'sorted by artist now (before: $before)');
  });

  testWidgets('a column header and the sort buttons are one setting, kept from the wide layout to the phone', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);

    await tester.tap(find.text(Localizer.get('ColArtist')).first);
    await settle(tester);
    expect(vm.tracks.sortField, TrackSortField.artist);
    expect(find.text(Localizer.get('SortBy')), findsNothing); // the headers are the wide table's sort buttons

    tester.view.physicalSize = const Size(400, 860);
    await settle(tester);
    expect(find.byType(PhoneLayout), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is SortLabel && w.label == '${Localizer.get('SortArtist')} ↑'),
      findsOneWidget,
    ); // the phone's button, with the direction
    expect([for (final t in vm.tracks.tracks) t.artist], ['Daft Punk', 'Miles Davis', 'Miles Davis']);
  });

  testWidgets('the keyboard and a remote reach what the mouse clicks: the queue cover, a column header', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    Future<void> press(Finder target) async {
      final pressable = find.ancestor(of: target, matching: find.byType(Pressable)).first;
      Focus.of(
        tester.element(find.descendant(of: pressable, matching: find.byType(GestureDetector)).first),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await settle(tester);
    }

    await press(find.text(Localizer.get('ColAlbum')).first);
    expect(vm.tracks.sortField, TrackSortField.album);

    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    final cover = find.descendant(
      of: find.byTooltip(Localizer.get('TipQueueToggle')),
      matching: find.byType(CoverImage),
    );
    await press(cover);
    expect(vm.player.isQueueOpen, isTrue);
  });

  testWidgets("an artist's albums and tracks are counted alike on its tile, its phone row and its page", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final albums = Localizer.format('AlbumCount', [1]);
    final tracks = Localizer.format('TrackCount', [2]);
    vm.navigateTo(AppSection.artists);
    await settle(tester);
    expect(find.text('$albums  •  $tracks'), findsOneWidget); // Miles Davis's tile

    vm.openArtist(vm.library.artists.firstWhere((a) => a.name == 'Miles Davis'));
    await settle(tester);
    final header = find.byType(DetailHeader);
    expect(find.descendant(of: header, matching: find.text(albums)), findsOneWidget);
    expect(find.descendant(of: header, matching: find.text(tracks)), findsOneWidget);

    vm.artists.closeArtistDetail();
    tester.view.physicalSize = const Size(400, 860);
    await settle(tester);
    expect(find.text('$albums  •  $tracks'), findsOneWidget);
  });

  testWidgets("a playlist's header has the queue's two; an automatic one's, with nothing left for a menu, no ⋮", (
    tester,
  ) async {
    for (final size in const [Size(400, 860), Size(1400, 900)]) {
      final vm = await pumpApp(tester, size);
      await tester.runAsync(() async {
        vm.library.recordPlay('1');
        vm.library.createPlaylist('Mix');
      });
      for (final playlist in [
        vm.playlists.allPlaylists.firstWhere((p) => p.name == 'Mix'),
        vm.playlists.allPlaylists.firstWhere((p) => p.isAutomatic),
      ]) {
        vm.openPlaylist(playlist);
        await settle(tester);
        final header = find.byType(DetailHeader);
        for (final key in ['PlayNext', 'AddToQueue']) {
          expect(find.descendant(of: header, matching: find.byTooltip(Localizer.get(key))), findsOneWidget);
        }
        // A phone's delete is in the top bar's ⋮, a wide one's a button of its own.
        final deletes = size.width < 720
            ? (tester.widget<PinnedTitleBar>(find.byType(PinnedTitleBar)).menu == null ? 0 : 1)
            : find
                  .descendant(of: header, matching: find.byTooltip(Localizer.get('PlaylistDeleteAction')))
                  .evaluate()
                  .length;
        expect(deletes, playlist.isAutomatic ? 0 : 1, reason: '$size ${playlist.name}');
        expect(find.descendant(of: header, matching: find.byTooltip(Localizer.get('TipMore'))), findsNothing);
        vm.playlists.closePlaylistDetail();
        await settle(tester);
      }
    }
  });

  testWidgets("a playlist sorts by its headers on a wide screen and not on a phone; delete is its header's button", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final mix = (await tester.runAsync(() async {
      final created = vm.library.createPlaylist('Mix');
      for (final id in ['3', '1']) {
        vm.library.addTracksToPlaylist(created.id, [id]);
      }
      return created;
    }))!;
    vm.navigateTo(AppSection.playlists);
    await settle(tester);
    expect(find.text(Localizer.get('SortBy')), findsOneWidget); // the playlists page's sort buttons
    vm.playlists.openPlaylist(vm.library.getPlaylist(mix.id));
    await settle(tester);

    final more = find.descendant(of: find.byType(DetailHeader), matching: find.byTooltip(Localizer.get('TipMore')));
    expect(more, findsNothing);
    // Asked first.
    await tester.tap(
      find.descendant(of: find.byType(DetailHeader), matching: find.byTooltip(Localizer.get('PlaylistDeleteAction'))),
    );
    await settle(tester);
    expect(find.text(Localizer.format('PlaylistDeleteConfirm', ['Mix'])), findsOneWidget);
    await tester.tap(find.text(Localizer.get('Cancel')));
    await settle(tester);
    expect(find.text(Localizer.get('SortBy')), findsNothing);
    await tester.tap(find.text(Localizer.get('ColTitle')).first);
    await settle(tester);
    expect([for (final t in vm.playlists.selectedPlaylistTracks) t.title], ['Opening', 'So What']);

    tester.view.physicalSize = const Size(400, 860);
    await settle(tester);
    expect(find.text(Localizer.get('SortBy')), findsNothing);
    expect(find.byType(SortLabel), findsNothing);

    // The phone's play and shuffle are icons alone; the menu is the top bar's, with delete in it.
    expect(find.text(Localizer.get('Play')), findsNothing);
    expect(find.text(Localizer.get('Shuffle')), findsNothing);
    expect(more, findsNothing);
    await tester.tap(find.byTooltip(Localizer.get('TipMore')).last);
    await settle(tester);
    expect(find.text(Localizer.get('PlaylistDeleteAction')), findsOneWidget);
  });

  testWidgets("a playlist's tracks move by their handle or the menu, while it shows its own order", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final mix = (await tester.runAsync(() async {
      final created = vm.library.createPlaylist('Mix');
      vm.library.addTracksToPlaylist(created.id, ['1', '2', '3']);
      return created;
    }))!;
    vm.navigateTo(AppSection.playlists);
    vm.playlists.openPlaylist(vm.library.getPlaylist(mix.id));
    await settle(tester);
    List<String> order() => [for (final t in vm.library.getPlaylistTracks(vm.library.getPlaylist(mix.id)!)) t.id];

    final handles = find.byIcon(Icons.drag_indicator_rounded);
    expect(handles, findsNWidgets(3));
    final drag = await tester.startGesture(tester.getCenter(handles.at(2)));
    for (var i = 0; i < 12; i++) {
      await drag.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await drag.up();
    await settle(tester);
    expect(order(), ['3', '1', '2']);

    final row = find.ancestor(of: find.text('So What'), matching: find.byType(InkWell)).first;
    await tester.tap(find.descendant(of: row, matching: find.byIcon(Icons.more_vert_rounded)));
    await settle(tester);
    await tester.tap(find.text(Localizer.get('MoveUp')));
    await settle(tester);
    expect(order(), ['1', '3', '2']);

    // Sorted by a column, the playlist's order isn't what shows: nothing moves.
    await tester.tap(find.text(Localizer.get('ColTitle')).first);
    await settle(tester);
    expect(handles, findsNothing);
  });

  testWidgets("a computer's player buttons name their keys in their tooltips; a tablet's don't", (tester) async {
    for (final (system, keys) in [('windows', ' (Ctrl+→)'), ('macos', ' (⌘→)'), ('android', '')]) {
      AppPlatform.forTesting(system: system);
      await tester.pumpWidget(const SizedBox()); // the last one's buttons are built anew, for this platform
      final vm = await pumpApp(tester, const Size(1400, 900));
      vm.player.playQueue(vm.library.tracks);
      await settle(tester);
      expect(find.byTooltip('${Localizer.get('TipNext')}$keys'), findsWidgets, reason: system);
    }
  });

  testWidgets("in a playlist, what takes a track away comes last in its menu", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final mix = (await tester.runAsync(() async {
      final created = vm.library.createPlaylist('Mix');
      vm.library.addTracksToPlaylist(created.id, ['1']);
      return created;
    }))!;
    vm.navigateTo(AppSection.playlists);
    vm.playlists.openPlaylist(vm.library.getPlaylist(mix.id));
    await settle(tester);
    final row = find.ancestor(of: find.text('So What'), matching: find.byType(InkWell)).first;
    await tester.tap(find.descendant(of: row, matching: find.byIcon(Icons.more_vert_rounded)));
    await settle(tester);

    double top(String key) => tester.getTopLeft(find.text(Localizer.get(key)).last).dy;
    expect(top('AddToPlaylist'), lessThan(top('GoToArtist')));
    expect(top('GoToArtist'), lessThan(top('RemoveFromPlaylist')));
    expect(top('RemoveFromPlaylist'), lessThan(top('HideTrack')));
    expect(find.byType(PopupMenuDivider), findsNothing);
  });

  testWidgets("a phone's play and shuffle are round buttons without words, on one line with the sort, Play last", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final header = find.byType(PageHeader);
    final play = find.descendant(of: header, matching: find.byType(FilledButton));
    final shuffle = find.descendant(of: header, matching: find.byType(ShuffleSwitch));
    expect(play, findsOneWidget);
    expect(shuffle, findsOneWidget);
    expect(tester.getRect(shuffle).right, lessThan(tester.getRect(play).left));
    expect(tester.getRect(play).right, moreOrLessEquals(400 - 16, epsilon: 1), reason: 'the edges are 16 px');
    expect(tester.getSize(play), const Size.square(PhoneChrome.playSize));
    expect(tester.widget<ButtonStyleButton>(play).style?.shape?.resolve({}), isA<CircleBorder>());
    expect(tester.getSize(shuffle), const Size.square(PhoneChrome.controlHeight));
    expect(find.descendant(of: play, matching: find.byType(Text)), findsNothing);
    expect(find.byTooltip(Localizer.get('Play')), findsWidgets);
    final sort = tester.getCenter(find.byWidgetPredicate((w) => w is SortLabel && w.label == 'ABC ↑'));
    expect(sort.dy, moreOrLessEquals(tester.getCenter(play).dy, epsilon: 1));
  });

  testWidgets(
    "a list's Play pauses and resumes it while the queue is that list, and plays it once the queue is another",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860), () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 1),
          TestSupport.makeTrack('2', 'Blue in Green', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 2),
          TestSupport.makeTrack('3', 'Opening', artist: 'Daft Punk', album: 'Random Access Memories'),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      final player = vm.player;
      vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
      await settle(tester);
      final header = find.byType(DetailHeader);
      final play = find.descendant(of: header, matching: find.byType(FilledButton));
      Finder says(String key) => find.descendant(of: header, matching: find.byTooltip(Localizer.get(key)));
      expect(says('Play'), findsOneWidget);
      // Shuffle and Play at the right, Play over the ⋮ of the rows; the menu is the top bar's.
      expect(find.descendant(of: header, matching: find.byTooltip(Localizer.get('TipMore'))), findsNothing);
      final rowMenu = find.descendant(of: find.byType(TrackSliver), matching: find.byTooltip(Localizer.get('TipMore')));
      expect(tester.getCenter(play).dx, moreOrLessEquals(tester.getCenter(rowMenu.first).dx, epsilon: 0.5));
      expect(tester.getSize(play), const Size.square(PhoneChrome.playSize));

      await tester.tap(play);
      await settle(tester);
      expect((player.isPlaying, player.currentTrack?.title), (true, 'So What'));
      expect(says('Pause'), findsOneWidget);
      await tester.tap(play);
      await settle(tester);
      expect((player.isPlaying, player.currentTrack?.title), (false, 'So What'));
      expect(says('Play'), findsOneWidget);
      await tester.tap(play);
      await settle(tester);
      expect((player.isPlaying, player.currentTrack?.title), (true, 'So What'));
      player.nextTrack(); // the album's next track: the queue is still the album
      await settle(tester);
      expect(says('Pause'), findsOneWidget);
      await tester.tap(play);
      await settle(tester);
      expect((player.isPlaying, player.currentTrack?.title), (false, 'Blue in Green'), reason: 'paused, not restarted');

      player.playQueue(vm.library.tracks.where((t) => t.album == 'Random Access Memories'));
      await settle(tester);
      expect(says('Play'), findsOneWidget);
      await tester.tap(play);
      await settle(tester);
      expect((player.isPlaying, player.currentTrack?.title), (true, 'So What'));
    },
  );

  testWidgets("a phone's track lists sort by bitrate too, from their sort menu", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    Finder sortLabel(String label) => find.byWidgetPredicate((w) => w is SortLabel && w.label == label);
    await tester.tap(sortLabel('ABC ↑'));
    await settle(tester);
    await tester.tap(find.text(Localizer.get('SortBitrate')));
    await settle(tester);
    expect(vm.tracks.sortField, TrackSortField.bitrate);
    expect(sortLabel('${Localizer.get('SortBitrate')} ↓'), findsOneWidget);
    // The arrow turns round with the order, as the same arrow.
    final arrow = find.descendant(
      of: sortLabel('${Localizer.get('SortBitrate')} ↓'),
      matching: find.byType(AnimatedRotation),
    );
    expect(tester.widget<AnimatedRotation>(arrow).turns, 0.5);
  });

  testWidgets("a wide track table has a BPM column before the quality, which sorts the slowest first", (tester) async {
    final vm = await pumpApp(tester, const Size(1700, 900), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'House')..bpm = 124,
        TestSupport.makeTrack('2', 'Untagged'),
        TestSupport.makeTrack('3', 'Ballad')..bpm = 72,
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final header = tester.getRect(find.text('BPM'));
    expect(header.right, lessThan(tester.getRect(find.text(Localizer.get('ColQuality'))).left));
    // Each row's BPM under the header, a dash for a track without one.
    for (final bpm in ['124', '72']) {
      expect(tester.getRect(find.text(bpm)).left, moreOrLessEquals(header.left, epsilon: 0.5));
    }
    final dashes = find.text('—');
    final underHeader = [
      for (var i = 0; i < dashes.evaluate().length; i++)
        if ((tester.getRect(dashes.at(i)).left - header.left).abs() < 0.5) tester.getRect(dashes.at(i)).center.dy,
    ];
    // Rows are 52 px apart: the dash is in the untagged track's.
    expect(underHeader, [moreOrLessEquals(tester.getRect(find.text('Untagged')).center.dy, epsilon: 20)]);

    await tester.tap(find.text('BPM'));
    await settle(tester);
    expect(vm.tracks.sortField, TrackSortField.bpm);
    double top(String title) => tester.getRect(find.text(title)).top;
    expect(top('Ballad') < top('House') && top('House') < top('Untagged'), isTrue);
  });

  testWidgets("a list's shuffle is the player's switch: Play starts at the first track while it is off", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        for (var i = 1; i <= 12; i++) TestSupport.makeTrack('$i', 'Take $i', album: 'Kind of Blue', trackNumber: i),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    final player = vm.player;
    vm.openAlbum(vm.library.albums.single);
    await settle(tester);
    final header = find.byType(DetailHeader);
    final shuffle = find.descendant(of: header, matching: find.byType(ShuffleSwitch));
    final play = find.descendant(of: header, matching: find.byType(FilledButton));
    // An icon alone, without a button's frame; a dot under it while on.
    expect(find.descendant(of: shuffle, matching: find.byType(OutlinedButton)), findsNothing);
    Finder dot() => find.descendant(
      of: shuffle,
      matching: find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is BoxDecoration &&
            (w.decoration! as BoxDecoration).shape == BoxShape.circle,
      ),
    );
    expect(dot(), findsNothing);

    await tester.tap(play);
    await settle(tester);
    expect((player.isShuffle, player.currentTrack?.title), (false, 'Take 1'));
    expect(player.queueTracks.map((t) => t.title), [for (var i = 1; i <= 12; i++) 'Take $i']);

    await tester.tap(shuffle);
    await settle(tester);
    expect(player.isShuffle, isTrue);
    expect(dot(), findsOneWidget);
    expect(
      tester.widget<Icon>(find.descendant(of: shuffle, matching: find.byType(Icon))).color,
      tester.element(shuffle).colors.accent,
    );
    expect(find.descendant(of: header, matching: find.byTooltip(Localizer.get('TipShuffleOff'))), findsOneWidget);

    await tester.tap(shuffle);
    await settle(tester);
    expect((player.isShuffle, dot().evaluate().isEmpty), (false, true));

    // The desktop's is the same switch, beside its Play.
    tester.view.physicalSize = const Size(1400, 900);
    await settle(tester);
    expect(find.descendant(of: shuffle, matching: find.byType(OutlinedButton)), findsNothing);
    expect(find.descendant(of: header, matching: find.text(Localizer.get('Shuffle'))), findsNothing);
    await tester.tap(shuffle);
    await settle(tester);
    expect((player.isShuffle, dot().evaluate().length), (true, 1));
    expect(tester.getRect(shuffle).left, greaterThan(tester.getRect(play).right), reason: 'Play first');
  });

  testWidgets("the best match's Play pauses and resumes what it played, as a tile's does", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 1),
        TestSupport.makeTrack('2', 'Blue in Green', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 2),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.searchQuery = 'Kind of Blue';
    await settle(tester);
    final best = find.byWidgetPredicate((w) => w is TilePlayButton && w.size == 48);
    Finder says(String key) => find.descendant(of: best, matching: find.byTooltip(Localizer.get(key)));
    expect(says('Play'), findsOneWidget);
    await tester.tap(best);
    await settle(tester);
    expect(vm.player.isPlaying, isTrue);
    expect(says('Pause'), findsOneWidget);
    await tester.tap(best);
    await settle(tester);
    expect((vm.player.isPlaying, vm.player.currentTrack?.title), (false, 'So What'));
    expect(says('Play'), findsOneWidget);
  });

  // Sixty takes on one album: a phone page long enough to scroll its header away.
  Future<MainViewModel> pumpLongAlbum(WidgetTester tester) => pumpApp(tester, const Size(400, 860), () async {
    final library = createLibrary([
      for (var i = 1; i <= 60; i++)
        TestSupport.makeTrack('$i', 'Take $i', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: i),
    ]);
    library.initialize();
    return createMainViewModel(library);
  });
  double shownIn(WidgetTester tester, Finder text) =>
      tester.widget<Opacity>(find.ancestor(of: text, matching: find.byType(Opacity)).first).opacity;

  testWidgets("a phone album's top bar keeps its buttons at hand, and takes the album's name over with the scroll", (
    tester,
  ) async {
    final vm = await pumpLongAlbum(tester);
    ScrollPosition scroll() => tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    double shown(Finder text) => shownIn(tester, text);

    vm.openAlbum(vm.library.albums.single);
    await settle(tester);
    final bar = find.byType(PinnedTitleBar);
    Finder inBar(Finder finder) => find.descendant(of: bar, matching: finder);
    final headerName = find.descendant(of: find.byType(DetailHeader), matching: find.text('Kind of Blue'));
    final barName = find.descendant(of: find.byType(OverflowBox), matching: find.text('Kind of Blue'));
    // The way back, the search and the album's ⋮ are there from the start, once each; the header leaves them to it.
    expect(shown(headerName), 1);
    expect(barName, findsNothing);
    expect(find.byTooltip(Localizer.get('Back')), findsOneWidget);
    expect(find.byTooltip(Localizer.get('Search')), findsOneWidget);
    final more = find.descendant(of: find.byType(DetailHeader), matching: find.byTooltip(Localizer.get('TipMore')));
    expect(more, findsNothing, reason: "the header's ⋮ is the bar's");
    expect(find.byType(ListPlayButton), findsOneWidget, reason: "the header's alone");

    // The bar takes the name over as it reaches the shade (which would darken it in the page), right where it is; it
    // goes on up with the page to the bar's middle, and shrinks there into the bar's title beside the way back.
    final nameRect = tester.getRect(headerName);
    final shadeBottom = PinnedTitleBar.height + 40;
    final entered = nameRect.top - shadeBottom;
    scroll().jumpTo(entered - 4);
    await settle(tester);
    expect((shown(headerName), barName.evaluate().isEmpty), (1, true));
    scroll().jumpTo(entered + 10);
    await settle(tester);
    expect(shown(headerName), 0);
    expect(tester.getRect(barName), nameRect.shift(Offset(0, -(entered + 10))), reason: 'where it was, unshrunk');
    final reached = nameRect.center.dy - PinnedTitleBar.height / 2;
    scroll().jumpTo(reached);
    await settle(tester);
    expect(tester.getRect(barName).center.dy, moreOrLessEquals(PinnedTitleBar.height / 2, epsilon: 0.5));
    expect(tester.getRect(barName).height, moreOrLessEquals(nameRect.height, epsilon: 0.5));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await settle(tester);
    expect(
      tester.getRect(barName).height,
      moreOrLessEquals(nameRect.height * FontSizes.title / FontSizes.display, epsilon: 0.5),
    );
    expect(tester.getRect(barName).left, moreOrLessEquals(4 + PinnedTitleBar.buttonSize, epsilon: 0.5));
    expect(tester.getCenter(barName).dy, moreOrLessEquals(PinnedTitleBar.height / 2, epsilon: 0.5));
    // Scrolled far down, the album's menu is still at hand (the bar's ⋮ is over the rows', the last).
    await tester.tap(find.byTooltip(Localizer.get('TipMore')).last);
    await settle(tester);
    expect(find.text(Localizer.get('HideAlbum')), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);
    await tester.tap(inBar(find.byTooltip(Localizer.get('Back'))));
    await settle(tester);
    expect(vm.albums.isAlbumDetailOpen, isFalse);
  });

  testWidgets("a phone list page's title is its top bar's, shrinks into it with the scroll, and stays so on return", (
    tester,
  ) async {
    final vm = await pumpLongAlbum(tester);
    ScrollPosition scroll() => tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    double shown(Finder text) => shownIn(tester, text);
    Finder inBar(Finder finder) => find.descendant(of: find.byType(PinnedTitleBar), matching: finder);

    // The big title is the bar's from the start, where the header had it, and shrinks into it with the scroll; no way
    // back, and the header's devices, search and account buttons are the bar's.
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final tracks = Localizer.get('NavTracks');
    final shrinking = find.descendant(of: find.byType(OverflowBox), matching: find.text(tracks));
    final headerTitle = find.descendant(of: find.byType(PageHeader), matching: find.text(tracks));
    double size() => tester.getRect(shrinking).height; // as drawn, scaled
    expect(tester.getRect(shrinking), tester.getRect(headerTitle), reason: 'in the place of the header’s');
    expect(shown(headerTitle), 0);
    final full = size();
    expect(find.byTooltip(Localizer.get('Search')), findsOneWidget);
    expect(find.byTooltip(Localizer.get('NavSettings')), findsOneWidget);
    scroll().jumpTo(28);
    await settle(tester);
    expect(size(), inExclusiveRange(full * FontSizes.title / FontSizes.phonePage, full));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await settle(tester);
    expect(size(), moreOrLessEquals(full * FontSizes.title / FontSizes.phonePage, epsilon: 0.5));
    expect(tester.getCenter(shrinking).dy, moreOrLessEquals(PinnedTitleBar.height / 2, epsilon: 0.5));
    expect(inBar(find.byTooltip(Localizer.get('Back'))), findsNothing);
    await tester.tap(find.byTooltip(Localizer.get('Search')));
    await settle(tester);
    expect(vm.isSearchOpen, isTrue, reason: 'search, however far the page is scrolled');
    vm.closeSearch();
    await settle(tester);

    // Far down, where the header is no longer built, and back to the page, which keeps its place: the bar too.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
    await settle(tester);
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    expect(find.text('Take 2'), findsNothing, reason: 'still scrolled');
    expect(size(), moreOrLessEquals(full * FontSizes.title / FontSizes.phonePage, epsilon: 0.5));
    expect(tester.getCenter(shrinking).dy, moreOrLessEquals(PinnedTitleBar.height / 2, epsilon: 0.5));
  });

  testWidgets("a phone page back at its place has the bar's shade and title from its first frame, a new one none", (
    tester,
  ) async {
    final vm = await pumpLongAlbum(tester);
    final tracks = Localizer.get('NavTracks');
    final shrinking = find.descendant(of: find.byType(OverflowBox), matching: find.text(tracks));
    // The bar's shade: a gradient under an Opacity.
    double shade() => tester
        .widget<Opacity>(
          find.descendant(
            of: find.byType(PinnedTitleBar),
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Opacity &&
                  w.child is Container &&
                  ((w.child! as Container).decoration as BoxDecoration?)?.gradient is LinearGradient,
            ),
          ),
        )
        .opacity;

    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1200));
    await settle(tester);
    expect(shade(), 1);
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    vm.navigateTo(AppSection.tracks);
    await tester.pump();
    expect(shade(), 1, reason: 'the first frame back');
    expect(tester.getCenter(shrinking).dy, moreOrLessEquals(PinnedTitleBar.height / 2, epsilon: 0.5));
    await settle(tester);

    // An album opened anew starts at its top: no shade there, from its first frame either.
    vm.openAlbum(vm.library.albums.first);
    await tester.pump();
    expect(shade(), 0, reason: 'a new page');
  });

  testWidgets("a phone playlist's name, which renames it, fades as it reaches the top bar rather than shrinking", (
    tester,
  ) async {
    final vm = await pumpLongAlbum(tester);
    double shown(Finder text) => shownIn(tester, text);

    // The bar's own name comes up after.
    vm.navigateTo(AppSection.playlists);
    await settle(tester);
    vm.playlists.createPlaylist('Mix', vm.library.tracks.take(30).toList());
    await settle(tester);
    final risen = find.byWidgetPredicate((w) => w is Text && w.data == 'Mix' && w.style?.fontSize == FontSizes.title);
    expect(shown(risen), 0);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await settle(tester);
    expect(shown(risen), 1);
  });

  testWidgets("a phone page keeps its place across the tabs, and its tab chosen again takes it to the top", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        for (var i = 1; i <= 40; i++)
          TestSupport.makeTrack('$i', 'Song $i', artist: 'Artist ${'$i'.padLeft(2, '0')}', album: 'Album $i'),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.navigateTo(AppSection.artists);
    await settle(tester);
    double offset() => tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await settle(tester);
    final scrolled = offset();
    expect(scrolled, greaterThan(500));

    final artistsTab = find.text(Localizer.get('NavArtists')).last;
    await tester.tap(find.text(Localizer.get('NavAlbums')).last);
    await settle(tester);
    await tester.tap(artistsTab);
    await settle(tester);
    expect(offset(), scrolled, reason: 'where it was');

    await tester.tap(artistsTab);
    await settle(tester);
    expect(offset(), 0);

    // From an artist's page the tab leads back to the list, where it was.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -900));
    await settle(tester);
    final again = offset();
    vm.openArtist(vm.library.artists.last);
    await settle(tester);
    await tester.tap(artistsTab);
    await settle(tester);
    expect((vm.artists.isArtistDetailOpen, offset()), (false, again));
  });

  testWidgets("the player's BPM, quality and bitrate sit midway between the cover, at its full size, and the title", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        Track(
          id: '1',
          title: 'So What',
          album: 'Kind of Blue',
          filePath: '/music/1.flac',
          format: const AudioFormat(
            codec: 'FLAC',
            sampleRate: 44100,
            bitsPerSample: 16,
            bitrateKbps: 912,
            isLossless: true,
          ),
        )..bpm = 136,
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    await settle(tester);
    final page = find.byType(NowPlayingPage);
    for (final playing in [true, false]) {
      if (!playing) await vm.player.pause();
      await tester.pump(const Duration(seconds: 1));
      expect(vm.player.isPlaying, playing);
      final cover = tester.getRect(
        find
            .ancestor(
              of: find.descendant(of: page, matching: find.byType(CoverImage)),
              matching: find.byType(AnimatedScale),
            )
            .first,
      ); // unscaled
      final bpm = tester.getCenter(find.text('136 BPM'));
      // Under the cover, not on it: the cover is all picture.
      final quality = tester.getCenter(find.text('FLAC 16bit/44.1kHz'));
      final bitrate = tester.getCenter(find.text(Localizer.format('BitrateKbps', [912])));
      final title = tester.getRect(find.descendant(of: page, matching: find.text('So What')));
      expect(bpm.dy, moreOrLessEquals((cover.bottom + title.top) / 2, epsilon: 0.5), reason: 'playing: $playing');
      expect(quality.dy, moreOrLessEquals(bpm.dy, epsilon: 0.5), reason: 'beside it');
      expect(bitrate.dy, moreOrLessEquals(bpm.dy, epsilon: 0.5), reason: 'beside it');
      expect((quality.dx > bpm.dx, bitrate.dx > quality.dx), (true, true));
    }
  });

  testWidgets("a computer's player bar has the quality's tag alone on its right, the bitrate and BPM in its tooltip", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'windows');
    final vm = await pumpApp(tester, const Size(1920, 1000), () async {
      final library = createLibrary([
        Track(
          id: '1',
          title: 'So What',
          album: 'Kind of Blue',
          filePath: '/music/1.flac',
          format: const AudioFormat(bitrateKbps: 912, isLossless: true),
        )..bpm = 136,
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);

    // The quality's tag between the seek bar and the buttons; the bitrate and the BPM only in its tooltip, not beside it
    // nor by the title.
    final bar = find.ancestor(of: find.byType(VolumeButton), matching: find.byType(Row)).first;
    final tag = find.descendant(of: bar, matching: find.byType(QualityTag));
    expect(tester.widget<QualityTag>(tag).spec, 'FLAC 16bit/44.1kHz');
    expect(find.descendant(of: bar, matching: find.text(Localizer.format('BitrateKbps', [912]))), findsNothing);
    expect(find.text('136 BPM'), findsNothing);
    final rect = tester.getRect(tag);
    expect(rect.left, greaterThan(tester.getRect(find.byType(SeekBar)).right));
    expect(rect.right, lessThan(tester.getRect(find.byType(VolumeButton)).left));
    expect(
      tester.widget<Tooltip>(find.descendant(of: tag, matching: find.byType(Tooltip))).message,
      '${Localizer.format('BitrateKbps', [912])} · 136 BPM\n${QualityTier.silver.hint}',
    );
  });

  testWidgets("the player bar's track comes as near the middle as the spectrum does on the other side", (tester) async {
    const longAlbum = 'Random Access Memories (10th Anniversary Edition) [Deluxe Remastered Collector Box Set]';
    final vm = await pumpApp(tester, const Size(1920, 1000), () async {
      final library = createLibrary([
        TestSupport.makeTrack(
          '1',
          "Doin' It Right (feat. Panda Bear) [Extended Remastered Version]",
          artist: 'Daft Punk, Panda Bear, Julian Casablancas, Todd Edwards',
          album: longAlbum,
        ),
        TestSupport.makeTrack('2', 'Get Lucky', artist: 'Daft Punk', album: longAlbum),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    final player = vm.player;
    Track named(String title) => vm.library.tracks.firstWhere((track) => track.title == title);
    player.playQueue([named("Doin' It Right (feat. Panda Bear) [Extended Remastered Version]")]);
    await settle(tester);
    Rect rectOf(String text) => tester.getRect(find.text(text).last);
    final seekBar = tester.getRect(find.byType(SeekBar));
    final spectrum = tester.getRect(find.byType(SpectrumVisualizer));
    void expectAtMost() {
      final heart = tester.getRect(find.byType(FavoriteCurrentButton).last);
      final menu = tester.getRect(find.byType(TrackMenu).last);
      expect(seekBar.left - menu.right, moreOrLessEquals(spectrum.left - seekBar.right));
      expect(
        rectOf(longAlbum).right,
        moreOrLessEquals(heart.left - 8),
        reason: 'the line under the title up to the heart',
      );
    }

    // A long title and a long line under it: both as far as the heart, which comes as near as the spectrum does.
    final title = rectOf(player.nowPlayingTitle);
    expect(title.width, greaterThan(320), reason: 'a long title has more than the 320 px it once had');
    expectAtMost();
    expect(rectOf(longAlbum).right, moreOrLessEquals(title.right));

    // A short title over a long line: the line still reaches as far, the short artist whole and the album the rest.
    player.playQueue([named('Get Lucky')]);
    await settle(tester);
    expectAtMost();
    final artist = rectOf('Daft Punk');
    expect(rectOf(longAlbum).width, greaterThan(2 * artist.width));
  });

  testWidgets("a computer's volume stands upright over its speaker while the mouse is there, as in Tidal", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'windows');
    final vm = await pumpApp(tester, const Size(1920, 1000));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    final player = vm.player;
    final speaker = find.byType(VolumeButton);
    // Left of the quality's tag, over the spectrum: nothing there to hover or press.
    final bar = find.ancestor(of: speaker, matching: find.byType(Row)).first;
    final away =
        tester.getRect(find.descendant(of: bar, matching: find.byType(QualityTag))).centerLeft - const Offset(40, 0);
    expect(find.byType(VolumeControl), findsNothing);
    // The first of the bar's buttons, before the sleep timer.
    expect(tester.getRect(speaker).right, lessThanOrEqualTo(tester.getRect(find.byType(SleepTimerButton)).left));

    // The mouse over the speaker: a slider stands above it, louder upwards.
    final slider = find.descendant(of: find.byType(RotatedBox), matching: find.byType(Slider));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    expect(slider, findsNothing);
    await mouse.moveTo(tester.getCenter(speaker));
    await tester.pump();
    final upright = tester.getRect(slider);
    expect(upright.bottom, lessThanOrEqualTo(tester.getRect(speaker).top));
    expect(upright.height, greaterThan(2 * upright.width));
    await tester.tapAt(Offset(upright.center.dx, upright.top + upright.height * 0.8));
    await tester.pump();
    expect(player.volume, lessThan(40));
    await tester.tapAt(Offset(upright.center.dx, upright.top + upright.height * 0.2));
    await tester.pump();
    expect(player.volume, greaterThan(60));

    // The wheel turns it by a step, over the speaker as over the slider.
    final wheel = TestPointer(9, PointerDeviceKind.mouse)..hover(tester.getCenter(speaker));
    final before = player.volume;
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, -40)));
    expect(player.volume, before + 5);
    wheel.hover(upright.center);
    await tester.sendEventToBinding(wheel.scroll(const Offset(0, 40)));
    expect(player.volume, before);

    // A click mutes and unmutes.
    await mouse.down(tester.getCenter(speaker));
    await mouse.up();
    await tester.pump();
    expect(player.isMuted, isTrue);
    await mouse.down(tester.getCenter(speaker));
    await mouse.up();
    await tester.pump();
    expect(player.isMuted, isFalse);

    // Muted, the slider still moves, and unmutes.
    await mouse.down(tester.getCenter(speaker));
    await mouse.up();
    await tester.pump();
    expect(player.isMuted, isTrue);
    await tester.tapAt(upright.center);
    await tester.pump();
    expect(player.isMuted, isFalse);
    expect(player.volume, closeTo(50, 5));

    // The mouse away: the slider stays a moment, for the way between the two, then goes.
    await mouse.moveTo(away);
    await tester.pump();
    expect(slider, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    expect(slider, findsNothing);

    // A finger shows it rather than muting, and a touch elsewhere puts it away.
    await tester.tap(speaker);
    await tester.pump();
    expect((slider.evaluate().length, player.isMuted), (1, false));
    await tester.tapAt(away);
    await tester.pump(const Duration(milliseconds: 400));
    expect(slider, findsNothing);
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
          TestSupport.makeTrack('1', 'So What', album: 'red')
            ..coverArtPath = await _colourCover('red', colours['red']!),
          TestSupport.makeTrack('2', 'Naima', album: 'blue')
            ..coverArtPath = await _colourCover('blue', colours['blue']!),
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
          ..coverArtPath = await _colourCover('red', colours['red']!),
        TestSupport.makeTrack('2', 'Naima', artist: 'Trane', album: 'blue')
          ..coverArtPath = await _colourCover('blue', colours['blue']!),
        TestSupport.makeTrack('3', 'Giant Steps', artist: 'Trane', album: 'green')
          ..coverArtPath = await _colourCover('green', colours['green']!),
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

  testWidgets("dragging the player's seek bar seeks, and is no swipe", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What', album: 'Kind of Blue', trackNumber: 1),
        TestSupport.makeTrack('2', 'Blue in Green', album: 'Kind of Blue', trackNumber: 2),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    await settle(tester);
    final seek = find.descendant(of: find.byType(SeekBar), matching: find.byType(Slider)).first;
    await tester.drag(seek, const Offset(-150, 0));
    await settle(tester);
    expect(vm.player.currentTrack?.title, 'So What');
    await tester.drag(seek, const Offset(150, 0));
    await settle(tester);
    expect(vm.player.currentTrack?.title, 'So What');
    expect(vm.player.position.value, greaterThan(Duration.zero), reason: 'it seeked');
  });

  testWidgets(
    "a swipe over the player's track follows the finger: the next one comes in beside, a short swipe goes back",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860), () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'So What', album: 'Kind of Blue', trackNumber: 1),
          TestSupport.makeTrack('2', 'Blue in Green', album: 'Kind of Blue', trackNumber: 2),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      final player = vm.player;
      player.playQueue(vm.library.tracks);
      vm.openNowPlaying();
      await settle(tester);
      final page = find.byType(NowPlayingPage);
      final start = tester.getCenter(find.descendant(of: page, matching: find.text('So What')).last);

      // The next track's page comes in, its title already readable, its cover a paused one's size and growing as it
      // comes, the playing one's shrinking as it goes.
      expect(player.isPlaying, isTrue);
      final covers = find.descendant(of: page, matching: find.byType(CoverImage));
      final playing = tester.getRect(covers).width;
      var gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-80, 0));
      await tester.pump();
      expect(find.descendant(of: page, matching: find.text('Blue in Green')), findsOneWidget);
      final [coming, going] = [for (final e in covers.evaluate()) tester.getRect(find.byWidget(e.widget)).width];
      expect(going, inExclusiveRange(playing * 0.86, playing), reason: 'the playing cover shrinks as it goes');
      expect(coming, inExclusiveRange(playing * 0.86, going), reason: "the next one's grows from a paused one's size");
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      final [nearly, _] = [for (final e in covers.evaluate()) tester.getRect(find.byWidget(e.widget)).width];
      expect(nearly, greaterThan(coming), reason: 'nearer, larger');
      await gesture.moveBy(const Offset(200, 0));
      await tester.pump();
      await gesture.up();
      await settle(tester);
      expect(player.currentTrack?.title, 'So What', reason: 'a short swipe goes back');

      gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-200, 0));
      await tester.pump();
      await gesture.up();
      await settle(tester);
      expect(player.currentTrack?.title, 'Blue in Green');
      expect(tester.getRect(covers).width, moreOrLessEquals(playing, epsilon: 0.5), reason: 'in place, its own size');
    },
  );

  testWidgets("the full-screen player's queue fades towards an edge only where more of it goes on past it", (
    tester,
  ) async {
    final vm = await pumpLongAlbum(tester);
    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    vm.nowPlayingTab = NowPlayingTab.queue;
    await settle(tester);
    (double, double) fade() => tester
        .widget<ValueListenableBuilder<(double, double)>>(
          find.descendant(of: find.byType(QueueList), matching: find.byType(ValueListenableBuilder<(double, double)>)),
        )
        .valueListenable
        .value;
    expect(fade(), (0.0, 1.0), reason: 'at its top: the first row whole, the rest going on below');
    final list = find.descendant(of: find.byType(QueueList), matching: find.byType(Scrollable)).first;
    await tester.drag(list, const Offset(0, -400));
    await settle(tester);
    expect(fade(), (1.0, 1.0));
    tester.state<ScrollableState>(list).position.jumpTo(tester.state<ScrollableState>(list).position.maxScrollExtent);
    await settle(tester);
    expect(fade(), (1.0, 0.0), reason: 'at its end: the last row whole');
  });

  testWidgets("a swipe over the player's cover skips at once, and one over a queue's row to the left takes it out", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What', album: 'Kind of Blue', trackNumber: 1),
        TestSupport.makeTrack('2', 'Blue in Green', album: 'Kind of Blue', trackNumber: 2),
        TestSupport.makeTrack('3', 'Freddie Freeloader', album: 'Kind of Blue', trackNumber: 3),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    final player = vm.player;
    player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    await settle(tester);
    final page = find.byType(NowPlayingPage);
    await tester.fling(find.descendant(of: page, matching: find.text('So What')).last, const Offset(-200, 0), 1000);
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing, reason: 'nothing to choose first');
    expect(player.currentTrack?.title, 'Blue in Green');

    await tester.tap(find.descendant(of: page, matching: find.byTooltip(Localizer.get('Queue'))));
    await settle(tester);
    await settle(tester); // the cover's flight
    final row = find.descendant(of: find.byType(QueueList), matching: find.text('Freddie Freeloader'));
    await tester.fling(row, const Offset(-300, 0), 1000);
    // It slides away, then the rows below close the gap.
    await settle(tester);
    await settle(tester);
    expect(player.queueTracks.map((t) => t.title), ['So What', 'Blue in Green']);
    expect(row, findsNothing);
    expect(vm.nowPlayingTab, NowPlayingTab.queue, reason: 'the swipe took the row, not the tab');
  });

  testWidgets("a phone held sideways shows a detail page's header beside its artwork, clear of the status bar", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'android');
    tester.view.padding = const FakeViewPadding(top: 24);
    final vm = await pumpApp(tester, const Size(850, 390));
    expect(find.byType(PhoneLayout), findsOneWidget);
    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
    await settle(tester);
    final artwork = tester.getRect(find.descendant(of: find.byType(DetailHeader), matching: find.byType(CoverImage)));
    expect(artwork.right, lessThan(tester.getRect(find.text('Kind of Blue').first).left), reason: 'side by side');
    expect(tester.getTopLeft(find.byType(BackLink)).dy, greaterThanOrEqualTo(24));
  });

  testWidgets("a phone's genre filter cuts a long genre short instead of overflowing the header", (tester) async {
    const genre = 'Progressive Electronic Dance Music';
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue')..genre = genre,
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.navigateTo(AppSection.albums);
    vm.albums.setGenre(genre);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(genre), findsOneWidget);
  });

  testWidgets(
    "a phone's sort and genre open as one sheet, and its sleep timer, from the player's menu, as a sheet too",
    (tester) async {
      const genre = 'Jazz';
      final vm = await pumpApp(tester, const Size(400, 860), () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue')..genre = genre,
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      vm.navigateTo(AppSection.albums);
      await settle(tester);
      await tester.tap(find.byTooltip(Localizer.get('TipSortAndGenre')));
      await settle(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text(Localizer.get('Genre')), findsOneWidget, reason: 'the genres under the sort');
      await tester.tap(find.widgetWithText(ListTile, genre));
      await settle(tester);
      expect(vm.albums.genre, genre);
      // It stays open for a sort too, its ticks following the choices; a tap beside it closes it.
      expect(find.byType(BottomSheet), findsOneWidget);
      // (Chosen, its label carries the order's arrow.)
      final released = find.ancestor(
        of: find.textContaining(Localizer.get('SortReleased')),
        matching: find.byType(ListTile),
      );
      await tester.tap(released);
      await settle(tester);
      expect(vm.albums.sortField, AlbumSortField.released);
      expect(find.descendant(of: released, matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
      await tester.tapAt(const Offset(200, 40));
      await settle(tester);
      expect(find.byType(BottomSheet), findsNothing);

      vm.player.playQueue(vm.library.tracks);
      vm.openNowPlaying();
      await settle(tester);
      final page = find.byType(NowPlayingPage);
      final moon = find.descendant(of: page, matching: find.byIcon(Icons.bedtime_rounded));
      expect(moon, findsNothing, reason: 'no timer set: its place in the top row is empty');
      await tester.tap(find.descendant(of: page, matching: find.byTooltip(Localizer.get('TipMore'))));
      await settle(tester);
      await tester.tap(find.text(Localizer.get('SleepTimer')).last);
      await settle(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.tap(find.widgetWithText(ListTile, Localizer.format('SleepTimerMinutes', [30])));
      await settle(tester);
      expect(vm.player.sleepAt, isNotNull);
      expect(moon, findsOneWidget, reason: 'the set timer lit in the top row');
      vm.player.setSleepTimer(null);
      await settle(tester);
      expect(moon, findsNothing);
    },
  );

  testWidgets("a phone's header buttons are one height, the sort first, and it carries no sort icon", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.library.createPlaylist('Mix');
    final sortLabel = {AppSection.playlists: '${Localizer.get('SortAdded')} ↓', AppSection.tracks: 'ABC ↑'};
    for (final MapEntry(key: section, value: label) in sortLabel.entries) {
      vm.navigateTo(section);
      await settle(tester);
      final sort = find
          .ancestor(
            of: find.byWidgetPredicate((w) => w is SortLabel && w.label == label),
            matching: find.byType(OutlinedButton),
          )
          .first;
      final other = switch (section) {
        AppSection.playlists => find.ancestor(
          of: find.text(Localizer.get('PlaylistNewShort')),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
        _ => find.byType(ShuffleSwitch),
      }.first;
      expect(tester.getSize(sort).height, PhoneChrome.controlHeight, reason: section.name);
      expect(tester.getSize(other).height, PhoneChrome.controlHeight, reason: section.name);
      expect(tester.getRect(sort).right, lessThan(tester.getRect(other).left), reason: '${section.name}: sort first');
      expect(find.byIcon(Icons.swap_vert_rounded), findsNothing);
    }
  });

  testWidgets('while music plays a TV draws nothing by itself, so its frames are the remote\'s; a computer moves', (
    tester,
  ) async {
    for (final tv in [true, false]) {
      AppPlatform.forTesting(system: tv ? 'linux' : 'macos', tizen: tv, tv: tv);
      final driver = FakeAudioDriver();
      final vm = await pumpApp(tester, const Size(1920, 1080), () async {
        final library = createLibrary([TestSupport.makeTrack('1', 'So What'), TestSupport.makeTrack('2', 'Freddie')]);
        library.initialize();
        return createMainViewModel(library, TestSupport.createEngine(driver));
      });
      vm.navigateTo(AppSection.tracks);
      vm.tracks.playAll();
      await tester.runAsync(pumpEventQueue);
      for (var i = 0; i < 180; i++) {
        await tester.pump(
          const Duration(milliseconds: 16),
        ); // the page, the player bar and the logo's wave come to rest
      }
      expect(vm.player.isPlaying, isTrue);
      expect(tester.binding.hasScheduledFrame, !tv, reason: 'TV: $tv');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets("a TV remote moves between the sidebar, the page, the player bar and the search box, and never sticks", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'linux', tizen: true, tv: true);
    final vm = await pumpApp(tester, const Size(1920, 1080), () async {
      final library = createLibrary([
        for (var a = 1; a <= 24; a++)
          for (var t = 1; t <= 3; t++)
            TestSupport.makeTrack('$a-$t', 'Song $a.$t', artist: 'Artist ${a % 12 + 1}', album: 'Album $a'),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    Future<void> press(LogicalKeyboardKey key, [int times = 1]) async {
      for (var i = 0; i < times; i++) {
        await tester.sendKeyEvent(key);
        await settle(tester);
      }
    }

    FocusNode focus() => FocusManager.instance.primaryFocus!;
    bool within(Finder area) => tester.getRect(area).contains(tester.getCenter(find.byWidget(focus().context!.widget)));
    final sidebar = find.ancestor(of: find.text(Localizer.get('NavArtists')), matching: find.byType(ListView)).first;
    final searchBox = find.byType(TextField);
    final grid = find.byType(TabPageList); // the page: its header and its tiles
    expect(within(sidebar), isTrue, reason: 'the sidebar has the focus at start');

    // Up into the search box, and Down out of it again: its cursor doesn't keep the arrows.
    await press(LogicalKeyboardKey.arrowUp);
    expect(focus().context!.findAncestorWidgetOfExactType<TextField>(), isNotNull);
    await press(LogicalKeyboardKey.arrowDown);
    expect(within(grid), isTrue, reason: 'into the page');
    expect(within(searchBox), isFalse);

    // Left from the page's edge to the sidebar, Right back into the page.
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowLeft, 10);
    expect(within(sidebar), isTrue);
    await press(LogicalKeyboardKey.arrowRight);
    expect(within(grid), isTrue);

    // OK opens the artist with something lit on its page; Back closes it with something lit again.
    await press(LogicalKeyboardKey.select);
    expect(vm.artists.isArtistDetailOpen, isTrue);
    expect(focus(), isNot(isA<FocusScopeNode>()));
    await press(LogicalKeyboardKey.escape);
    expect(vm.artists.isArtistDetailOpen, isFalse);
    expect(focus(), isNot(isA<FocusScopeNode>()));

    // Down past the page's end to the player bar, and Up back to the same tile; a tile is one step (its buttons are
    // passed by).
    FocusNode? last;
    for (var i = 0; i < 8 && within(grid); i++) {
      expect(focus().context!.findAncestorWidgetOfExactType<TilePlayButton>(), isNull);
      last = focus();
      await press(LogicalKeyboardKey.arrowDown);
    }
    expect(within(grid), isFalse, reason: 'in the player bar');
    expect(within(sidebar), isFalse);
    await press(LogicalKeyboardKey.arrowUp);
    expect(focus(), last, reason: 'the page keeps its place');
  });

  testWidgets(
    "on a TV an album's rows stay in full view as the remote goes down them, and Right reaches what is in one",
    (tester) async {
      AppPlatform.forTesting(tv: true);
      final vm = await pumpApp(tester, const Size(960, 540), () async {
        final library = createLibrary([
          for (var t = 1; t <= 12; t++) TestSupport.makeTrack('$t', 'Song $t', artist: 'Band', trackNumber: t),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      vm.openAlbum(vm.library.albums.single);
      await settle(tester);
      FocusNode focus() => FocusManager.instance.primaryFocus!;
      Future<void> press(LogicalKeyboardKey key) async {
        await tester.sendKeyEvent(key);
        await settle(tester);
      }

      // The row with the focus on it (or in it), by its track's number.
      int? row() {
        final row = focus().context!.findAncestorWidgetOfExactType<TvFocusOutline>();
        if (row == null) return null;
        final title = find.descendant(of: find.byWidget(row), matching: find.textContaining('Song '));
        return title.evaluate().isEmpty ? null : int.parse(tester.widget<Text>(title).data!.split(' ').last);
      }

      final bar = tester.getRect(find.byType(PlayButton).last).top;
      // The fade at the page's edges stays clear of it.
      void expectInView() {
        final rect = focus().rect;
        final headers = tester.getRect(find.text(Localizer.get('ColTitle').toUpperCase()).first);
        expect(rect.bottom, lessThan(bar - FocusReveal.margin), reason: 'row ${row()} above the player bar');
        expect(rect.top, greaterThan(headers.bottom), reason: 'row ${row()} under the column headers');
      }

      await press(LogicalKeyboardKey.arrowRight);
      for (var i = 0; i < 8 && row() == null; i++) {
        await press(LogicalKeyboardKey.arrowDown);
      }
      for (var t = 1; t <= 12; t++) {
        expect(row(), t);
        expectInView();
        if (t < 12) await press(LogicalKeyboardKey.arrowDown);
      }
      for (var t = 11; t >= 6; t--) {
        await press(LogicalKeyboardKey.arrowUp);
        expect(row(), t);
        expectInView();
      }

      // Into the row: its artist, its heart, its menu; and back out to it.
      final onRow = focus();
      String? tip() => focus().context!.findAncestorWidgetOfExactType<Tooltip>()?.message;
      await press(LogicalKeyboardKey.arrowRight);
      expect(find.descendant(of: find.byWidget(focus().context!.widget), matching: find.text('Band')), findsOneWidget);
      await press(LogicalKeyboardKey.arrowRight);
      expect(tip(), Localizer.get('Favorite'));
      await press(LogicalKeyboardKey.arrowRight);
      expect(tip(), Localizer.get('TipMore'));
      expect(row(), 6);
      for (var i = 0; i < 3; i++) {
        await press(LogicalKeyboardKey.arrowLeft);
      }
      expect(focus(), onRow);
      await press(LogicalKeyboardKey.arrowLeft);
      expect(row(), isNull, reason: 'on to the sidebar');
      vm.dispose();
    },
  );

  testWidgets('the icons beside an album’s Play show the focus of a keyboard or a remote', (tester) async {
    for (final tv in [true, false]) {
      AppPlatform.forTesting(system: 'linux', tv: tv);
      final vm = await pumpApp(tester, const Size(1400, 900));
      vm.openAlbum(vm.library.albums.first);
      await settle(tester);
      for (final tip in ['PlayNext', 'AddToQueue', 'AddToPlaylist', 'HideAlbum', 'TipShuffleOn']) {
        final button = find.descendant(
          of: find.byType(PlayShuffleButtons),
          matching: find.byWidgetPredicate((w) => w is IconButton && w.tooltip == Localizer.get(tip)),
        );
        final overlay = tester.widget<IconButton>(button).style!.overlayColor!;
        expect(overlay.resolve({WidgetState.focused})!.a, greaterThan(0), reason: '$tip, TV: $tv');
        expect(overlay.resolve({WidgetState.hovered}), Colors.transparent, reason: 'no circle under the mouse');
      }
    }
  });

  testWidgets("on a TV the sign-in page has the remote's focus, and the arrows move through its fields and buttons", (
    tester,
  ) async {
    AppPlatform.forTesting(system: 'linux', tizen: true, tv: true);
    final vm = await pumpApp(tester, const Size(1920, 1080), () async {
      final library = createLibrary(const []);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.isLoginViewActive = true;
    await settle(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await settle(tester);
    }

    FocusNode focus() => FocusManager.instance.primaryFocus!;
    String? hint() => focus().context!.findAncestorWidgetOfExactType<TextField>()?.decoration?.hintText;
    bool on(String label) =>
        find.ancestor(of: find.text(label), matching: find.byWidget(focus().context!.widget)).evaluate().isNotEmpty;
    expect(hint(), 'http://192.168.1.10:5200', reason: 'the address first, not the layout behind the page');
    await press(LogicalKeyboardKey.arrowRight); // the cursor is at the end: on to the button beside
    expect(on(Localizer.get('Connect')), isTrue);
    await press(LogicalKeyboardKey.arrowLeft);
    expect(hint(), 'http://192.168.1.10:5200');
    await press(LogicalKeyboardKey.arrowDown);
    expect(hint(), Localizer.get('UsernamePlaceholder'));
    await press(LogicalKeyboardKey.arrowDown);
    expect(hint(), Localizer.get('PasswordPlaceholder'));
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowDown);
    expect(on(Localizer.get('SignIn')), isTrue);
    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.arrowUp);
    expect(hint(), Localizer.get('PasswordPlaceholder'));
  });

  testWidgets("the phone's navigation has no ripple or bounce, and the desktop's cover holds still", (tester) async {
    await pumpApp(tester, const Size(400, 860));
    final nav = find.ancestor(of: find.text(Localizer.get('NavAlbums')).last, matching: find.byType(InkWell)).first;
    expect(tester.widget<InkWell>(nav).splashFactory, NoSplash.splashFactory);
    expect(find.descendant(of: nav, matching: find.byType(AnimatedScale)), findsNothing);

    tester.view.physicalSize = const Size(1400, 900);
    await settle(tester);
    expect(
      find.descendant(of: find.byTooltip(Localizer.get('TipQueueToggle')), matching: find.byType(ScaleTransition)),
      findsNothing,
    );
  });

  testWidgets('the settings hold the server and the account on one card, the music folders on another', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    final account = find.ancestor(
      of: find.text(Localizer.get('AccountAndConnection')),
      matching: find.byType(GlassCard),
    );
    expect(account, findsOneWidget);
    expect(find.descendant(of: account, matching: find.text(Localizer.get('ServerUrlPlaceholder'))), findsOneWidget);
    expect(find.descendant(of: account, matching: find.text(Localizer.get('NotSignedIn'))), findsOneWidget);
    // Neither the server's folder (not signed in) nor one of this device (it can't scan one): no card for them.
    expect(find.text(Localizer.get('SettingsLibrarySection')), findsNothing);
  });

  testWidgets('tooltips say what a press does next, and a button that says it already has none', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    expect(find.byTooltip(Localizer.get('TipShuffleOn')), findsOneWidget);
    expect(find.byTooltip(Localizer.get('TipRepeatAll')), findsOneWidget);
    vm.player.toggleShuffle();
    vm.player.toggleRepeat();
    await settle(tester);
    expect(find.byTooltip(Localizer.get('TipShuffleOff')), findsOneWidget);
    expect(find.byTooltip(Localizer.get('TipRepeatOne')), findsOneWidget);
    vm.player.toggleRepeat();
    await settle(tester);
    expect(find.byTooltip(Localizer.get('TipRepeatOff')), findsOneWidget);

    vm.navigateTo(AppSection.settings);
    await settle(tester);
    for (final label in [
      Localizer.get('Connect'),
      'Magyar',
      'Deutsch',
      Localizer.get('ThemeAiry'),
      Localizer.get('ThemeDark'),
    ]) {
      expect(find.text(label), findsWidgets, reason: label); // or the loop below would check nothing
      for (final element in find.text(label).evaluate()) {
        expect(find.ancestor(of: find.byWidget(element.widget), matching: find.byType(Tooltip)), findsNothing);
      }
    }
    final dark = find.text(Localizer.get('ThemeDark'));
    await tester.ensureVisible(dark);
    await settle(tester);
    await tester.tap(dark);
    await settle(tester);
    expect(vm.theme, WiretuneTheme.dark);
  });

  testWidgets("the player bar's cover follows the track that plays, without the mouse over it", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final tracks = vm.library.tracks;
    for (final (i, t) in tracks.indexed) {
      t.coverArtPath = '/covers/$i.jpg';
    }
    String? shown() => tester
        .widget<CoverImage>(
          find.descendant(of: find.byTooltip(Localizer.get('TipQueueToggle')), matching: find.byType(CoverImage)),
        )
        .path;
    vm.player.playQueue(tracks, tracks[0]);
    await settle(tester);
    expect(shown(), tracks[0].coverArtPath);
    vm.player.nextTrack();
    await settle(tester);
    expect(shown(), tracks[1].coverArtPath);
  });

  testWidgets('an empty library says so alike on every page of it, with the way to fill it', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary(const []);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.continueOffline();
    for (final section in [AppSection.tracks, AppSection.albums, AppSection.artists]) {
      vm.navigateTo(section);
      await settle(tester);
      expect(find.text(Localizer.get('EmptyLibraryTitle')), findsOneWidget, reason: section.name);
      expect(find.text(Localizer.get('ConnectToServer')), findsOneWidget, reason: section.name);
    }
  });

  testWidgets(
    "an album's tile (its ⋮ and a right click) and its phone row offer one menu, in the same order; on a phone a sheet under the album",
    (tester) async {
      final vm = await pumpApp(tester, const Size(1400, 900), createWithServer);
      vm.navigateTo(AppSection.albums);
      await settle(tester);
      final expected = [
        Localizer.get('Play'),
        Localizer.get('Shuffle'),
        Localizer.get('PlayNext'),
        Localizer.get('AddToQueue'),
        Localizer.get('AddToPlaylist'),
        Localizer.get('Download'),
        Localizer.get('GoToArtist'),
        Localizer.get('HideAlbum'),
      ];
      List<String> entries() => [
        for (final item in tester.widgetList<PopupMenuItem<Object?>>(find.byWidgetPredicate((w) => w is PopupMenuItem)))
          tester
              .widgetList<Text>(find.descendant(of: find.byWidget(item), matching: find.byType(Text)))
              .map((t) => t.data)
              .join(),
      ];

      await tester.tap(find.text('Giant Steps').first, buttons: kSecondaryButton);
      await settle(tester);
      expect(entries(), expected);
      await tester.tapAt(const Offset(5, 5)); // closes the menu
      await settle(tester);

      final tile = find.ancestor(of: find.text('Giant Steps').first, matching: find.byType(AlbumCard));
      await tester.tap(find.descendant(of: tile, matching: find.byIcon(Icons.more_vert_rounded)));
      await settle(tester);
      expect(entries(), expected);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);

      tester.view.physicalSize = const Size(400, 860);
      await settle(tester);
      final row = find.ancestor(of: find.text('Giant Steps'), matching: find.byType(Row)).first;
      await tester.tap(find.descendant(of: row, matching: find.byIcon(Icons.more_vert_rounded)));
      await settle(tester);
      expect(entries(), expected);
      final sheet = find.byType(BottomSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Giant Steps')),
        findsOneWidget,
        reason: 'the album on top',
      );
      expect(find.descendant(of: sheet, matching: find.text('John Coltrane')), findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await settle(tester);

      // The album's page has them as buttons, in the same order: a phone's from Play at the right edge leftwards, its
      // hide in the top bar's ⋮.
      vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Giant Steps'));
      for (final size in const [Size(400, 860), Size(1400, 900)]) {
        tester.view.physicalSize = size;
        await settle(tester);
        Finder button(String key) => find.descendant(
          of: find.byType(DetailHeader),
          matching: switch (key) {
            'Play' => find.byType(ListPlayButton),
            'Shuffle' => find.byType(ShuffleSwitch),
            _ => find.byTooltip(Localizer.get(key)),
          },
        );
        final buttons = size.width < 720
            ? ['Download', 'AddToPlaylist', 'AddToQueue', 'PlayNext', 'Shuffle', 'Play']
            : ['Play', 'Shuffle', 'PlayNext', 'AddToQueue', 'AddToPlaylist', 'Download', 'HideAlbum'];
        final lefts = [for (final key in buttons) tester.getCenter(button(key).first).dx];
        expect(lefts, [...lefts]..sort(), reason: '$size: left to right, $buttons');
      }
    },
  );

  testWidgets("an album's menu leads to its artist, but not on that artist's page or in the album's header", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    Future<void> openTileMenu() async {
      final tile = find.ancestor(of: find.text('Kind of Blue').first, matching: find.byType(AlbumCard));
      await tester.tap(find.descendant(of: tile, matching: find.byIcon(Icons.more_vert_rounded)));
      await settle(tester);
      expect(find.text(Localizer.get('PlayNext')), findsOneWidget, reason: 'the menu is open');
    }

    vm.navigateTo(AppSection.albums);
    await settle(tester);
    await openTileMenu();
    await tester.tap(find.text(Localizer.get('GoToArtist')));
    await settle(tester);
    expect((vm.selectedSection, vm.artists.selectedArtist?.name), (AppSection.artists, 'Miles Davis'));

    await openTileMenu(); // the album's tile on its artist's page
    expect(find.text(Localizer.get('GoToArtist')), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await settle(tester);

    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
    await settle(tester);
    // Hide is the header's button; the artist's name above is the link to the artist.
    final header = find.byType(DetailHeader);
    expect(find.descendant(of: header, matching: find.byTooltip(Localizer.get('HideAlbum'))), findsOneWidget);
    expect(find.descendant(of: header, matching: find.byTooltip(Localizer.get('TipMore'))), findsNothing);
    expect(find.descendant(of: header, matching: find.byTooltip(Localizer.get('GoToArtist'))), findsNothing);
  });

  testWidgets('the add-to-playlist dialog says to create one when you have none, whatever the automatic lists are', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    expect(vm.playlists.automaticPlaylists, isNotEmpty, reason: 'the recently added tracks are a list');
    expect(vm.playlists.playlists, isEmpty);
    await tester.tap(find.byType(Scaffold).first); // a context to open the dialog from
    final context = tester.element(find.byType(Scaffold).first);
    unawaited(
      showAddToPlaylistDialog(context, vm.library.tracks.take(1).toList(), label: 'Song', suggestedName: 'Mix'),
    );
    await settle(tester);
    expect(find.text(Localizer.get('NoPlaylistsCreateOne')), findsOneWidget);
  });

  testWidgets('the playlists page and the sidebar count the automatic playlists too', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.isSidebarPinned = true; // beside the page, as a tablet's
    await tester.pump();
    await tester.runAsync(() async {
      vm.library.recordPlay('1');
      vm.library.createPlaylist('Mix');
    });
    vm.navigateTo(AppSection.playlists);
    await settle(tester);
    final count = vm.playlists.allPlaylists.length;
    expect(count, greaterThan(vm.playlists.playlists.length), reason: 'the most and the recently played');
    expect(find.text(Localizer.format('PlaylistCount', [count])), findsOneWidget);
    final sidebar = find.ancestor(of: find.text(Localizer.get('NavPlaylists')).first, matching: find.byType(InkWell));
    expect(find.descendant(of: sidebar.first, matching: find.text('$count')), findsOneWidget);
  });

  testWidgets("a phone's Settings page has neither the search nor the account button, which leads there", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    expect(find.byTooltip(Localizer.get('NavSettings')), findsOneWidget);
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    expect(find.byTooltip(Localizer.get('NavSettings')), findsNothing);
    expect(find.byTooltip(Localizer.get('Search')), findsNothing);
  });

  testWidgets(
    "a phone's queue row moves by its ≡ at once, or by a long press anywhere on it, and leaves its length out",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860));
      vm.player.playQueue(vm.library.tracks);
      vm.openNowPlaying();
      vm.nowPlayingTab = NowPlayingTab.queue;
      await settle(tester);
      final before = [for (final item in vm.player.queueItems) item.track.title];
      final title = find.descendant(of: find.byType(NowPlayingPage), matching: find.text(before[1]));
      final row = find.ancestor(of: title, matching: find.byType(InkWell)).first;
      final length = vm.player.queueItems[1].track.formattedDuration;
      expect(find.descendant(of: row, matching: find.text(length)), findsNothing);

      final finger = await tester.startGesture(tester.getCenter(title));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(find.text(Localizer.get('PlayNext')), findsNothing, reason: 'it grabs the row, it opens no menu');
      for (var i = 0; i < 12; i++) {
        await finger.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await finger.up();
      await settle(tester);
      expect([for (final item in vm.player.queueItems) item.track.title], [before[0], before[2], before[1]]);

      // By the handle at the right end, at once: what is now second goes back down.
      final handle = find.descendant(
        of: find
            .ancestor(
              of: find.descendant(of: find.byType(NowPlayingPage), matching: find.text(before[2])),
              matching: find.byType(InkWell),
            )
            .first,
        matching: find.byIcon(Icons.drag_handle_rounded),
      );
      expect(tester.getCenter(handle).dx, greaterThan(tester.getCenter(title).dx));
      final drag = await tester.startGesture(tester.getCenter(handle));
      for (var i = 0; i < 12; i++) {
        await drag.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await settle(tester);
      expect([for (final item in vm.player.queueItems) item.track.title], before);
    },
  );

  testWidgets("both players show shuffle and repeat alike, and the phone's queue says how many tracks are to come", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    vm.player.toggleShuffle();
    await settle(tester);
    // Shuffle's and repeat's (the phone's player has the queue's beside them).
    List<bool> modes(Finder within) => [
      for (final b in tester.widgetList<PlayerModeButton>(
        find.descendant(of: within, matching: find.byType(PlayerModeButton)),
      ))
        if (b.icon != Icons.format_list_bulleted_rounded) b.on,
    ];
    expect(modes(find.byType(WideLayout)), [true, false]);

    tester.view.physicalSize = const Size(400, 860);
    vm.openNowPlaying();
    await settle(tester);
    final player = find.byType(NowPlayingPage);
    expect(modes(player), [true, false]);

    vm.nowPlayingTab = NowPlayingTab.queue;
    await settle(tester);
    expect(find.descendant(of: player, matching: find.text(Localizer.format('TrackCount', [2]))), findsOneWidget);
    expect(find.descendant(of: player, matching: find.byIcon(Icons.clear_all_rounded)), findsOneWidget);
    // A phone's queue rows have no × (a swipe takes one out) but their ≡; the playing track is above the list, not in
    // it, the next one says so, and the transport gives the list its room.
    expect(find.descendant(of: player, matching: find.byTooltip(Localizer.get('TipRemoveFromQueue'))), findsNothing);
    expect(find.descendant(of: player, matching: find.byIcon(Icons.drag_handle_rounded)), findsWidgets);
    expect(find.descendant(of: player, matching: find.text(Localizer.get('QueueNextTag'))), findsOneWidget);
    expect(find.descendant(of: player, matching: find.byType(SeekBar)), findsNothing);
  });

  testWidgets("the phone's queue opens at what comes after the playing track (Next, 2, 3), the played ones above it", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        for (var i = 1; i <= 5; i++) TestSupport.makeTrack('$i', 'Song $i', album: 'Album', trackNumber: i),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    final songs = [for (var i = 1; i <= 5; i++) vm.library.getTrack('$i')!];
    // As from the Tracks page: the whole list, from a track in its middle.
    vm.player.playQueue(songs, songs[1]);
    vm.openNowPlaying();
    vm.nowPlayingTab = NowPlayingTab.queue;
    await settle(tester);
    await settle(tester);
    final list = find.byType(QueueList);
    String? numberOf(String title) {
      // Scrolled back to, the played ones are built just above the list's top.
      final row = find.ancestor(
        of: find.descendant(of: list, matching: find.text(title, skipOffstage: false), skipOffstage: false),
        matching: find.byType(InkWell, skipOffstage: false),
      );
      if (row.evaluate().isEmpty) return null;
      final tags = [Localizer.get('QueueNextTag'), '2', '3'];
      return tags.firstWhere(
        (tag) => find
            .descendant(of: row.first, matching: find.text(tag, skipOffstage: false), skipOffstage: false)
            .evaluate()
            .isNotEmpty,
        orElse: () => '',
      );
    }

    // The playing one is above the list, not in it; the one played before has no number.
    expect([for (var i = 1; i <= 5; i++) numberOf('Song $i')], ['', null, Localizer.get('QueueNextTag'), '2', '3']);
    final player = find.byType(NowPlayingPage);
    expect(find.descendant(of: player, matching: find.text(Localizer.format('TrackCount', [3]))), findsOneWidget);
    // It opens at Next: the played one is above, scrolled back to, and dimmed.
    final top = tester.getRect(list).top;
    final played = find.descendant(of: list, matching: find.text('Song 1', skipOffstage: false), skipOffstage: false);
    expect(tester.getRect(played).bottom, lessThanOrEqualTo(top));
    expect(tester.getRect(find.descendant(of: list, matching: find.text('Song 3'))).top, greaterThan(top));
    final dimmed = find.ancestor(of: played, matching: find.byType(Opacity, skipOffstage: false)).first;
    expect(tester.widget<Opacity>(dimmed).opacity, 0.5);
    await tester.drag(list, const Offset(0, 200));
    await settle(tester);
    expect(tester.getRect(played).top, greaterThanOrEqualTo(top));
    await tester.drag(list, const Offset(0, -200));
    await settle(tester);

    // Moved within what is to come, it moves in the queue, the tracks before it staying in place.
    final finger = await tester.startGesture(
      tester.getCenter(find.descendant(of: list, matching: find.text('Song 4'))),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finger.up();
    await settle(tester);
    expect(
      [for (final item in vm.player.queueItems) item.track.title],
      ['Song 1', 'Song 2', 'Song 4', 'Song 3', 'Song 5'],
    );
    expect(numberOf('Song 4'), Localizer.get('QueueNextTag'));
  });

  testWidgets("a phone's queue row swiped away ticks where letting go takes it out, and Undo puts it back", (
    tester,
  ) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method.startsWith('HapticFeedback')) haptics.add(call.arguments ?? call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([for (var i = 1; i <= 4; i++) TestSupport.makeTrack('$i', 'Song $i')]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.player.playQueue(vm.library.tracks, vm.library.getTrack('1'));
    vm.openNowPlaying();
    vm.nowPlayingTab = NowPlayingTab.queue;
    await settle(tester);
    final list = find.byType(QueueList);
    List<String> titles() => [for (final item in vm.player.queueItems) item.track.title];
    Color wash() => tester
        .widgetList<DecoratedBox>(find.descendant(of: list, matching: find.byType(DecoratedBox)))
        .map((box) => (box.decoration as BoxDecoration).color)
        .whereType<Color>()
        .firstWhere((color) => color.r > 0.5 && color.g < 0.5);

    // Held, the row lifts for a move with a tick.
    haptics.clear(); // the player's, as it opened
    final hold = await tester.startGesture(tester.getCenter(find.descendant(of: list, matching: find.text('Song 2'))));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await hold.moveBy(const Offset(0, 5));
    await tester.pump();
    await hold.up();
    await settle(tester);
    expect(haptics, ['HapticFeedback.vibrate'], reason: 'a long press tick, as on every other row');
    haptics.clear();

    // A bit: a light wash and no tick; past where letting go takes it out: full, with a tick; back: a tick again.
    final finger = await tester.startGesture(
      tester.getCenter(find.descendant(of: list, matching: find.text('Song 3'))),
    );
    await finger.moveBy(const Offset(-20, 0)); // the drag starts
    await finger.moveBy(const Offset(-40, 0));
    await tester.pump();
    expect(wash().a, lessThan(0.7));
    expect(haptics, isEmpty);
    await finger.moveBy(const Offset(-140, 0));
    await tester.pump();
    expect(wash().a, 1);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    await finger.moveBy(const Offset(-50, 0));
    await tester.pump();
    expect(haptics, hasLength(1), reason: 'once, where it is reached');
    await finger.moveBy(const Offset(150, 0));
    await tester.pump();
    expect(haptics, hasLength(2), reason: 'and where it is left');
    await finger.moveBy(const Offset(-150, 0));
    await finger.up();
    await settle(tester);
    expect(titles(), ['Song 1', 'Song 2', 'Song 4']);
    expect(find.text(Localizer.format('RemovedFromQueue', ['Song 3'])), findsOneWidget);

    await tester.tap(find.text(Localizer.get('Undo')));
    await settle(tester);
    expect(titles(), ['Song 1', 'Song 2', 'Song 3', 'Song 4']);
  });

  testWidgets(
    "an album's header puts it into a playlist and the queue beside the download; its menu then leaves those out",
    (tester) async {
      for (final size in const [Size(400, 860), Size(1400, 900)]) {
        final vm = await pumpApp(tester, size);
        vm.openAlbum(vm.library.albums.first);
        await settle(tester);
        final add = find.descendant(
          of: find.byType(DetailHeader),
          matching: find.byTooltip(Localizer.get('AddToPlaylist')),
        );
        expect(add, findsOneWidget, reason: '$size');
        for (final key in ['PlayNext', 'AddToQueue']) {
          final button = find.descendant(of: find.byType(DetailHeader), matching: find.byTooltip(Localizer.get(key)));
          expect(button, findsOneWidget, reason: '$size');
        }
        // Hide: in the phone's top bar's ⋮ (over the rows', the last), else the header's button.
        if (size.width < 720) {
          await tester.tap(find.byTooltip(Localizer.get('TipMore')).last);
          await settle(tester);
          expect(find.text(Localizer.get('HideAlbum')), findsOneWidget, reason: '$size');
          for (final key in ['AddToPlaylist', 'PlayNext', 'AddToQueue']) {
            expect(find.text(Localizer.get(key)), findsNothing, reason: '$size: $key');
          }
          await tester.tapAt(const Offset(5, 5));
          await settle(tester);
        } else {
          final hide = find.descendant(
            of: find.byType(DetailHeader),
            matching: find.byTooltip(Localizer.get('HideAlbum')),
          );
          expect(hide, findsOneWidget, reason: '$size');
        }
        await tester.tap(add);
        await settle(tester);
        expect(find.text(Localizer.get('PlaylistNew')), findsOneWidget, reason: '$size: the playlist dialog');
        await tester.tap(find.text(Localizer.get('Cancel')));
        await settle(tester);
      }
    },
  );

  testWidgets(
    "a swipe over the mini player's track skips it, the next coming in from the right, the one before from the left",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860));
      final player = vm.player;
      player.playQueue(vm.library.tracks);
      await settle(tester);
      final queue = player.queueTracks;
      Finder inPill(Track track) => find.descendant(of: find.byType(PlayerSheetDrag), matching: find.text(track.title));
      double left(Track track) => tester.getTopLeft(inPill(track)).dx;

      // Dragged left, the next track comes in after it; let go short and slowly, they go back.
      final finger = await tester.startGesture(tester.getCenter(inPill(queue[0])));
      await finger.moveBy(const Offset(-20, 0));
      await finger.moveBy(const Offset(-40, 0));
      await tester.pump();
      expect(inPill(queue[1]), findsOneWidget, reason: 'the next beside it');
      expect(left(queue[1]), greaterThan(left(queue[0])));
      await finger.up();
      await settle(tester);
      expect(player.currentTrack, queue[0]);
      expect(inPill(queue[1]), findsNothing);

      await tester.fling(inPill(queue[0]), const Offset(-200, 0), 1000);
      await settle(tester);
      expect(player.currentTrack, queue[1]);
      await tester.fling(inPill(queue[1]), const Offset(200, 0), 1000);
      await settle(tester);
      expect(player.currentTrack, queue[0], reason: 'right: the one before');
      // At the start of a queue that doesn't go round there is none before: it stays.
      await tester.fling(inPill(queue[0]), const Offset(200, 0), 1000);
      await settle(tester);
      expect(player.currentTrack, queue[0]);

      // Changed elsewhere (Next in the full-screen player, a headset), the new one comes in from the right too.
      player.nextTrack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(left(queue[1]), greaterThan(left(queue[0])), reason: 'the next coming in from the right');
      await settle(tester);
      expect(inPill(queue[0]), findsNothing);
    },
  );

  testWidgets("a detail page's name goes up with the page, step for step, however unevenly it is scrolled", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.albums);
    final album = vm.library.albums.first;
    vm.openAlbum(album);
    await settle(tester);
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final barTitle = find.descendant(of: find.byType(OverflowBox), matching: find.text(album.title));
    final finger = await tester.startGesture(tester.getCenter(find.byType(CustomScrollView)));
    // Up to just short of where the bar takes the name over (as it reaches the shade).
    while (barTitle.evaluate().isEmpty && position.pixels < 400) {
      await finger.moveBy(const Offset(0, -10));
      await tester.pump();
    }
    await finger.moveBy(const Offset(0, 20));
    await tester.pump();
    double? inPage, left;
    var checked = 0;
    for (final step in <double>[1, 3, 0.5, 4, 1, 2, 6, 1, 3, 0.5, 5, 2, 1, 4, 3, 1, 2, 7, 1, 3, 2, 5, 1, 2]) {
      await finger.moveBy(Offset(0, -step));
      await tester.pump();
      if (barTitle.evaluate().isEmpty) continue;
      final rect = tester.getRect(barTitle);
      left ??= rect.left;
      if (rect.left != left) break; // shrinking into the bar from here on
      inPage ??= rect.center.dy + position.pixels;
      expect(rect.center.dy + position.pixels, moreOrLessEquals(inPage, epsilon: 0.01), reason: 'step $step');
      checked++;
    }
    await finger.up();
    await settle(tester);
    expect(checked, greaterThan(3), reason: 'the bar took the name over before it shrank');
  });

  testWidgets('a tab page pulled down past its top opens the search; a detail page stretches its artwork', (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final list = find.byType(CustomScrollView);
    final finger = await tester.startGesture(tester.getCenter(list));
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(0, 40));
      await tester.pump();
    }
    expect(vm.isSearchOpen, isFalse, reason: 'not while held');
    await finger.up();
    await settle(tester);
    expect(vm.isSearchOpen, isTrue);
    vm.closeSearch();
    await settle(tester);

    // A short pull only gives.
    await tester.drag(list, const Offset(0, 60));
    await settle(tester);
    expect(vm.isSearchOpen, isFalse);

    vm.openAlbum(vm.library.albums.first);
    await settle(tester);
    final stretch = find.byType(PhoneArtworkStretch);
    final before = tester.getRect(stretch).height;
    final pull = await tester.startGesture(tester.getCenter(find.byType(CustomScrollView)));
    for (var i = 0; i < 5; i++) {
      await pull.moveBy(const Offset(0, 40));
      await tester.pump();
    }
    expect(tester.getRect(find.descendant(of: stretch, matching: find.byType(CoverImage))).height, greaterThan(before));
    for (var i = 0; i < 20; i++) {
      await pull.moveBy(const Offset(0, 40));
      await tester.pump();
    }
    expect(
      tester.getRect(find.descendant(of: stretch, matching: find.byType(CoverImage))).height,
      lessThanOrEqualTo(before * 1.3),
      reason: 'it grows so far and no further',
    );
    await pull.up();
    await tester.pump(const Duration(milliseconds: 50));
    final position = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    expect(position.pixels, lessThan(position.minScrollExtent), reason: 'still springing back');
    await settle(tester);
    await settle(tester);
    expect(vm.isSearchOpen, isFalse, reason: 'a detail page has no search to pull');
    expect(position.pixels, position.minScrollExtent, reason: 'back in place');
    expect(tester.getRect(find.descendant(of: stretch, matching: find.byType(CoverImage))).height, before);

    // Pulled again and let go, the page still answers while it springs back.
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
    await tester.pump(const Duration(milliseconds: 30));
    final track = vm.library.albums.first.tracks.first;
    await tester.tap(find.text(track.title).last);
    await settle(tester);
    expect(vm.player.currentTrack, track, reason: 'a row answers');
    await tester.tap(find.byTooltip(Localizer.get('Back')));
    await settle(tester);
    expect(vm.albums.selectedAlbum, isNull, reason: 'the page lets go');
  });

  testWidgets("a long press on an album's row floats its preview with the whole menu over the page", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    final album = vm.library.albums.first;
    await tester.longPress(find.text(album.title).first);
    await settle(tester);
    for (final key in ['Play', 'Shuffle', 'PlayNext', 'AddToQueue', 'AddToPlaylist', 'GoToArtist']) {
      expect(find.text(Localizer.get(key)), findsOneWidget, reason: key);
    }
    await tester.tap(find.text(Localizer.get('PlayNext')));
    await settle(tester);
    expect(find.text(Localizer.get('Shuffle')), findsNothing, reason: 'closed by the choice');
    expect(vm.player.queueTracks.map((t) => t.album), contains(album.title));
  });

  testWidgets("a tap in a preview's gaps closes it; one on its cover opens the album", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    final album = vm.library.albums.first;
    Finder cover() => find.byWidgetPredicate((w) => w is CoverImage && w.decodeWidth == 640);

    await tester.longPress(find.text(album.title).first);
    await settle(tester);
    await tester.tapAt(tester.getRect(cover()).bottomCenter + const Offset(0, 8));
    await settle(tester);
    expect(find.text(Localizer.get('Shuffle')), findsNothing, reason: 'closed');
    expect(vm.albums.selectedAlbum, isNull);

    await tester.longPress(find.text(album.title).first);
    await settle(tester);
    await tester.tap(cover());
    await settle(tester);
    expect(find.text(Localizer.get('PlayNext')), findsNothing, reason: 'closed');
    expect(vm.albums.selectedAlbum, album);
  });

  testWidgets("a long press's finger slid onto a preview's entry and let go there chooses it", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    final album = vm.library.albums.first;
    final finger = await tester.startGesture(tester.getCenter(find.text(album.title).first));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await settle(tester);
    final entry = find.text(Localizer.get('AddToQueue'));
    expect(entry, findsOneWidget, reason: 'the preview is open under the finger');
    await finger.moveTo(tester.getCenter(entry) + const Offset(0, -30));
    await tester.pump();
    await finger.moveTo(tester.getCenter(entry));
    await tester.pump();
    await finger.up();
    await settle(tester);
    expect(entry, findsNothing, reason: 'closed by the choice');
    expect(vm.player.queueTracks.map((t) => t.album), contains(album.title));
  });

  testWidgets("a computer's detail page keeps its way back over the list, and shrinks its name in beside it", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        for (var i = 1; i <= 40; i++) TestSupport.makeTrack('$i', 'Song $i', album: 'Long Album', trackNumber: i),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    vm.openAlbum(vm.library.albums.single);
    await settle(tester);
    final back = find.byIcon(Icons.arrow_back_rounded);
    final list = find.byType(CustomScrollView);
    expect(
      find.descendant(of: list, matching: back),
      findsNothing,
      reason: 'over the list, not in it',
    );
    // The artwork's glow reaches up past it: the list is there to draw it, under the row, not cut at the row's edge.
    final artwork = find.descendant(of: find.byType(DetailHeader), matching: find.byType(CoverImage));
    expect(tester.getTopLeft(artwork).dy - tester.getTopLeft(list).dy, greaterThanOrEqualTo(PinnedTitleBar.height));
    expect(
      tester.widget<Tooltip>(find.ancestor(of: back, matching: find.byType(Tooltip)).first).message,
      Localizer.get('NavAlbums'),
      reason: 'where it leads',
    );
    // At first only the header's; scrolled, the row's, shrunk beside the way back and level with it.
    final name = find.text('Long Album');
    expect(name, findsOneWidget);
    final big = tester.getRect(name).height;
    final arrowAt = tester.getRect(back);
    await tester.drag(list, const Offset(0, -500));
    await settle(tester);
    expect(tester.getRect(back), arrowAt, reason: 'the way back stays');
    final small = tester.getRect(name.last);
    expect(small.height, lessThan(big * 0.6));
    expect(small.left, closeTo(arrowAt.right + 18, 4), reason: 'beside its button (the icon sits 10 in from its edge)');
    expect(small.center.dy, closeTo(arrowAt.center.dy, 2));
    await tester.tap(back);
    await settle(tester);
    expect(vm.albums.isAlbumDetailOpen, isFalse);
  });

  testWidgets("a detail page's column headers stay at the top of its list while the rows scroll on", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        for (var i = 1; i <= 40; i++) TestSupport.makeTrack('$i', 'Song $i', album: 'Long Album', trackNumber: i),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    vm.openAlbum(vm.library.albums.single);
    await settle(tester);
    final list = find.byType(CustomScrollView);
    final column = find.text(Localizer.get('ColTitle'));
    final at = tester.getTopLeft(column).dy;
    await tester.drag(list, const Offset(0, -900));
    await settle(tester);
    // The list reaches under the row of the way back; they stop under it.
    final top = tester.getTopLeft(list).dy + PinnedTitleBar.height;
    expect(tester.getTopLeft(column).dy, lessThan(at), reason: 'up with the page at first');
    expect(tester.getTopLeft(column).dy, closeTo(top + 12, 12), reason: 'then under the row');
    await tester.drag(list, const Offset(0, -300));
    await settle(tester);
    expect(tester.getTopLeft(column).dy, closeTo(top + 12, 12), reason: 'and there it stays');
    await tester.tap(column);
    await settle(tester);
    expect(tester.getTopLeft(column).dy, closeTo(top + 12, 12));
    expect(
      find.descendant(of: find.byType(TrackSliver), matching: find.byType(SortArrow)),
      findsOneWidget,
      reason: 'they still sort',
    );
  });

  testWidgets("a row brought into view from below the page's top stops under the pinned column headers", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        for (var i = 1; i <= 40; i++) TestSupport.makeTrack('$i', 'Song $i', album: 'Long Album', trackNumber: i),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    vm.openAlbum(vm.library.albums.single);
    await settle(tester);
    final list = find.byType(CustomScrollView);
    await tester.drag(list, const Offset(0, -2000));
    await settle(tester);
    // A row the headers cover, brought into view as the keyboard's or a remote's focus moving up does.
    final headers = find.text(Localizer.get('ColTitle'));
    final under = tester.getBottomLeft(headers).dy;
    final row = [
      for (var i = 1; i <= 40; i++) find.text('Song $i'),
    ].firstWhere((row) => row.evaluate().isNotEmpty && tester.getCenter(row).dy < under);
    await tester.runAsync(
      () => Scrollable.ensureVisible(
        tester.element(row),
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ),
    );
    await settle(tester);
    expect(
      tester.getTopLeft(row).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(headers).dy - 1),
      reason: 'not hidden under the headers',
    );
  });

  testWidgets("a computer's section chosen again in the sidebar brings its page back to the top", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        for (var i = 1; i <= 60; i++) TestSupport.makeTrack('$i', 'Song $i', album: 'Album ${i % 6}', trackNumber: i),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.isSidebarPinned = true; // beside the page, as a tablet's
    await tester.pump();
    for (final (section, name) in [(AppSection.tracks, 'NavTracks'), (AppSection.settings, 'NavSettings')]) {
      vm.navigateTo(section);
      await settle(tester);
      final page = find.byType(section == AppSection.tracks ? CustomScrollView : ListView).last;
      double scrolled() => tester
          .state<ScrollableState>(find.descendant(of: page, matching: find.byType(Scrollable)).first)
          .position
          .pixels;
      await tester.drag(page, const Offset(0, -600));
      await settle(tester);
      expect(scrolled(), greaterThan(0), reason: '$section scrolled');
      // The sidebar's, before the page's.
      await tester.tap(find.text(Localizer.get(name)).first);
      await settle(tester);
      expect(scrolled(), 0, reason: '$section back at its top');
    }
  });

  testWidgets("the rows and tiles follow what plays, not the rest of the player (its volume)", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final built = <String, int>{};
    vm.player.playQueue(vm.library.tracks);
    await tester.runAsync(vm.player.pause);
    for (final (section, item) in [(AppSection.tracks, '_TableRow'), (AppSection.albums, 'CoverFlightSource')]) {
      vm.navigateTo(section);
      await settle(tester);
      expect(find.byWidgetPredicate((w) => '${w.runtimeType}' == item), findsWidgets, reason: 'what is counted');
      debugOnRebuildDirtyWidget = (element, _) =>
          built.update(element.widget.runtimeType.toString(), (n) => n + 1, ifAbsent: () => 1);
      built.clear();
      vm.player.setVolume(vm.player.volume - 5);
      await tester.pump();
      debugOnRebuildDirtyWidget = null;
      expect(built[item] ?? 0, 0, reason: '$section: a volume change');
    }
  });

  testWidgets("a scrolled table or grid builds only the rows and tiles that come into view", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        for (var a = 1; a <= 40; a++)
          for (var t = 1; t <= 3; t++) TestSupport.makeTrack('$a-$t', 'Song $a.$t', album: 'Album $a', trackNumber: t),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    final built = <String, int>{};
    debugOnRebuildDirtyWidget = (element, _) =>
        built.update(element.widget.runtimeType.toString(), (n) => n + 1, ifAbsent: () => 1);
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    // A table's rows come in one by one; a grid's six tiles at once (before the fix: 96 rows and 195 tiles).
    for (final (section, item, per, most) in [
      (AppSection.tracks, '_TableRow', 52.0, 20),
      (AppSection.albums, 'CoverFlightSource', 250.0, 40),
    ]) {
      vm.navigateTo(section);
      await settle(tester);
      expect(find.byWidgetPredicate((w) => '${w.runtimeType}' == item), findsWidgets, reason: 'what is counted');
      built.clear();
      // Ten small steps, a row's or a tile row's worth in all.
      final finger = await tester.startGesture(tester.getCenter(find.byType(CustomScrollView).first));
      for (var i = 0; i < 10; i++) {
        await finger.moveBy(Offset(0, -per / 10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      expect(built[item] ?? 0, lessThan(most), reason: '$section: not every one at every step');
    }
  });

  testWidgets("an artist opened again starts at the top; one come back to from its album keeps its place", (
    tester,
  ) async {
    for (final size in const [Size(1400, 900), Size(400, 860)]) {
      final vm = await pumpApp(tester, size, () async {
        final library = createLibrary([
          for (var a = 1; a <= 6; a++)
            for (var t = 1; t <= 8; t++)
              TestSupport.makeTrack('$a-$t', 'Song $a.$t', artist: 'Miles Davis', album: 'Album $a', trackNumber: t),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      double scrolled() => tester
          .state<ScrollableState>(
            find.descendant(of: find.byType(CustomScrollView).first, matching: find.byType(Scrollable)).first,
          )
          .position
          .pixels;
      final artist = vm.library.artists.single;
      vm.navigateTo(AppSection.artists);
      await settle(tester);
      vm.openArtist(artist);
      await settle(tester);
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -400));
      await settle(tester);
      final place = scrolled();
      expect(place, greaterThan(0));

      // To one of its albums and Back: where it was.
      vm.openAlbum(vm.library.albums.first);
      await settle(tester);
      vm.albums.closeAlbumDetail();
      await settle(tester);
      expect(vm.artists.isArtistDetailOpen, isTrue);
      expect(scrolled(), closeTo(place, 1), reason: '$size: come back to');

      // Closed, and opened again: at its top.
      vm.artists.closeArtistDetail();
      await settle(tester);
      vm.openArtist(artist);
      await settle(tester);
      expect(scrolled(), 0, reason: '$size: opened anew');
    }
  });

  testWidgets("a computer's window with nothing playing comes to rest: nothing animates on its own", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    await tester.runAsync(vm.player.pause);
    // Fails with a timeout while anything still asks for frames.
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets("a cover flying across the screen is blurred along its way, and sharp as it slows to land", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        for (var a = 1; a <= 40; a++) TestSupport.makeTrack('$a', 'Song $a', album: 'Album $a'),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.isSidebarPinned = true; // beside the page, as a tablet's
    await tester.pump();
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    final blur = find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_MotionBlur');
    int copies() {
      var layers = 0;
      expect(
        blur,
        paints..everything((method, arguments) {
          if (method == #saveLayer) layers++;
          return true;
        }),
      );
      return layers == 0 ? 1 : layers - 1; // the copies' own layers, in the one that holds them
    }

    // The tile furthest from the page's artwork, at the top left, of those wholly on show.
    final page = tester.getRect(find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_Content'));
    bool shown(Element element) {
      final box = element.renderObject as RenderBox;
      return page.contains((box.localToGlobal(Offset.zero) & box.size).bottomRight);
    }

    final tiles = find.byType(CoverFlightSource).evaluate().where(shown).toList()
      ..sort(
        (a, b) => (b.renderObject as RenderBox)
            .localToGlobal(Offset.zero)
            .distance
            .compareTo((a.renderObject as RenderBox).localToGlobal(Offset.zero).distance),
      );
    await tester.tap(find.byElementPredicate((element) => element == tiles.first));
    // Frame by frame at 60 fps, from its first (the page's own), while it flies.
    final frames = <int>[];
    await tester.pump();
    while (blur.evaluate().isNotEmpty && frames.length < 60) {
      frames.add(copies());
      await tester.pump(const Duration(milliseconds: 17));
    }
    expect(frames.reduce(math.max), greaterThan(4), reason: 'at full speed: copies along the way ($frames)');
    expect(frames.first, 1, reason: 'setting off: one sharp cover');
    // The last frame's step depends on where it falls in the flight: at most a couple of copies, a few pixels apart.
    expect(frames.last, lessThanOrEqualTo(2), reason: 'all but landed: (nearly) one sharp cover ($frames)');
    await settle(tester);
    expect(blur, findsNothing);
  });

  testWidgets("an album opened on an artist's page shows at once, as does that page back from it, the cover flying", (
    tester,
  ) async {
    for (final size in [const Size(400, 860), const Size(1400, 900)]) {
      final vm = await pumpApp(tester, size);
      final artist = vm.library.artists.firstWhere((a) => a.name == 'Miles Davis');
      final album = artist.albums.single;
      vm.openArtist(artist);
      await settle(tester);

      // Another tab's page, yet neither the tabs' slide nor a fade: the cover's flight is the way there.
      vm.openAlbum(album);
      await tester.pump();
      expect(find.byType(ArtistDetail), findsNothing, reason: "$size: the artist's page doesn't stay to go out");
      final opened = tester.getTopLeft(find.byType(AlbumDetail));
      await settle(tester);
      expect(tester.getTopLeft(find.byType(AlbumDetail)), opened, reason: '$size: in its place from the first frame');

      expect(vm.tryNavigateBack(), isTrue);
      await tester.pump();
      expect(vm.artists.isArtistDetailOpen, isTrue);
      expect(find.byType(AlbumsPage), findsNothing, reason: '$size: the Albums tab, its page closed, never shows');
      expect(
        find.byWidgetPredicate((w) => w is CoverFlightSource && w.tag == 'album:${album.id}'),
        findsOneWidget,
        reason: "$size: the cover's one place to land is the artist page's tile",
      );
      await settle(tester);
    }
  });

  testWidgets('leaving the list while a cover still flies back to it is no error, and the cover shows again', (
    tester,
  ) async {
    for (final size in const [Size(1400, 900), Size(400, 860)]) {
      final vm = await pumpApp(tester, size);
      vm.navigateTo(AppSection.albums);
      await settle(tester);
      await tester.tap(find.byWidgetPredicate((w) => w is CoverFlightSource && w.tag.startsWith('album:')).first);
      await settle(tester);
      expect(vm.albums.isAlbumDetailOpen, isTrue);

      vm.tryNavigateBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60)); // on its way
      vm.navigateTo(AppSection.tracks);
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 60));
        expect(tester.takeException(), isNull, reason: '$size');
      }

      vm.navigateTo(AppSection.albums);
      await settle(tester);
      final hidden = find.descendant(
        of: find.byType(CoverFlightSource),
        matching: find.byWidgetPredicate((w) => w is Opacity && w.opacity == 0),
      );
      expect(hidden, findsNothing, reason: '$size: no tile left waiting for its cover');
    }
  });

  testWidgets("a cover is in flight from the frame its page opens or closes in, so nothing shows through first", (
    tester,
  ) async {
    final flying = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_MotionBlur', skipOffstage: false);
    Finder albumCover() => find.byWidgetPredicate((w) => w is CoverFlightSource && w.tag.startsWith('album:'));
    // A phone's album opened on its artist's page (another tab), a computer's from the Albums tab itself.
    for (final (size, section) in [
      (const Size(400, 860), AppSection.artists),
      (const Size(1400, 900), AppSection.albums),
    ]) {
      final vm = await pumpApp(tester, size);
      vm.navigateTo(section);
      if (section == AppSection.artists) vm.openArtist(vm.library.artists.firstWhere((a) => a.name == 'Miles Davis'));
      await settle(tester);
      await tester.tap(albumCover().first);
      await tester.pump();
      expect(find.byType(AlbumDetail), findsOneWidget);
      expect(flying, findsOneWidget, reason: '$size: flying in from the first frame');
      await settle(tester);
      expect(flying, findsNothing);

      expect(vm.tryNavigateBack(), isTrue);
      await tester.pump();
      expect(find.byType(AlbumDetail), findsNothing);
      expect(flying, findsOneWidget, reason: '$size: flying back from the first frame');
      await settle(tester);
      expect(flying, findsNothing);
    }
  });

  testWidgets("an album's title and buttons come on as the cover flying into its artwork lands", (tester) async {
    for (final size in [const Size(400, 860), const Size(1400, 900)]) {
      final vm = await pumpApp(tester, size);
      vm.navigateTo(AppSection.albums);
      await settle(tester);
      double shown() => tester
          .widget<AnimatedOpacity>(
            find.descendant(of: find.byType(CoverFlightAfter), matching: find.byType(AnimatedOpacity)).first,
          )
          .opacity;

      await tester.tap(find.byWidgetPredicate((w) => w is CoverFlightSource && w.tag.startsWith('album:')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(shown(), 0, reason: '$size: out of sight while the cover flies past');
      await settle(tester);
      expect(shown(), 1);

      // Back and in again without a flight (from the search, a link): there at once.
      expect(vm.tryNavigateBack(), isTrue);
      await settle(tester);
      vm.openAlbum(vm.library.albums.first);
      await tester.pump();
      expect(shown(), 1);
      await settle(tester);
    }
  });

  testWidgets("an album opened on its artist's page keeps the artist's picture in its place until its cover lands", (
    tester,
  ) async {
    for (final size in [const Size(400, 860), const Size(1400, 900)]) {
      final vm = await pumpApp(tester, size);
      final artist = vm.library.artists.firstWhere((a) => a.name == 'Miles Davis')..picturePath = '/pictures/miles.jpg';
      vm.openArtist(artist);
      await settle(tester);
      final picture = find.descendant(
        of: find.descendant(of: find.byType(AlbumDetail), matching: find.byType(CoverFlightTarget)),
        matching: find.byWidgetPredicate((w) => w is CoverImage && w.path == artist.picturePath),
      );

      await tester.tap(find.byWidgetPredicate((w) => w is CoverFlightSource && w.tag.startsWith('album:')).first);
      await tester.pump();
      expect(picture, findsOneWidget, reason: "$size: the artist's picture, where the album's cover flies in");
      await settle(tester);
      expect(picture, findsNothing, reason: "$size: the album's artwork, once its cover has landed");
    }
  });

  testWidgets("a computer's queue card is about as far in from the page's bottom as from its sides; the lyrics scroll to "
      'its edge', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    vm.player.isQueueOpen = true;
    await settle(tester);
    final page = tester.getRect(find.byType(QueueLyricsPanel));
    final frame = tester.getRect(
      find.descendant(of: find.byType(QueueLyricsPanel), matching: find.byType(GlassCard)).first,
    );
    expect(frame.left - page.left, 30);
    expect(page.bottom - frame.bottom, 24);
    // Its sides' space is inside the scrolling, so the scrollbar is at the frame's edge, as the queue's at the divider.
    expect(tester.getRect(find.byType(LyricsView)).right, frame.right);
  });

  testWidgets("over the queue or the lyrics the phone's player keeps Play and how far the song is in its top row, and "
      'gives the title the rest', (tester) async {
    AppPlatform.forTesting(system: 'android');
    final vm = await pumpApp(tester, const Size(400, 860));
    Finder named(String type) => find.byWidgetPredicate((widget) => '${widget.runtimeType}' == type);
    final row = named('_NowPlayingRow');
    final play = find.descendant(of: row, matching: find.byType(PlayButton));
    await tester.runAsync(() async {
      vm.player.playQueue(vm.library.tracks);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    vm.openNowPlaying();
    await settle(tester);
    for (final tab in [NowPlayingTab.queue, NowPlayingTab.lyrics]) {
      vm.nowPlayingTab = tab;
      await settle(tester);
      expect(play, findsOneWidget, reason: '$tab');
      expect(
        find.descendant(of: row, matching: find.byType(SongProgressLine)),
        findsOneWidget,
        reason: '$tab',
      );
      // As in the mini player: no heart or menu beside it (they are on the track's own page).
      expect(
        find.descendant(of: row, matching: find.byType(FavoriteCurrentButton)),
        findsNothing,
        reason: '$tab',
      );
      expect(
        find.descendant(of: row, matching: find.byType(TrackMenu)),
        findsNothing,
        reason: '$tab',
      );
    }
    expect(vm.player.isPlaying, isTrue);
    await tester.tap(play);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await settle(tester);
    expect(vm.player.isPlaying, isFalse);
  });

  testWidgets("a phone's player keeps one edge for the cover, the title, the seek bar and its times", (tester) async {
    AppPlatform.forTesting(system: 'android');
    final vm = await pumpApp(tester, const Size(400, 860));
    Finder named(String type) => find.byWidgetPredicate((widget) => '${widget.runtimeType}' == type);
    await tester.runAsync(() async {
      vm.player.playQueue(vm.library.tracks);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    vm.openNowPlaying();
    await settle(tester);
    await tester.pump(const Duration(seconds: 1)); // the cover's spring as the music plays
    final page = named('_TrackTab');
    final cover = tester.getRect(find.descendant(of: page, matching: find.byType(CoverImage)).first);
    final title = tester.getRect(find.descendant(of: page, matching: find.text(vm.player.nowPlayingTitle)));
    final slider = tester.getRect(find.byType(Slider));
    // The times under the track (not the one over the knob while it is held).
    final times = [
      for (final element in find.descendant(of: find.byType(SeekBar), matching: find.byType(Text)).evaluate())
        tester.getRect(find.byWidget(element.widget)),
    ].where((rect) => rect.top >= slider.bottom).toList()..sort((a, b) => a.left.compareTo(b.left));
    final elapsed = times.first;
    expect(cover.left, 24);
    expect(title.left, 24);
    expect(slider.left + SeekBar.inset, 24, reason: "the track's start");
    expect(elapsed.left, 24);
    expect(400 - cover.right, 24);
    expect(400 - (slider.right - SeekBar.inset), 24, reason: "the track's end");
    expect(400 - times.last.right, 24, reason: 'the length, under the end');
    // The heart beside the title and the artist under it, in the middle of their height, ending at the edge.
    final artist = tester.getRect(find.descendant(of: page, matching: find.text(vm.player.nowPlayingArtist)));
    final heart = tester.getRect(find.descendant(of: page, matching: find.byType(HeartIcon)));
    expect((heart.center.dy - (title.top + artist.bottom) / 2).abs(), lessThan(2));
    expect(400 - heart.right, moreOrLessEquals(24, epsilon: 1));
    expect(artist.top, greaterThanOrEqualTo(title.bottom));
    expect(title.right, lessThan(heart.left));
  });

  testWidgets("a phone's ⋮ sheet opens its album from its top; the player's Playing from leads back to the album", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    final row = find.ancestor(of: find.text('Kind of Blue').first, matching: find.byType(InkWell)).first;
    await tester.tap(find.descendant(of: row, matching: find.byTooltip(Localizer.get('TipMore'))));
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Kind of Blue')));
    await settle(tester);
    expect(vm.albums.selectedAlbum?.title, 'Kind of Blue');
    expect(find.byType(BottomSheet), findsNothing);

    // Played from its page, the player says so and leads back there.
    vm.albums.playAlbum();
    vm.navigateTo(AppSection.tracks);
    vm.openNowPlaying();
    await settle(tester);
    await tester.tap(find.descendant(of: find.byType(NowPlayingPage), matching: find.text('Kind of Blue')));
    await settle(tester);
    expect(vm.isNowPlayingOpen, isFalse);
    expect((vm.selectedSection, vm.albums.selectedAlbum?.title), (AppSection.albums, 'Kind of Blue'));
  });

  testWidgets("a phone player's tags open what is known of the track, and its queue saves as a playlist", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    await settle(tester);
    // The mini player has its line of how far the song has played.
    expect(
      find.descendant(
        of: find.byWidgetPredicate((w) => '${w.runtimeType}' == '_MiniPlayer'),
        matching: find.byType(SongProgressLine),
      ),
      findsOneWidget,
    );
    await tester.tap(find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(PlayerTags)));
    await settle(tester);
    expect(find.text(Localizer.get('SignalPath')), findsOneWidget);
    expect(find.textContaining(Localizer.format('SignalSource', ['FLAC'])), findsOneWidget);
    await tester.tapAt(const Offset(200, 40));
    await settle(tester);

    vm.nowPlayingTab = NowPlayingTab.queue;
    await settle(tester);
    await tester.tap(find.byTooltip(Localizer.get('SaveQueueAsPlaylist')));
    await settle(tester);
    expect(find.text(Localizer.get('PlaylistNew')), findsOneWidget, reason: "the playlist dialog's way to a new one");
  });

  testWidgets(
    "an album's label lists the label's albums; an artist's page starts with its albums, however much was played",
    (tester) async {
      Track labelled(String id, String title, String album, String label) => Track(
        id: id,
        title: title,
        artist: 'Miles Davis',
        album: album,
        filePath: '/music/$id.flac',
        duration: const Duration(minutes: 4),
        details: TrackDetails(label: label),
      );
      final vm = await pumpApp(tester, const Size(400, 860), () async {
        final library = createLibrary([
          labelled('1', 'So What', 'Kind of Blue', 'Columbia'),
          labelled('2', 'Milestones', 'Milestones', 'Columbia'),
          labelled('3', 'Tutu', 'Tutu', 'Warner'),
        ]);
        library.initialize();
        library.recordPlay('3');
        return createMainViewModel(library);
      });
      vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
      await settle(tester);
      await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -600));
      await settle(tester);
      await tester.tap(find.text('Columbia'));
      await settle(tester);
      final sheet = find.byType(BottomSheet);
      expect(find.descendant(of: sheet, matching: find.text('Milestones')), findsOneWidget);
      expect(find.descendant(of: sheet, matching: find.text('Tutu')), findsNothing);
      await tester.tap(find.descendant(of: sheet, matching: find.text('Milestones')));
      await settle(tester);
      expect(vm.albums.selectedAlbum?.title, 'Milestones');

      vm.openArtistByName('Miles Davis');
      await settle(tester);
      final albums = find.text(Localizer.get('LabelAlbums'));
      expect(albums, findsOneWidget);
      expect(
        tester.getTopLeft(find.text(Localizer.get('LabelAllTracks'))).dy,
        greaterThan(tester.getTopLeft(albums).dy),
        reason: 'the albums right under the header, the played track only in All tracks',
      );
    },
  );

  testWidgets("a phone's long list has a thumb while it scrolls, which takes it along and names where it is", (
    tester,
  ) async {
    final vm = await pumpLongAlbum(tester);
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final thumb = find.descendant(of: find.byType(FastScroller), matching: find.byType(GestureDetector)).last;
    bool shown() =>
        tester
            .widget<AnimatedOpacity>(
              find.descendant(of: find.byType(FastScroller), matching: find.byType(AnimatedOpacity)),
            )
            .opacity ==
        1;
    expect(shown(), isFalse, reason: 'still: none');
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -300));
    await tester.pump();
    expect(shown(), isTrue);
    final bar = tester.getRect(find.descendant(of: thumb, matching: find.byType(Container)));
    expect(
      tester.getRect(find.byType(FastScroller)).right - bar.right,
      lessThan(5),
      reason: "at the screen's edge, not under the rows' ⋮",
    );
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
    final gesture = await tester.startGesture(tester.getCenter(thumb));
    final grabbed = tester.getTopLeft(thumb).dy;
    // It follows the finger, step by step, rather than running ahead of it.
    for (var step = 1; step <= 4; step++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      expect(tester.getTopLeft(thumb).dy, moreOrLessEquals(grabbed + 20.0 * step, epsilon: 1), reason: 'step $step');
    }
    await gesture.moveBy(const Offset(0, 400));
    await tester.pump();
    expect(scroll.pixels, greaterThan(scroll.maxScrollExtent * 0.5));
    expect(find.text('T'), findsOneWidget, reason: "the bubble: the titles' letter there");
    // At either end the bubble stays whole inside the thumb's area (whose edge the thumb is at then), rather than cut
    // off there.
    // The circle: the letter's box and the 10 px around it.
    Rect bubble() => tester
        .getRect(find.descendant(of: find.byType(FastScroller), matching: find.byType(FittedBox)).first)
        .inflate(10);
    await gesture.moveBy(const Offset(0, 2000));
    await tester.pump();
    expect(bubble().bottom, lessThanOrEqualTo(tester.getRect(thumb).bottom), reason: 'at the bottom');
    await gesture.moveBy(const Offset(0, -4000));
    await tester.pump();
    expect(bubble().top, greaterThanOrEqualTo(tester.getRect(thumb).top), reason: 'at the top');
    await gesture.up();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));
    expect(shown(), isFalse, reason: 'gone a moment after');
  });

  testWidgets("a computer's track table has a Plays column that sorts the most played first", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.isSidebarPinned = true;
    vm.library.recordPlay('2');
    vm.library.recordPlay('2');
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final header = find.text(Localizer.get('ColPlays'));
    expect(header, findsOneWidget);
    await tester.tap(header);
    await settle(tester);
    expect(vm.tracks.sortField, TrackSortField.plays);
    expect(vm.tracks.tracks.first.title, 'Blue in Green');
    expect(find.descendant(of: find.byType(TrackSliver), matching: find.text('2')), findsOneWidget);
  });

  testWidgets("Play next wears the queue's list with ▶ first, in an album's header and in a row's sheet", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
    await settle(tester);
    final header = find.descendant(of: find.byType(DetailHeader), matching: find.byTooltip(Localizer.get('PlayNext')));
    expect(find.descendant(of: header, matching: find.byType(PlayNextIcon)), findsOneWidget);

    await tester.tap(find.byTooltip(Localizer.get('TipMore')).at(1)); // the first row's
    await settle(tester);
    final entry = find.ancestor(of: find.text(Localizer.get('PlayNext')), matching: find.byType(Row)).first;
    expect(find.descendant(of: entry, matching: find.byType(PlayNextIcon)), findsOneWidget);
  });

  testWidgets("a phone's mini player and navigation span the screen's width, down to its bottom edge", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    final bars = tester.getRect(find.byWidgetPredicate((widget) => widget.runtimeType.toString() == '_BottomBars'));
    expect((bars.left, bars.right, bars.bottom), (0, 400, 860));
    final mini = tester.getRect(find.text(vm.player.nowPlayingTitle).last);
    final nav = tester.getRect(find.text(Localizer.get('NavAlbums')));
    expect(mini.bottom, lessThan(nav.top), reason: 'the mini player over the navigation');
    expect(bars.top, lessThan(mini.top));
  });

  testWidgets("a phone's full-screen player scrolls a title too long for it, after a pause; a short one stands still", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'A title far too long for one line of the player', album: 'Long'),
        TestSupport.makeTrack('2', 'Short', album: 'Long', trackNumber: 2),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.player.playQueue(vm.library.tracks);
    vm.openNowPlaying();
    await settle(tester);
    final title = find.descendant(of: find.byType(NowPlayingPage), matching: find.byType(ScrollingText));
    final moving = find.descendant(of: title, matching: find.byType(CustomPaint));
    // How far the line has slid, as its painter draws it.
    double shift() => (tester.widget<CustomPaint>(moving.first).painter! as dynamic).shift as double;
    expect(shift(), 0, reason: 'it waits first');
    await tester.pump(ScrollingText.pause);
    await tester.pump(const Duration(milliseconds: 500));
    expect(shift(), greaterThan(0), reason: 'on its way');

    vm.player.nextTrack();
    await settle(tester);
    await tester.pump(ScrollingText.pause * 2);
    expect(moving, findsNothing, reason: 'a title that fits stands still');
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets("a phone's tab page has its title, its sort and its rows' pictures at one edge", (tester) async {
    AppPlatform.forTesting(system: 'android');
    final vm = await pumpApp(tester, const Size(400, 860));
    for (final (section, name) in [
      (AppSection.artists, 'NavArtists'),
      (AppSection.albums, 'NavAlbums'),
      (AppSection.tracks, 'NavTracks'),
    ]) {
      vm.navigateTo(section);
      await settle(tester);
      // The big title, not the tab's label.
      final title = tester.getRect(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is Text &&
                  widget.data == Localizer.get(name) &&
                  (widget.style?.fontSize ?? 0) >= FontSizes.phonePage,
            )
            .first,
      );
      final sort = tester.getRect(find.byType(SortButtons));
      final picture = tester.getRect(find.byType(CoverImage).first);
      expect(title.left, PhoneChrome.edge, reason: '$section title');
      expect(sort.left, PhoneChrome.edge, reason: '$section sort');
      expect(picture.left, PhoneChrome.edge, reason: '$section picture');
    }
  });

  testWidgets("a computer's pinned sidebar collapses to its icons beside the pin, the page following, and back", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final collapse = find.byTooltip(Localizer.get('CollapseSidebar'));
    expect(collapse, findsNothing, reason: 'not while unpinned');
    vm.isSidebarPinned = true;
    await settle(tester);
    final sidebar = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_Sidebar');
    final label = find.descendant(of: sidebar, matching: find.text(Localizer.get('NavAlbums')));
    expect(label, findsOneWidget);
    final pageAt = tester.getTopLeft(find.byType(TabPageList)).dx;

    await tester.tap(collapse);
    await settle(tester);
    expect(vm.isSidebarCollapsed, isTrue);
    expect(label, findsNothing, reason: 'icons alone, the names in their tooltips');
    expect(find.descendant(of: sidebar, matching: find.byTooltip(Localizer.get('NavAlbums'))), findsOneWidget);
    expect(tester.getTopLeft(find.byType(TabPageList)).dx, moreOrLessEquals(pageAt - (232 - 68), epsilon: 1));
    expect(vm.library.getPreference('sidebar_collapsed'), '1');

    await tester.tap(find.byTooltip(Localizer.get('ExpandSidebar')));
    await settle(tester);
    expect(label, findsOneWidget);
    expect(tester.getTopLeft(find.byType(TabPageList)).dx, moreOrLessEquals(pageAt, epsilon: 1));

    // Unpinned it comes out whole, whatever was chosen; and without the button.
    vm.isSidebarCollapsed = true;
    vm.isSidebarPinned = false;
    await settle(tester);
    expect(collapse, findsNothing);
    expect(find.byTooltip(Localizer.get('ExpandSidebar')), findsNothing);
  });

  testWidgets(
    "a computer's sidebar is out of sight until the mouse comes to the window's left edge; the page follows it "
    'out and back',
    (tester) async {
      final vm = await pumpApp(tester, const Size(1400, 900));
      vm.navigateTo(AppSection.albums);
      await settle(tester);
      Finder named(String type) => find.byWidgetPredicate((widget) => '${widget.runtimeType}' == type);
      Rect sidebar() => tester.getRect(named('_Sidebar'));
      double page() => tester.getRect(named('_Content')).left;
      expect(sidebar().right, lessThanOrEqualTo(0), reason: 'out of sight');
      expect(page(), WideLayout.gap);
      expect(named('_EdgeHint'), findsOneWidget);

      // From over the player bar, where no tile is to light up.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(700, 870));
      addTearDown(mouse.removePointer);
      final built = <String>[];
      debugOnRebuildDirtyWidget = (element, _) => built.add('${element.widget.runtimeType}');
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      await mouse.moveTo(const Offset(3, 400));
      await settle(tester);
      expect(sidebar().left, WideLayout.gap);
      expect(page(), sidebar().right + WideLayout.gap, reason: 'the page follows its edge');
      expect(built, isNot(contains('_DesktopTile')), reason: 'the tiles laid out again, not built');

      // Over it, it stays; a moment after the mouse leaves it, it goes, and the page with it.
      await mouse.moveTo(const Offset(100, 400));
      await tester.pump(const Duration(seconds: 1));
      expect(sidebar().left, WideLayout.gap);
      await mouse.moveTo(const Offset(800, 400));
      await tester.pump(const Duration(milliseconds: 200));
      expect(sidebar().left, WideLayout.gap, reason: 'not at once');
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      expect(sidebar().right, lessThanOrEqualTo(0));
      expect(page(), WideLayout.gap);
    },
  );

  testWidgets(
    "the chevron at a computer's left edge hops now and then until the sidebar has been out, then keeps still",
    (tester) async {
      final vm = await pumpApp(tester, const Size(1400, 900));
      expect(vm.hasOpenedSidebar, isFalse);
      // Its first hop, a moment after the start.
      await tester.pump(const Duration(milliseconds: 1600));
      expect(tester.hasRunningAnimations, isTrue, reason: 'hopping');
      await tester.pump(const Duration(seconds: 2));

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(700, 870));
      addTearDown(mouse.removePointer);
      await mouse.moveTo(const Offset(3, 400));
      await settle(tester);
      expect(vm.hasOpenedSidebar, isTrue);
      expect(vm.library.getPreference('sidebar_opened'), '1', reason: 'for good');
      await mouse.moveTo(const Offset(800, 400));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);
      // Found: no more hops.
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.hasRunningAnimations, isFalse, reason: 'still at ${i * 100} ms');
      }
    },
  );

  testWidgets("a computer's sidebar pin keeps it out beside the page", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    Finder named(String type) => find.byWidgetPredicate((widget) => '${widget.runtimeType}' == type);
    Rect sidebar() => tester.getRect(named('_Sidebar'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 870));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(const Offset(3, 400));
    await settle(tester);

    await tester.tap(find.byTooltip(Localizer.get('PinSidebar')));
    await settle(tester);
    expect(vm.isSidebarPinned, isTrue);
    await mouse.moveTo(const Offset(800, 400));
    await tester.pump(const Duration(seconds: 2));
    expect(sidebar().left, WideLayout.gap, reason: 'pinned, it stays');
    expect(tester.getRect(named('_Content')).left, sidebar().right + WideLayout.gap);
    expect(named('_EdgeHint'), findsNothing);

    // Unpinned under the mouse, it stays out until the mouse leaves it.
    await mouse.moveTo(const Offset(100, 400));
    await tester.tap(find.byTooltip(Localizer.get('UnpinSidebar')));
    await tester.pump(const Duration(seconds: 1));
    expect(vm.isSidebarPinned, isFalse);
    expect(sidebar().left, WideLayout.gap);
    await mouse.moveTo(const Offset(800, 400));
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(sidebar().right, lessThanOrEqualTo(0));
  });

  testWidgets("a tablet's sidebar stays beside the page, with no pin", (tester) async {
    AppPlatform.forTesting(system: 'android');
    await pumpApp(tester, const Size(1400, 900));
    expect(find.byType(WideLayout), findsOneWidget);
    final sidebar = tester.getRect(find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_Sidebar'));
    expect(sidebar.left, WideLayout.gap);
    expect(find.byTooltip(Localizer.get('PinSidebar')), findsNothing);
    expect(find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_EdgeHint'), findsNothing);
  });

  testWidgets("a computer's player bar is there while nothing plays, with its volume and its way to other devices", (
    tester,
  ) async {
    final hub = FakeRemoteHub();
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final vm = (await tester.runAsync(() async {
      final vm = await createWithServer();
      final session = await signedInSession(vm.library);
      final remote = RemoteClient(session, connector: hub.connect);
      final withRemote = createMainViewModel(vm.library, null, session, remote);
      remote.configure(id: 'pc', name: '', kind: DeviceKind.desktop, enabled: true);
      await until(() => remote.isConnected);
      hub.devices([('tv', 'TV', DeviceKind.tv)]);
      await pumpEventQueue();
      return withRemote;
    }))!;
    await tester.pumpWidget(WiretuneApp(vm: vm));
    await settle(tester);
    final bar = find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_PlayerBar');
    expect(vm.player.queueItems, isEmpty);
    expect(bar, findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byType(VolumeButton)), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byType(DevicesButton)), findsOneWidget);
    expect(find.byType(DevicesButton), findsOneWidget, reason: 'the bar\'s alone, none in the header');
  });

  testWidgets("a width that changes lays a page's tiles and rows out again, without building them again", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    final built = <String>[];
    debugOnRebuildDirtyWidget = (element, _) => built.add('${element.widget.runtimeType}');
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    Future<void> show(void Function() open) async {
      open();
      await settle(tester);
    }

    for (final (page, open) in <(String, void Function())>[
      ('_DesktopTile', () => vm.navigateTo(AppSection.albums)),
      ('_TableRow', () => vm.navigateTo(AppSection.tracks)),
      ('_QueueRow', () => vm.player.isQueueOpen = true),
    ]) {
      await show(open);
      final before = tester.getSize(find.byWidgetPredicate((widget) => '${widget.runtimeType}' == page).first);
      built.clear();
      tester.view.physicalSize = const Size(1406, 900);
      await tester.pump();
      expect(built, isNot(contains(page)), reason: '$page: built again');
      final after = tester.getSize(find.byWidgetPredicate((widget) => '${widget.runtimeType}' == page).first);
      expect(after.width, greaterThan(before.width), reason: '$page: laid out again');
      tester.view.physicalSize = const Size(1400, 900);
      await tester.pump();
    }
  });

  testWidgets("as in a computer's own apps, the mouse is an arrow over buttons and a hand only over links", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    // The cursor the mouse takes there: the innermost region's that says one.
    MouseCursor cursorAt(Finder finder) {
      final result = HitTestResult();
      RendererBinding.instance.hitTestInView(result, tester.getCenter(finder.first), tester.view.viewId);
      for (final entry in result.path) {
        if (entry.target case final RenderMouseRegion region when region.cursor != MouseCursor.defer) {
          return region.cursor;
        }
      }
      return SystemMouseCursors.basic;
    }

    for (final control in [find.byType(PlayButton), find.byIcon(Icons.skip_next_rounded), find.byType(SeekBar)]) {
      expect(cursorAt(control), SystemMouseCursors.basic, reason: '$control');
    }
    expect(cursorAt(find.byType(LinkText)), SystemMouseCursors.click);
  });

  testWidgets(
    "a computer's queue row moves by its ≡ at the right end, and has its × but no arrows; a TV's has arrows",
    (tester) async {
      final vm = await pumpApp(tester, const Size(1400, 900));
      vm.player.playQueue(vm.library.tracks);
      vm.player.isQueueOpen = true;
      await settle(tester);
      final panel = find.byType(QueueLyricsPanel);
      final titles = [for (final item in vm.player.queueItems) item.track.title];
      final handles = find.descendant(of: panel, matching: find.byIcon(Icons.drag_handle_rounded));
      expect(handles, findsNWidgets(titles.length));
      expect(find.descendant(of: panel, matching: find.byIcon(Icons.drag_indicator_rounded)), findsNothing);
      expect(find.descendant(of: panel, matching: find.byTooltip(Localizer.get('MoveUp'))), findsNothing);
      expect(find.descendant(of: panel, matching: find.byTooltip(Localizer.get('TipRemoveFromQueue'))), findsWidgets);
      // The handle is the row's last thing, right of its ×.
      final row = find.ancestor(of: handles.at(1), matching: find.byType(InkWell)).first;
      final remove = find.descendant(of: row, matching: find.byTooltip(Localizer.get('TipRemoveFromQueue')));
      expect(tester.getCenter(handles.at(1)).dx, greaterThan(tester.getCenter(remove).dx));

      // Dragged at once, no long press first: the third goes above the second.
      final drag = await tester.startGesture(tester.getCenter(handles.at(2)));
      for (var i = 0; i < 10; i++) {
        await drag.moveBy(const Offset(0, -6));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await settle(tester);
      expect(
        [for (final item in vm.player.queueItems) item.track.title],
        [titles[0], titles[2], titles[1], ...titles.skip(3)],
      );

      AppPlatform.forTesting(tv: true);
      await pumpApp(tester, const Size(1400, 900)).then((tv) async {
        tv.player.playQueue(tv.library.tracks);
        tv.player.isQueueOpen = true;
        await settle(tester);
      });
      expect(find.descendant(of: panel, matching: find.byIcon(Icons.drag_handle_rounded)), findsNothing);
      expect(find.descendant(of: panel, matching: find.byTooltip(Localizer.get('MoveUp'))), findsWidgets);
    },
  );

  testWidgets(
    "an album's page ends with its label and its ℗ line, as its tracks give them; without them, with nothing",
    (tester) async {
      final vm = await pumpApp(tester, const Size(400, 860), () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'The Seed', album: 'Phrenology')
            ..details = const TrackDetails(copyright: '℗ 2002 UMG Recordings, Inc.'),
          TestSupport.makeTrack('2', 'Break You Off', album: 'Phrenology')
            ..details = const TrackDetails(label: 'MCA', copyright: '℗ 2002 UMG Recordings, Inc.'),
          TestSupport.makeTrack('3', 'Naima', album: 'Giant Steps'),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == 'Phrenology'));
      await settle(tester);
      final page = find.byType(CustomScrollView).last;
      await tester.drag(page, const Offset(0, -600));
      await settle(tester);
      expect(find.text('MCA'), findsOneWidget);
      expect(find.text('℗ 2002 UMG Recordings, Inc.'), findsOneWidget, reason: 'once, though both tracks have it');

      vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == 'Giant Steps'));
      await settle(tester);
      expect(find.textContaining('℗'), findsNothing);
    },
  );

  for (final (layout, size) in const [('computer', Size(1400, 900)), ('phone', Size(400, 860))]) {
    testWidgets("on a $layout an album's page ends with More by and Similar albums, an artist's with Related artists", (
      tester,
    ) async {
      if (layout == 'phone') AppPlatform.forTesting(system: 'android');
      final vm = await pumpApp(tester, size, () async {
        Track track(String id, String artist, String album, String genre, {List<String>? artists}) =>
            TestSupport.makeTrack(id, 'Song $id', artist: artist, album: album)
              ..genre = genre
              ..releaseYear = 2002;
        final library = createLibrary([
          track('1', 'The Roots', 'Phrenology', 'Hip Hop'),
          track('2', 'The Roots', 'Things Fall Apart', 'Hip Hop'),
          track('3', 'Outkast', 'Stankonia', 'Hip Hop'),
          track('4', 'Norah Jones', 'Come Away With Me', 'Jazz'),
        ]);
        library.initialize();
        return createMainViewModel(library);
      });
      Future<void> toEnd() async {
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, -3000));
        await settle(tester);
      }

      vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == 'Phrenology'));
      await settle(tester);
      await toEnd();
      for (final label in [
        Localizer.format('LabelMoreBy', ['The Roots']),
        Localizer.get('LabelSimilarAlbums'),
      ]) {
        expect(find.text(label.toUpperCase()), findsOneWidget, reason: label);
      }
      expect(find.text('Things Fall Apart'), findsWidgets, reason: 'more by the same artist');
      expect(find.text('Stankonia'), findsWidgets, reason: 'the same genre');
      expect(find.text('Come Away With Me'), findsNothing);

      // A tile opens its album.
      await tester.tap(find.text('Stankonia').last);
      await settle(tester);
      expect(vm.albums.selectedAlbum?.title, 'Stankonia');

      vm.openArtist(vm.library.artists.firstWhere((artist) => artist.name == 'The Roots'));
      await settle(tester);
      await toEnd();
      expect(find.text(Localizer.get('LabelRelatedArtists').toUpperCase()), findsOneWidget);
      expect(find.text('Outkast'), findsWidgets);
      expect(find.text('Norah Jones'), findsNothing);
    });
  }

  for (final (layout, size) in const [('computer', Size(1400, 900)), ('phone', Size(400, 860))]) {
    testWidgets("on a $layout Tracks and Favorites narrow to a genre, the chosen one in the accent", (tester) async {
      if (layout == 'phone') AppPlatform.forTesting(system: 'android');
      final vm = await pumpApp(tester, size, () async {
        final library = createLibrary([
          TestSupport.makeTrack('1', 'The Seed', album: 'Phrenology')..genre = 'Hip Hop',
          TestSupport.makeTrack('2', 'Naima', album: 'Giant Steps')..genre = 'Jazz',
          TestSupport.makeTrack('3', 'No Genre', album: 'Other'),
        ]);
        library.initialize();
        library.toggleFavorite('2');
        return createMainViewModel(library);
      });
      vm.navigateTo(AppSection.tracks);
      await settle(tester);
      expect(vm.tracks.genres, ['Hip Hop', 'Jazz']);
      expect(vm.favorites.genres, ['Jazz'], reason: "the favourites' own");
      // A computer has the genre's own button; a phone's sort pill holds it, opening one sheet with both.
      final phone = layout == 'phone';
      final filter = find.byTooltip(Localizer.get(phone ? 'TipSortAndGenre' : 'TipGenreFilter'));
      expect(filter, findsOneWidget);
      expect(find.byTooltip(Localizer.get('TipGenreFilter')), phone ? findsNothing : findsOneWidget);

      await tester.tap(filter);
      await settle(tester);
      if (phone) expect(find.text(Localizer.get('SortBy')), findsOneWidget, reason: 'the sort above the genres');
      await tester.tap(find.text('Jazz').last);
      await settle(tester);
      expect(vm.tracks.genre, 'Jazz');
      expect([for (final t in vm.tracks.tracks) t.title], ['Naima']);
      final chosen = tester.widget<Text>(find.descendant(of: filter, matching: find.text('Jazz')));
      expect(chosen.style?.color, tester.element(filter).colors.accent);
      if (phone) {
        expect(
          find.descendant(of: filter, matching: find.textContaining('ABC')),
          findsOneWidget,
          reason: 'the sort beside it',
        );
      }

      // Opened again, the chosen genre is in the accent there too.
      await tester.tap(filter);
      await settle(tester);
      final listed = tester.widget<Text>(find.text('Jazz').last);
      expect(listed.style?.color, tester.element(filter).colors.accent);
    });
  }

  testWidgets("a right click on a queue row opens the track's menu", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    vm.player.isQueueOpen = true;
    await settle(tester);
    await tester.tap(
      find.descendant(of: find.byType(QueueLyricsPanel), matching: find.text('So What')),
      buttons: kSecondaryButton,
    );
    await settle(tester);
    await tester.tap(find.text(Localizer.get('GoToAlbum')));
    await settle(tester);
    expect(vm.albums.selectedAlbum?.title, 'Kind of Blue');
  });

  testWidgets("a page opened by a link sends its artwork back to its tile when it closes", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.artists);
    await settle(tester);
    // As from an album's artist link: no cover was pressed, so none flew in.
    vm.openArtist(vm.library.artists.first);
    await settle(tester);
    vm.artists.closeArtistDetail();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final listed = find.byType(CoverImage).evaluate().length;
    await settle(tester);
    expect(listed, find.byType(CoverImage).evaluate().length + 1, reason: 'one in flight over the list');
  });

  testWidgets("queued music's cover arcs into the mini player's, which bumps as it lands", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.playQueue(vm.library.tracks.take(1).toList());
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    final landing = find.byType(CoverFlightLanding);
    double scale() => tester
        .widget<Transform>(find.descendant(of: landing, matching: find.byType(Transform)).first)
        .transform
        .getMaxScaleOnAxis();
    final row = find.ancestor(of: find.text(vm.library.albums.last.title), matching: find.byType(InkWell)).first;
    await tester.tap(find.descendant(of: row, matching: find.byIcon(Icons.more_vert_rounded)));
    await settle(tester);
    final covers = find.byType(CoverImage).evaluate().length;
    await tester.tap(find.text(Localizer.get('PlayNext')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(CoverImage).evaluate().length, greaterThan(covers), reason: 'one in flight');
    expect(scale(), 1, reason: 'not landed yet');
    // It lands after its 560 ms (from its first frame), and bumps for 360 from the frame after.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 150));
    expect(scale(), greaterThan(1.05), reason: 'the bump');
    await settle(tester);
    expect(scale(), 1);
  });

  testWidgets("the tab bar's glow stands behind the active tab's icon, and goes over to the next", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    final nav = find.ancestor(of: find.byIcon(Icons.album).last, matching: find.byType(Stack)).first;
    final glow = find.descendant(
      of: nav,
      matching: find.byWidgetPredicate(
        (w) =>
            w is DecoratedBox &&
            w.decoration is BoxDecoration &&
            (w.decoration as BoxDecoration).gradient is RadialGradient,
      ),
    );
    for (final (section, icon) in [
      (AppSection.albums, Icons.album),
      (AppSection.playlists, Icons.queue_music_rounded),
    ]) {
      vm.navigateTo(section);
      await settle(tester);
      final centre = tester.getCenter(find.byIcon(icon).last);
      expect(tester.getCenter(glow).dx, moreOrLessEquals(centre.dx, epsilon: 0.5), reason: section.name);
      expect(tester.getCenter(glow).dy, moreOrLessEquals(centre.dy, epsilon: 1.5), reason: section.name);
    }
  });

  testWidgets('tabs switch at once without transition effects', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.artists);
    await settle(tester);
    expect(find.byType(ArtistsPage), findsOneWidget);
    vm.navigateTo(AppSection.tracks);
    await tester.pump();
    expect(find.byType(TracksPage), findsOneWidget);
    expect(find.byType(ArtistsPage), findsNothing);
    expect(tester.getTopLeft(find.byType(TracksPage)).dx, 0);
    vm.navigateTo(AppSection.albums);
    await tester.pump();
    expect(find.byType(AlbumsPage), findsOneWidget);
    expect(find.byType(TracksPage), findsNothing);
    expect(tester.getTopLeft(find.byType(AlbumsPage)).dx, 0);
  });

  testWidgets("an album's name over several lines breaks only between words: before a tag that fits, never in a word", (
    tester,
  ) async {
    const fits = 'Kind of Blue Remixed (Live 1959)';
    const longTag = 'Blue (Live at the Plugged Nickel)';
    const longWord = 'Weihnachtsoratoriumsfassungen';
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        for (final (i, title) in [fits, longTag, longWord].indexed)
          TestSupport.makeTrack('$i', 'Take $i', album: title),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });

    // The name as the album's page shows it, and the line each of its characters is on (by how far down its caret is).
    Future<(String, double Function(int))> show(String title) async {
      vm.openAlbum(vm.library.albums.firstWhere((album) => album.title == title));
      await settle(tester);
      final shown = find.descendant(
        of: find.byType(DetailHeader),
        matching: find.byWidgetPredicate((w) => w is Text && w.data?.replaceAll(' ', ' ') == title),
      );
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(of: shown, matching: find.byType(RichText)),
      );
      return (
        tester.widget<Text>(shown).data!,
        (int offset) => paragraph.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy,
      );
    }

    // Every break is after a space.
    void wholeWords(String text, double Function(int) lineOf, String reason) {
      for (var i = 0; i + 1 < text.length; i++) {
        if (lineOf(i + 1) != lineOf(i)) {
          expect(text[i], ' ', reason: '$reason: a break inside "${text.substring(0, i + 1)}"');
        }
      }
    }

    var (text, lineOf) = await show(fits);
    expect(lineOf(0), isNot(lineOf(text.length - 1)), reason: 'over several lines');
    expect(lineOf(text.indexOf('(')), lineOf(text.indexOf(')')), reason: 'the tag on one line');
    wholeWords(text, lineOf, 'a tag that fits');

    (text, lineOf) = await show(longTag);
    expect(lineOf(text.indexOf('(')), isNot(lineOf(text.indexOf(')'))), reason: 'a tag longer than a line');
    wholeWords(text, lineOf, 'a tag longer than a line');

    (text, lineOf) = await show(longWord);
    expect(lineOf(0), lineOf(text.length - 1), reason: 'a word longer than a line, made smaller');
  });

  testWidgets("an album's details on a phone: the artists on a line, the rest under them, unless all fit on one", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860), () async {
      final library = createLibrary([
        TestSupport.makeTrack('1', 'So What', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 1)
          ..releaseYear = 1959,
        TestSupport.makeTrack('2', 'Blue in Green', artist: 'Miles Davis', album: 'Kind of Blue', trackNumber: 2)
          ..releaseYear = 1959,
        TestSupport.makeTrack('3', 'Go', artist: 'Mo', album: 'Go'),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    double line(Finder finder) => tester.getCenter(finder).dy;

    final long = vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue');
    vm.openAlbum(long);
    await settle(tester);
    final year = find.text('1959');
    final tracks = find.text(Localizer.format('TrackCount', [long.trackCount]));
    final duration = find.text(long.formattedTotalDuration);
    expect(line(year), moreOrLessEquals(line(tracks), epsilon: 1));
    expect(line(tracks), moreOrLessEquals(line(duration), epsilon: 1));
    expect(line(year), greaterThan(line(find.text('Miles Davis').first) + 10));

    final short = vm.library.albums.firstWhere((a) => a.title == 'Go');
    vm.openAlbum(short);
    await settle(tester);
    final artist = find.descendant(of: find.byType(DetailHeader), matching: find.text('Mo'));
    expect(
      line(find.text(Localizer.format('TrackCount', [short.trackCount]))),
      moreOrLessEquals(line(artist), epsilon: 1),
    );
    expect(line(find.text(short.formattedTotalDuration)), moreOrLessEquals(line(artist), epsilon: 1));
  });

  testWidgets('the search field grows out of the button that opened it, and keeps its focus once open', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    final button = tester.getRect(find.byTooltip(Localizer.get('Search')));
    await tester.tap(find.byTooltip(Localizer.get('Search')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final clip = tester.widget<ClipPath>(
      find.ancestor(of: find.byType(TextField), matching: find.byType(ClipPath)).first,
    );
    final shown = clip.clipper!.getClip(const Size(400, 120)).getBounds();
    expect(shown.width, lessThan(300), reason: 'still growing');
    expect(shown.right, moreOrLessEquals(button.right, epsilon: 60), reason: 'out of the button');
    await tester.enterText(find.byType(TextField), 'So');
    await settle(tester);
    expect(vm.searchQuery, 'So');
    expect(find.text('So What'), findsWidgets, reason: 'what it found');
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'So', reason: 'kept through the end');
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<TextField>(), isNotNull);
    // The system's Back closes it.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TextField), findsOneWidget, reason: 'going back into the button');
    await settle(tester);
    expect(find.byType(TextField), findsNothing);
    expect(vm.isSearchOpen, isFalse);
  });

  testWidgets("the seek bar's time floats over the knob while it is held", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.player.playQueue(vm.library.tracks.take(1).toList());
    vm.openNowPlaying();
    await settle(tester);
    final slider = find.descendant(of: find.byType(SeekBar), matching: find.byType(Slider));
    // The slider's own bubble, shown while it is dragged, with the time the knob is at.
    expect(SliderTheme.of(tester.element(slider)).showValueIndicator, ShowValueIndicator.onDrag);
    final finger = await tester.startGesture(tester.getCenter(slider));
    await finger.moveBy(const Offset(30, 0));
    await tester.pump(const Duration(milliseconds: 200));
    final held = tester.widget<Slider>(slider);
    expect(held.label, formatClock(Duration(milliseconds: (held.value * 1000).round())));
    await finger.up();
    await settle(tester);
  });

  testWidgets("a computer's tab page keeps its header and the column headers while the list scrolls", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900), () async {
      final library = createLibrary([
        for (var i = 1; i <= 60; i++) TestSupport.makeTrack('$i', 'Song $i', album: 'Album ${i % 6}', trackNumber: i),
      ]);
      library.initialize();
      return createMainViewModel(library);
    });
    vm.navigateTo(AppSection.tracks);
    await settle(tester);
    // The sidebar's, then the header's.
    final name = find.text(Localizer.get('NavTracks')).last;
    final column = find.text(Localizer.get('ColTitle'));
    final row = find.text('Song 1');
    final nameAt = tester.getTopLeft(name);
    final columnAt = tester.getTopLeft(column);
    final rowAt = tester.getTopLeft(row);
    final list = find.byType(CustomScrollView);
    expect(tester.getTopLeft(list).dy, greaterThan(columnAt.dy), reason: 'the list starts under them');
    await tester.drag(list, const Offset(0, -40));
    await settle(tester);
    expect(tester.getTopLeft(name), nameAt);
    expect(tester.getTopLeft(column), columnAt);
    expect(tester.getTopLeft(row).dy, lessThan(rowAt.dy), reason: 'the rows move');
    await tester.tap(column);
    await settle(tester);
    expect(vm.tracks.sortField, TrackSortField.title, reason: 'they still sort');
    expect(vm.tracks.isSortDescending, isTrue);
  });

  testWidgets("two fingers spread over a wide screen's tiles make them larger, fewer to a row", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.navigateTo(AppSection.albums);
    await settle(tester);
    final start = vm.tileSize.value;
    final center = tester.getCenter(find.byType(CustomScrollView));
    final a = await tester.createGesture(kind: PointerDeviceKind.touch);
    final b = await tester.createGesture(kind: PointerDeviceKind.touch);
    await a.down(center - const Offset(40, 0));
    await b.down(center + const Offset(40, 0));
    await a.moveTo(center - const Offset(80, 0));
    await b.moveTo(center + const Offset(80, 0));
    await tester.pump();
    await a.up();
    await b.up();
    await settle(tester);
    expect(vm.tileSize.value, greaterThan(start));
    expect(vm.tileSize.value, lessThanOrEqualTo(MainViewModel.tileSizeMax));
  });

  testWidgets("a menu opened from the search results leaves the keyboard down when it closes", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    await tester.tap(find.byIcon(Icons.search_rounded));
    await settle(tester);
    await tester.enterText(find.byType(TextField), 'kind');
    await settle(tester);
    bool typing() => tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;
    expect(typing(), isTrue);
    final card = find.ancestor(of: find.text(Localizer.get('BestMatch').toUpperCase()), matching: find.byType(Column));
    for (final close in ['outside', 'entry']) {
      await tester.tap(find.descendant(of: card.first, matching: find.byIcon(Icons.more_vert_rounded)));
      await settle(tester);
      if (close == 'outside') {
        await tester.tapAt(const Offset(200, 20));
      } else {
        await tester.tap(find.text(Localizer.get('AddToQueue')));
      }
      await settle(tester);
      expect(typing(), isFalse, reason: close);
      expect(vm.isSearchOpen, isTrue);
    }
  });

  testWidgets('a tap on the best match opens the artist or the album, and plays a track', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    for (final query in ['miles', 'kind', 'so what']) {
      vm
        ..openSearch()
        ..searchQuery = query;
      await settle(tester);
      final card = find.ancestor(
        of: find.text(Localizer.get('BestMatch').toUpperCase()),
        matching: find.byType(Column),
      );
      await tester.tap(find.descendant(of: card.first, matching: find.byType(CoverImage)).first);
      await settle(tester);
    }
    expect(vm.artists.selectedArtist?.name, 'Miles Davis');
    expect(vm.albums.selectedAlbum?.title, 'Kind of Blue');
    expect(vm.player.currentTrack?.title, 'So What');
  });

  testWidgets("the best match's cover flies into the page it opens, as a card's under it does", (tester) async {
    final flying = find.byWidgetPredicate((w) => '${w.runtimeType}' == '_MotionBlur', skipOffstage: false);
    final vm = await pumpApp(tester, const Size(400, 860));
    for (final query in ['miles', 'kind']) {
      vm
        ..openSearch()
        ..searchQuery = query;
      await settle(tester);
      final card = find.ancestor(
        of: find.text(Localizer.get('BestMatch').toUpperCase()),
        matching: find.byType(Column),
      );
      await tester.tap(find.descendant(of: card.first, matching: find.byType(CoverImage)).first);
      await tester.pump();
      expect(flying, findsOneWidget, reason: '$query: flying in from the first frame');
      await settle(tester);
    }
  });

  testWidgets("the best match has its ⋮, the menu its row or tile has", (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm.openSearch();
    for (final (query, entry) in [('kind', 'GoToArtist'), ('miles', 'HideArtist'), ('so what', 'GoToAlbum')]) {
      vm.searchQuery = query;
      await settle(tester);
      final card = find.ancestor(
        of: find.text(Localizer.get('BestMatch').toUpperCase()),
        matching: find.byType(Column),
      );
      final menu = find.descendant(of: card.first, matching: find.byIcon(Icons.more_vert_rounded));
      expect(menu, findsOneWidget, reason: query);
      await tester.tap(menu);
      await settle(tester);
      expect(find.text(Localizer.get(entry)), findsOneWidget, reason: query);
      await tester.tapAt(const Offset(200, 20));
      await settle(tester);
    }
  });

  testWidgets("a phone's best match is as wide as the rows under it, with the same space on its two sides", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    vm
      ..openSearch()
      ..searchQuery = 'kind';
    await settle(tester);
    final rect = tester.getRect(find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_BestMatchCard'));
    expect((rect.left, 400 - rect.right), (16, 16));
  });

  testWidgets(
    "a computer's search puts a row of artists or albums under the best match, and its tracks go on down beside them",
    (tester) async {
      // One album of 13 tracks, and three: those no longer fit under the card, where the artist still goes.
      for (final albums in [1, 3]) {
        await tester.pumpWidget(const SizedBox.shrink()); // the last round's app goes, or its results stay on show
        final vm = await pumpApp(tester, const Size(1400, 1300), () async {
          final library = createLibrary([
            for (var a = 1; a <= albums; a++)
              for (var i = 1; i <= 13; i++)
                TestSupport.makeTrack('$a-$i', 'Take $i', artist: 'Nova Reyes', album: 'Mint $a', trackNumber: i),
            TestSupport.makeTrack('x', 'Other', artist: 'Kite Theory', album: 'Green Signal'),
          ]);
          library.initialize();
          return createMainViewModel(library);
        });
        vm.isSidebarPinned = true; // beside the page, as a tablet's
        await tester.pump();
        vm.searchQuery = 'nova';
        await settle(tester);
        final tracks = find.ancestor(of: find.text('Take 1').first, matching: find.byType(CustomScrollView)).first;
        final list = tester.getRect(tracks);
        expect(list.height, greaterThan(380), reason: '$albums: past their usual height');
        expect(
          find.ancestor(of: tracks, matching: find.byType(EdgeFade)),
          findsOneWidget,
          reason: 'fading at its ends',
        );
        final artist = tester.getRect(find.byType(ArtistCard));
        expect(
          (artist.right < list.left, artist.top < list.bottom),
          (true, true),
          reason: '$albums: the artist beside',
        );
        final album = tester.getRect(find.byType(AlbumCard).first);
        if (albums == 1) {
          expect((album.left, album.top > artist.bottom), (artist.left, true), reason: 'the album under the artist');
          final last = tester.getRect(find.text('Take 13'));
          expect(last.bottom, lessThanOrEqualTo(list.bottom), reason: 'the column tall enough for all the tracks');
        } else {
          expect(album.top, greaterThan(list.bottom), reason: 'the albums in their row across the page');
        }
      }
    },
  );

  testWidgets("the table's dates stay on one line, written the language's way", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    for (final t in vm.library.tracks) {
      t.addedAt = DateTime(2026, 10, 11);
    }
    for (final (language, date) in [('en', '2026-10-11'), ('hu', '2026.10.11'), ('de', '11.10.2026')]) {
      vm.changeLanguage(language);
      vm.navigateTo(AppSection.albums);
      await settle(tester);
      vm.navigateTo(AppSection.tracks);
      await settle(tester);
      final dates = find.descendant(of: find.byType(TrackSliver), matching: find.text(date));
      expect(dates, findsNWidgets(3), reason: language);
      // (The test font's square glyphs are wider than any real font's, so how much of it shows proves nothing.)
      for (final element in dates.evaluate()) {
        expect(tester.getSize(find.byWidget(element.widget)).height, lessThan(13 * 1.5), reason: '$language: $date');
      }
    }
  });

  testWidgets('a track played from a list sorted by its header queues the list in the order shown', (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.openAlbum(vm.library.albums.firstWhere((a) => a.title == 'Kind of Blue'));
    await settle(tester);

    await tester.tap(find.text(Localizer.get('ColTitle')).first);
    await settle(tester);
    await tester.tap(find.text('So What').last);
    await settle(tester);
    expect([for (final t in vm.player.queueTracks) t.title], ['Blue in Green', 'So What']);
  });

  testWidgets('the sign-in page covers the app while it is active, and closes cleanly signed in or out', (
    tester,
  ) async {
    Future<MainViewModel> signedIn() async {
      final library = createLibrary();
      return createMainViewModel(library, null, await signedInSession(library));
    }

    for (final (account, build) in [('signed out', null), ('signed in', signedIn)]) {
      final vm = await pumpApp(tester, const Size(1400, 900), build);
      expect(find.text(Localizer.get('Connect')), findsNothing, reason: account);
      vm.showLoginScreen();
      await settle(tester);
      // Signed in, the page has no server to connect to.
      expect(find.text(Localizer.get('Connect')), build == null ? findsWidgets : findsNothing, reason: account);
      vm.isLoginViewActive = false;
      await settle(tester);
      expect(tester.takeException(), isNull, reason: account);
    }
  });
}

/// A PNG cover of one [colour], in a temporary folder.
Future<String> _colourCover(String name, Color colour) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(colour, BlendMode.src);
  final image = await recorder.endRecording().toImage(8, 8);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return (File(
    '${Directory.systemTemp.createTempSync('wiretune_accent_').path}/$name.png',
  )..writeAsBytesSync(png!.buffer.asUint8List())).path;
}
