// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/widgets/cards.dart';
import 'package:wiretune/src/widgets/cover_image.dart';
import 'package:wiretune/src/widgets/page_parts.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';
import 'shell_support.dart';

/// The search box, its results and the best match, in the whole interface.
void main() {
  setUpShell();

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
}
