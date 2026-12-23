// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/app.dart';
import 'package:wiretune/src/layouts/phone_layout.dart';
import 'package:wiretune/src/layouts/wide/player_bar.dart';
import 'package:wiretune/src/layouts/wide_layout.dart';
import 'package:wiretune/src/pages/now_playing_page.dart';
import 'package:wiretune/src/pages/queue_panel.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/view_models/main_view_model.dart';
import 'package:wiretune/src/widgets/ambient.dart';
import 'package:wiretune/src/widgets/badges.dart';
import 'package:wiretune/src/widgets/cover_flight.dart';
import 'package:wiretune/src/widgets/cover_image.dart';
import 'package:wiretune/src/widgets/devices.dart';
import 'package:wiretune/src/widgets/page_parts.dart';
import 'package:wiretune/src/widgets/player_controls.dart';
import 'package:wiretune/src/widgets/player_sheet.dart';
import 'package:wiretune/src/widgets/scrolling_text.dart';
import 'package:wiretune/src/widgets/spectrum_visualizer.dart';
import 'package:wiretune/src/widgets/title_bars.dart';
import 'package:wiretune/src/widgets/track_list.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';
import 'shell_support.dart';

/// The full-screen player, the mini player, the player bar, the queue and the lyrics, in the whole interface.
void main() {
  setUpShell();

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

  testWidgets("the player's tag says what plays: a lower streaming quality, not the file's", (tester) async {
    AppPlatform.forTesting(system: 'macos'); // whose window has no buttons of the app's own
    final vm = await pumpApp(tester, const Size(1400, 900), createWithServer);
    final track = vm.library.getTrack('s1')!;
    final tag = find.descendant(of: find.byType(WidePlayerBar), matching: find.byType(QualityTag));
    Future<void> play() async {
      vm.player.playQueue([track]);
      await tester.runAsync(pumpEventQueue);
      await settle(tester);
    }

    await play();
    expect(tester.widget<QualityTag>(tag).spec, track.format.tagSpec);
    vm.streamingQuality = StreamingQuality.dataSaver;
    await settle(tester);
    expect(tester.widget<QualityTag>(tag).spec, track.format.tagSpec, reason: 'from the next track on');
    await play();
    expect(tester.widget<QualityTag>(tag).spec, 'OPUS 48kbps');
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
    final bar = find.byType(WidePlayerBar);
    expect(vm.player.queueItems, isEmpty);
    expect(bar, findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byType(VolumeButton)), findsOneWidget);
    expect(find.descendant(of: bar, matching: find.byType(DevicesButton)), findsOneWidget);
    expect(find.byType(DevicesButton), findsOneWidget, reason: 'the bar\'s alone, none in the header');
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
}
