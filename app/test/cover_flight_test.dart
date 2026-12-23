// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/pages/library_pages.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/widgets/cover_flight.dart';
import 'package:wiretune/src/widgets/cover_image.dart';

import 'support.dart';
import 'shell_support.dart';

/// The covers flying between a tile and the page it opens, in the whole interface.
void main() {
  setUpShell();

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
}
