// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/pages/login_page.dart';
import 'package:wiretune/src/layouts/phone_layout.dart';
import 'package:wiretune/src/layouts/wide/sidebar.dart';
import 'package:wiretune/src/layouts/wide_layout.dart';
import 'package:wiretune/src/pages/library_pages.dart';
import 'package:wiretune/src/pages/section_page.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/view_models/main_view_model.dart';
import 'package:wiretune/src/widgets/links.dart';
import 'package:wiretune/src/widgets/player_controls.dart';
import 'package:wiretune/src/widgets/tab_page_list.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';
import 'shell_support.dart';

/// The whole interface rendered: which layout a screen gets, and that the navigation, the sidebar, the keys and the back
/// button work through the widgets (not just the view model).
void main() {
  setUpShell();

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

  testWidgets('a narrow window gets the phone layout with the bottom navigation', (tester) async {
    final vm = await pumpApp(tester, const Size(400, 860));
    expect(find.byType(PhoneLayout), findsOneWidget);
    expect(find.text(Localizer.get('NavTracks')), findsOneWidget); // the bottom navigation's label

    await tester.tap(find.text(Localizer.get('NavTracks')));
    await settle(tester);
    expect(vm.selectedSection, AppSection.tracks);
    expect(find.text('So What'), findsOneWidget);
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

  testWidgets("a computer's window with nothing playing comes to rest: nothing animates on its own", (tester) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    vm.player.playQueue(vm.library.tracks);
    await settle(tester);
    await tester.runAsync(vm.player.pause);
    // Fails with a timeout while anything still asks for frames.
    await tester.pumpAndSettle();
    expect(tester.binding.transientCallbackCount, 0);
  });

  testWidgets("a computer's pinned sidebar collapses to its icons beside the pin, the page following, and back", (
    tester,
  ) async {
    final vm = await pumpApp(tester, const Size(1400, 900));
    final collapse = find.byTooltip(Localizer.get('CollapseSidebar'));
    expect(collapse, findsNothing, reason: 'not while unpinned');
    vm.isSidebarPinned = true;
    await settle(tester);
    final sidebar = find.byType(WideSidebar);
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
      Rect sidebar() => tester.getRect(find.byType(WideSidebar));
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
    Rect sidebar() => tester.getRect(find.byType(WideSidebar));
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
    final sidebar = tester.getRect(find.byType(WideSidebar));
    expect(sidebar.left, WideLayout.gap);
    expect(find.byTooltip(Localizer.get('PinSidebar')), findsNothing);
    expect(find.byWidgetPredicate((widget) => '${widget.runtimeType}' == '_EdgeHint'), findsNothing);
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

  testWidgets('on the sign-in page a large font is cut nowhere, and the name stays on one line', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final vm = await pumpApp(tester, const Size(360, 640));
    vm.showLoginScreen();
    await settle(tester);

    final page = find.byType(LoginPage);
    final fields = find.descendant(of: page, matching: find.byType(EditableText));
    expect(fields, findsNWidgets(3)); // the server's address, the name and the password
    for (final field in tester.stateList<EditableTextState>(fields)) {
      final text = field.renderEditable;
      expect(text.size.height, greaterThanOrEqualTo(text.preferredLineHeight));
    }
    final name = tester.renderObject<RenderParagraph>(find.descendant(of: page, matching: find.text('WIRETUNE')));
    final letters = name.getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 8));
    expect({for (final box in letters) box.top}, hasLength(1));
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
