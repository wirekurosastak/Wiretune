// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/widgets/ambient.dart';

/// The cover's wash behind the pages: light covers are held back so that text on them reads.
void main() {
  Color deepened(Color color) {
    int channel(double value) => (value * 255).round();
    final rgba = Uint8List.fromList([channel(color.r), channel(color.g), channel(color.b), 255]);
    AmbientArtwork.deepen(rgba);
    return Color.fromARGB(rgba[3], rgba[0], rgba[1], rgba[2]);
  }

  test('a white or a pastel cover gives a wash no lighter than a mid-tone one', () {
    for (final light in const [Color(0xFFFFFFFF), Color(0xFFFFE3E3), Color(0xFFFFF176), Color(0xFFD95588)]) {
      expect(deepened(light).computeLuminance(), lessThan(0.28), reason: '$light');
    }
  });

  test('it keeps its hue, and a dark or a mid-tone cover stays as it is', () {
    const pink = Color(0xFFFF8FB0);
    expect(HSVColor.fromColor(deepened(pink)).hue, closeTo(HSVColor.fromColor(pink).hue, 2));
    for (final deep in const [Color(0xFF000000), Color(0xFF1B3A5C), Color(0xFF7A1F1F)]) {
      expect(deepened(deep), deep);
    }
  });
}
