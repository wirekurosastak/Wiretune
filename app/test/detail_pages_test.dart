// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/layouts/phone_layout.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/theme/app_theme.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/widgets/badges.dart';
import 'package:wiretune/src/widgets/buttons.dart';
import 'package:wiretune/src/widgets/cover_image.dart';
import 'package:wiretune/src/widgets/detail_header.dart';
import 'package:wiretune/src/widgets/page_parts.dart';
import 'package:wiretune/src/widgets/title_bars.dart';
import 'package:wiretune/src/widgets/track_list.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';
import 'shell_support.dart';

/// The page of an album, an artist and a playlist, with its header, in the whole interface.
void main() {
  setUpShell();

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
}
