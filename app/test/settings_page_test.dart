// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:wiretune/src/app.dart';
import 'package:wiretune/src/pages/settings/settings_parts.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/view_models/app_section.dart';
import 'package:wiretune/src/view_models/main_view_model.dart';
import 'package:wiretune/src/widgets/page_parts.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';
import 'shell_support.dart';

/// The Settings page and its cards, in the whole interface.
void main() {
  setUpShell();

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
        capabilities: DeviceCapabilities(kind: DeviceKind.phone, network: () => const Stream.empty()),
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
}
