// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The look has one scale of text sizes and one of corners (`FontSizes`, `Radii`): a number of its own on a page is a
/// size nobody chose.
void main() {
  final sources = [
    for (final file in Directory('lib/src').listSync(recursive: true).whereType<File>())
      if (file.path.endsWith('.dart')) (file.path, file.readAsLinesSync()),
  ];

  List<String> linesWith(RegExp number, {double from = 0}) => [
    for (final (path, lines) in sources)
      for (final (i, line) in lines.indexed)
        if (number.firstMatch(line) case final match? when double.parse(match[1]!) >= from)
          '$path:${i + 1}: ${line.trim()}',
  ];

  test('every text takes a size of the scale', () {
    expect(sources, isNotEmpty);
    expect(linesWith(RegExp(r'fontSize(?:: | = )(\d+(?:\.\d+)?)')), isEmpty);
  });

  test('every corner takes a radius of the scale (but for the round ends of thin lines)', () {
    expect(linesWith(RegExp(r'Radius\.circular\((\d+(?:\.\d+)?)\)'), from: 4), isEmpty);
  });
}
