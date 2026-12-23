// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/layouts/wide_layout.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/widgets/cards.dart';
import 'package:wiretune/src/widgets/player_controls.dart';
import 'package:wiretune/src/widgets/tab_page_list.dart';
import 'package:wiretune/src/widgets/track_list.dart';
import 'package:wiretune/src/widgets/tv_focus.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';
import 'shell_support.dart';

/// The interface on a TV, steered with a remote.
void main() {
  setUpShell();

  testWidgets('a TV always gets the wide layout, whatever the reported size', (tester) async {
    AppPlatform.forTesting(tv: true);
    await pumpApp(tester, const Size(640, 360));
    expect(find.byType(WideLayout), findsOneWidget);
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
      void expectInView() {
        final rect = focus().rect;
        final page = tester.getRect(
          find.ancestor(of: find.byType(TrackSliver), matching: find.byType(CustomScrollView)),
        );
        expect(rect.bottom, lessThan(bar), reason: 'row ${row()} above the player bar');
        expect(rect.top, greaterThanOrEqualTo(page.top), reason: 'row ${row()} below the page\'s top');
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
}
