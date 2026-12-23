// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/view_models/main_view_model.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// A phone on mobile data: the streaming quality there (asked the first time, then switched with the network by itself),
/// and whether the downloads follow the server there.
void main() {
  setUpAll(useTempDataDirectory);
  setUp(() {
    Localizer.instance.setLanguage('en');
    AppPlatform.forTesting(system: 'android');
  });

  /// A phone signed in to a server, whose [network] changes.
  Future<MainViewModel> phone(LibraryService library, Stream<Network> Function() network) async {
    // Music from the server, as a phone signed in to one has.
    final session = await signedInSession(library, tracks: [TestSupport.makeServerTrack('s1', 'Naima')]);
    final vm = MainViewModel(
      TestSupport.createEngine(),
      library,
      session,
      capabilities: DeviceCapabilities(kind: DeviceKind.phone, network: network),
    );
    await vm.start();
    return vm;
  }

  test('the first time on mobile data asks; then the quality follows the network, and is kept', () async {
    final library = createLibrary();
    final network = StreamController<Network>();
    final vm = await phone(library, () => network.stream);
    vm.streamingQuality = StreamingQuality.high;

    network.add(Network.wifi);
    await pumpEventQueue();
    expect(vm.asksMobileQuality, isFalse, reason: 'on Wi-Fi');
    expect(vm.audioEngine.streamingQuality, StreamingQuality.high);

    expect(vm.audioEngine.cachesOriginals, isTrue);
    network.add(Network.mobile);
    await pumpEventQueue();
    expect(vm.audioEngine.cachesOriginals, isFalse, reason: 'the file is more than the quality chosen there');
    expect(vm.asksMobileQuality, isTrue);
    expect(vm.audioEngine.streamingQuality, StreamingQuality.high, reason: "the Wi-Fi one until it's answered");

    vm.mobileStreamingQuality = StreamingQuality.dataSaver;
    expect(vm.asksMobileQuality, isFalse);
    expect(vm.audioEngine.streamingQuality, StreamingQuality.dataSaver);

    network.add(Network.wifi);
    await pumpEventQueue();
    expect(vm.audioEngine.streamingQuality, StreamingQuality.high, reason: 'back on Wi-Fi');
    network.add(Network.mobile);
    await pumpEventQueue();
    expect(vm.audioEngine.streamingQuality, StreamingQuality.dataSaver);
    expect(vm.asksMobileQuality, isFalse, reason: 'asked once');
    vm.dispose();

    // Started again on mobile data: the answer is remembered.
    final again = await phone(library, () => Stream.value(Network.mobile));
    await pumpEventQueue();
    expect(again.asksMobileQuality, isFalse);
    expect(again.mobileStreamingQuality, StreamingQuality.dataSaver);
    expect(again.audioEngine.streamingQuality, StreamingQuality.dataSaver);
    again.dispose();
  });

  test(
    '"Keep original" streams the original on mobile data, whatever Wi-Fi has; a closed question asks again',
    () async {
      final library = createLibrary();
      final vm = await phone(library, () => Stream.value(Network.mobile));
      await pumpEventQueue();
      expect(vm.asksMobileQuality, isTrue);
      vm.streamingQuality = StreamingQuality.normal;
      expect(vm.mobileStreamingQuality, StreamingQuality.normal, reason: "the Wi-Fi one until it's chosen");
      vm.skipMobileQuality();
      expect(vm.asksMobileQuality, isFalse);
      await vm.resume();
      await pumpEventQueue();
      expect(vm.asksMobileQuality, isFalse, reason: 'not each time the app comes back');
      vm.dispose();

      final again = await phone(library, () => Stream.value(Network.mobile));
      await pumpEventQueue();
      expect(again.asksMobileQuality, isTrue, reason: 'not answered yet');
      again.mobileStreamingQuality = StreamingQuality.original;
      expect(again.audioEngine.streamingQuality, StreamingQuality.original, reason: 'not the Wi-Fi Normal');
      again.dispose();

      final third = await phone(library, () => Stream.value(Network.mobile));
      await pumpEventQueue();
      expect(third.asksMobileQuality, isFalse);
      expect(third.mobileStreamingQuality, StreamingQuality.original);
      third.dispose();
    },
  );

  testWidgets('the question is a dialog over the app, and its answer is the quality on mobile data', (tester) async {
    final library = createLibrary();
    library.initialize();
    final network = StreamController<Network>();
    final vm = (await tester.runAsync(() => phone(library, () => network.stream)))!;
    addTearDown(vm.dispose);
    await showApp(tester, vm, const Size(400, 860));
    expect(find.text(Localizer.get('MobileDataQualityTitle')), findsNothing);

    network.add(Network.mobile);
    await tester.pump();
    await settle(tester);
    expect(find.text(Localizer.get('MobileDataQualityTitle')), findsOneWidget);
    await tester.tap(find.text(Localizer.get('StreamingNormal')));
    await settle(tester);
    expect(find.text(Localizer.get('MobileDataQualityTitle')), findsNothing);
    expect(vm.mobileStreamingQuality, StreamingQuality.normal);
    expect(vm.audioEngine.streamingQuality, StreamingQuality.normal);
  });

  test(
    'a phone that starts on mobile data knows it before the server answers, so no download comes too soon',
    () async {
      final library = createLibrary();
      final session = await signedInSession(library, tracks: [TestSupport.makeServerTrack('s1', 'Naima')]);
      await session.login('owner', 'password', true); // stays signed in, as after an earlier run
      final vm = MainViewModel(
        TestSupport.createEngine(),
        library,
        session,
        capabilities: DeviceCapabilities(kind: DeviceKind.phone, network: () => Stream.value(Network.mobile)),
      );
      addTearDown(vm.dispose);
      final whenSignedIn = <bool>[];
      session.stateChanged.listen((_) {
        if (session.state == ServerConnectionState.connected) whenSignedIn.add(vm.downloadService.isOnMobileData);
      });
      await vm.start();
      expect(whenSignedIn, isNotEmpty);
      expect(whenSignedIn, everyElement(isTrue));
      await pumpEventQueue(); // the settings ask the server for its folder and accounts
    },
  );

  testWidgets('a phone has "Sync on mobile data too" under Sync downloads: off, locked without sync, and kept', (
    tester,
  ) async {
    final library = createLibrary();
    library.initialize();
    final vm = (await tester.runAsync(() => phone(library, () => Stream.value(Network.wifi))))!;
    addTearDown(vm.dispose);
    await tester.runAsync(() async {
      await vm.session.login('owner', 'password', false);
      await pumpEventQueue(); // the settings ask the server for its folder and accounts
    });
    vm.isLoginViewActive = false;
    await showApp(tester, vm, const Size(400, 860));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    // A phone's Settings cards are folded: Downloads opens with a tap on its title.
    final card = find.text(Localizer.get('Downloads'));
    await tester.ensureVisible(card);
    await settle(tester);
    await tester.tap(card);
    await settle(tester);

    Finder switchOf(String key) => find.descendant(
      of: find.ancestor(of: find.text(Localizer.get(key)), matching: find.byType(Row)).first,
      matching: find.byType(Switch),
    );
    final sync = switchOf('DownloadsSyncMode');
    final mobile = switchOf('DownloadsSyncOnMobileData');
    expect(tester.getTopLeft(mobile).dy, greaterThan(tester.getBottomLeft(sync).dy - 1));
    expect(tester.widget<Switch>(mobile).value, isFalse, reason: 'off by default');

    Future<void> flip(Finder toggle) async {
      await tester.ensureVisible(toggle);
      await settle(tester);
      await tester.tap(toggle);
      await settle(tester);
    }

    await flip(mobile);
    expect(tester.widget<Switch>(mobile).value, isTrue);
    expect(vm.downloadService.isSyncOnMobileDataEnabled, isTrue);
    expect(library.getPreference('download_sync_mobile_data'), '1');

    await flip(sync);
    expect(tester.widget<Switch>(mobile).onChanged, isNull, reason: 'nothing to sync');
    await flip(mobile);
    expect(vm.downloadService.isSyncOnMobileDataEnabled, isTrue, reason: 'locked, and as it was');
    await flip(sync);
    await flip(mobile);
    expect(library.getPreference('download_sync_mobile_data'), '0');
    expect(tester.takeException(), isNull);
    await tester.runAsync(pumpEventQueue);
  });

  testWidgets('without a network offline mode comes on by itself, with the cached music, and goes with one', (
    tester,
  ) async {
    final gap = MainViewModel.networkGap;
    MainViewModel.networkGap = const Duration(milliseconds: 100);
    addTearDown(() => MainViewModel.networkGap = gap);
    final folder = Directory.systemTemp.createTempSync('wiretune_network_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final library = createLibrary()..initialize();
    final network = StreamController<Network>();
    final played = TestSupport.makeServerTrack('s1', 'Played before')..hasCoverArt = true;
    File(p.join(folder.path, '${WiretuneAudioEngine.cacheKey(played, null)}.flac')).writeAsBytesSync([1]);
    final vm = (await tester.runAsync(() async {
      final session = await signedInSession(
        library,
        tracks: [played, TestSupport.makeServerTrack('s2', 'Never played')],
      );
      final vm = MainViewModel(
        TestSupport.createEngine()..setStreamCache(StreamCache(folder.path)),
        library,
        session,
        capabilities: DeviceCapabilities(kind: DeviceKind.phone, network: () => network.stream),
      );
      await vm.start();
      await session.login('owner', 'password', true);
      await pumpEventQueue();
      return vm;
    }))!;
    addTearDown(vm.dispose);
    final notices = <String>[];
    vm.notices.listen((notice) => notices.add(notice.message));
    Future<void> on(Network next, {int wait = 200}) async {
      await tester.runAsync(() async {
        network.add(next);
        await Future<void>.delayed(Duration(milliseconds: wait));
      });
      await settle(tester);
    }

    await showApp(tester, vm, const Size(400, 860));
    vm.navigateTo(AppSection.tracks);
    await on(Network.wifi);
    expect(find.text('Never played'), findsOneWidget);
    expect(find.byIcon(Icons.cached_rounded), findsNothing);
    expect(vm.picturesOf(vm.offlineTracks), {library.getTrack('s1')!.coverArtPath});

    // Leaving the house: a moment without either is no reason.
    await on(Network.none, wait: 20);
    await on(Network.mobile);
    expect(vm.session.isOfflineMode, isFalse);

    await on(Network.none);
    expect(vm.session.isOfflineMode, isTrue);
    expect(notices, [Localizer.get('OfflineModeNoNetwork')]);
    expect(vm.isServerOfflineBannerVisible, isFalse);
    expect(find.text('Played before'), findsOneWidget);
    expect(find.text('Never played'), findsNothing);
    expect(find.byIcon(Icons.cached_rounded), findsOneWidget);
    expect(find.byIcon(Icons.download_done_rounded), findsNothing);

    await on(Network.mobile);
    expect((vm.session.isOfflineMode, vm.session.isLoggedIn), (false, true));
    expect(find.text('Never played'), findsOneWidget);
    expect(find.byIcon(Icons.cached_rounded), findsNothing);

    // Turned on by hand, it stays.
    await tester.runAsync(() => vm.session.setOfflineMode(true));
    await on(Network.none);
    await on(Network.wifi);
    expect(vm.session.isOfflineMode, isTrue);
  });

  test('a network that changed while the phone was in the background is noticed when the app comes back', () async {
    final gap = MainViewModel.networkGap;
    MainViewModel.networkGap = Duration.zero;
    addTearDown(() => MainViewModel.networkGap = gap);
    final library = createLibrary();
    final session = await signedInSession(library, tracks: [TestSupport.makeServerTrack('s1', 'Naima')]);
    await session.login('owner', 'password', true); // stays signed in, as after an earlier run
    // As on an iPhone: only asking for it tells of a change made in the background.
    var now = Network.none;
    final vm = MainViewModel(
      TestSupport.createEngine(),
      library,
      session,
      capabilities: DeviceCapabilities(kind: DeviceKind.phone, network: () => Stream.value(now)),
    );
    addTearDown(vm.dispose);
    await vm.start();
    vm.mobileStreamingQuality = StreamingQuality.dataSaver;
    Future<void> comeBack() async {
      await vm.resume();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    await comeBack();
    expect(session.isOfflineMode, isTrue);
    now = Network.wifi;
    await comeBack();
    expect((session.isOfflineMode, session.isLoggedIn), (false, true));
    expect(vm.audioEngine.streamingQuality, StreamingQuality.original);
    now = Network.mobile;
    await comeBack();
    expect(vm.audioEngine.streamingQuality, StreamingQuality.dataSaver);
    expect(vm.downloadService.isOnMobileData, isTrue);
  });

  testWidgets('a device without mobile data has no setting for it', (tester) async {
    AppPlatform.forTesting(system: 'linux');
    final library = createLibrary();
    library.initialize();
    final session = (await tester.runAsync(() => signedInSession(library)))!;
    final vm = createMainViewModel(library, null, session);
    addTearDown(vm.dispose);
    await showApp(tester, vm, const Size(1400, 900));
    vm.navigateTo(AppSection.settings);
    await settle(tester);
    expect(find.text(Localizer.get('DownloadsSyncMode'), skipOffstage: false), findsOneWidget);
    expect(find.text(Localizer.get('DownloadsSyncOnMobileData'), skipOffstage: false), findsNothing);
  });
}
