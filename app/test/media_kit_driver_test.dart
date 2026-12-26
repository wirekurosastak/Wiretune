// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:path/path.dart' as p;
import 'package:wiretune/src/audio/media_kit_driver.dart';
import 'package:wiretune/src/platform.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// The driver against the real libmpv, as far as that needs no sound: what can't be opened fails, and says so. Skipped
/// where libmpv isn't installed.
void main() {
  setUpAll(useTempDataDirectory);
  setUp(() {
    Localizer.instance.setLanguage('en');
    AppPlatform.forTesting(system: 'linux');
  });

  final String? noPlayer = () {
    try {
      MediaKit.ensureInitialized();
      return null;
    } catch (e) {
      return 'libmpv: $e';
    }
  }();

  const format = AudioFormat(codec: 'FLAC', sampleRate: 44100, bitsPerSample: 16, isLossless: true);

  test('a missing file, a broken one and a server that is gone are failures, not a silence that "plays"', () async {
    final folder = Directory.systemTemp.createTempSync('wiretune_driver_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final broken = File(p.join(folder.path, 'broken.flac'))..writeAsBytesSync(List.filled(4000, 7));
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();

    final driver = MediaKitAudioDriver(allowDeviceSelection: false, enableSpectrum: false);
    addTearDown(driver.dispose);
    final failures = <String>[];
    driver.playbackFailed.listen(failures.add);
    for (final source in [p.join(folder.path, 'gone.flac'), broken.path, 'http://127.0.0.1:$port/track.flac']) {
      failures.clear();
      await driver.play(source, format, Duration.zero);
      expect(driver.state, PlaybackState.playing);
      await until(() => failures.isNotEmpty, reason: source);
      expect(driver.state, PlaybackState.error, reason: source);
      expect(failures.single, startsWith('Playback failed: '), reason: source);
    }
  }, skip: noPlayer);
  test('skipping quickly through tracks raises no error', () async {
    final driver = MediaKitAudioDriver(allowDeviceSelection: false, enableSpectrum: false);
    addTearDown(driver.dispose);
    // As the engine does it for each track: it is started, then given the one after it.
    Future<void> start(int track) async {
      await driver.play('/nowhere/$track.flac', format, Duration.zero);
      await driver.setNext('/nowhere/${track + 1}.flac');
    }

    final started = <Future<void>>[];
    for (var track = 0; track < 40; track++) {
      started.add(start(track));
      await Future<void>.delayed(Duration(milliseconds: track % 8 * 4));
    }
    await Future.wait(started);
  }, skip: noPlayer);
}
