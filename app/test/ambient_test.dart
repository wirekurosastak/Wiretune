// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/widgets/ambient.dart';

/// The cover's wash behind the pages: light covers are held back so that text on them reads.
void main() {
  /// The wash of a cover that is all [colour], in its middle.
  Future<Color> washOf(Color colour) async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(colour, BlendMode.src);
    final wash = await AmbientArtwork.soften(await recorder.endRecording().toImage(8, 8));
    final pixels = (await wash.toByteData())!;
    final at = (wash.width * (wash.height ~/ 2) + wash.width ~/ 2) * 4;
    return Color.fromARGB(255, pixels.getUint8(at), pixels.getUint8(at + 1), pixels.getUint8(at + 2));
  }

  testWidgets('a white or a pastel cover gives a wash dark enough for text, in its own hue', (tester) async {
    await tester.runAsync(() async {
      for (final light in const [Color(0xFFFFFFFF), Color(0xFFFFE3E3), Color(0xFFFFF176), Color(0xFFD95588)]) {
        expect((await washOf(light)).computeLuminance(), lessThan(0.28), reason: '$light');
      }
      const pink = Color(0xFFFFB0C8);
      expect(HSVColor.fromColor(await washOf(pink)).hue, closeTo(HSVColor.fromColor(pink).hue, 8));
    });
  });
}
