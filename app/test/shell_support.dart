// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/app.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune/src/view_models/main_view_model.dart';
import 'package:wiretune/src/widgets/ambient.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// What the tests of the whole interface share: set up once in each file's `main`.
void setUpShell() {
  setUpAll(useTempDataDirectory);
  setUp(() {
    Localizer.instance.setLanguage('en');
    AppPlatform.forTesting();
  });
}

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

/// A PNG cover of one [colour], in a temporary folder.
Future<String> colourCover(String name, Color colour) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(colour, BlendMode.src);
  final image = await recorder.endRecording().toImage(8, 8);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return (File(
    '${Directory.systemTemp.createTempSync('wiretune_accent_').path}/$name.png',
  )..writeAsBytesSync(png!.buffer.asUint8List())).path;
}
