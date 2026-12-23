// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/layouts/phone_layout.dart';
import 'package:wiretune/src/pages/now_playing_page.dart';
import 'package:wiretune/src/pages/queue_panel.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/theme/app_theme.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/view_models/library_view_models.dart';
import 'package:wiretune/src/widgets/app_icons.dart';
import 'package:wiretune/src/widgets/badges.dart';
import 'package:wiretune/src/widgets/buttons.dart';
import 'package:wiretune/src/widgets/cards.dart';
import 'package:wiretune/src/widgets/cover_image.dart';
import 'package:wiretune/src/widgets/detail_header.dart';
import 'package:wiretune/src/widgets/dialogs.dart';
import 'package:wiretune/src/widgets/fast_scroller.dart';
import 'package:wiretune/src/widgets/page_parts.dart';
import 'package:wiretune/src/widgets/player_controls.dart';
import 'package:wiretune/src/widgets/sort_buttons.dart';
import 'package:wiretune/src/widgets/title_bars.dart';
import 'package:wiretune/src/widgets/track_list.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';
import 'shell_support.dart';

/// The list pages: their headers, sorting and filters, the rows and tiles, and the menus these open.
void main() {
  setUpShell();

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
}
