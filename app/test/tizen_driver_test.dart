// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';

import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wiretune/src/audio/tizen_driver.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// The TV's player as far as the driver sees it: a source takes until [loaded] completes, and it plays or it doesn't.
class _TvPlayer extends AudioplayersPlatformInterface {
  Completer<void> loaded = Completer();
  String? source;
  bool playing = false;
  int position = 0;
  bool failsPosition = false;

  @override
  Future<void> create(String playerId) async {}
  @override
  Future<void> dispose(String playerId) async {}
  @override
  Stream<AudioEvent> getEventStream(String playerId) => const Stream.empty();
  @override
  Future<void> setSourceUrl(String playerId, String url, {bool? isLocal, String? mimeType}) async {
    source = url;
    await loaded.future;
  }

  @override
  Future<void> setVolume(String playerId, double volume) async {}
  @override
  Future<void> seek(String playerId, Duration to) async => position = to.inMilliseconds;
  @override
  Future<void> stop(String playerId) async => playing = false;
  @override
  Future<void> pause(String playerId) async => playing = false;
  @override
  Future<void> resume(String playerId) async => playing = true;
  @override
  Future<int?> getCurrentPosition(String playerId) async =>
      failsPosition ? throw PlatformException(code: 'state') : position;

  /// What the driver never asks for.
  @override
  Object? noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// The TV's driver: what is asked of it while a track loads (a second or more on a TV) holds once it has.
void main() {
  setUpAll(useTempDataDirectory);

  late _TvPlayer tv;
  late TizenAudioDriver driver;
  const format = AudioFormat(codec: 'FLAC', sampleRate: 44100, bitsPerSample: 16, isLossless: true);

  setUp(() {
    AudioplayersPlatformInterface.instance = tv = _TvPlayer();
    driver = TizenAudioDriver();
  });
  tearDown(() => driver.dispose());

  test('paused while the track loads, it stays paused until it is played on', () async {
    final start = driver.play('http://server/1', format, Duration.zero);
    await pumpEventQueue();
    await driver.pause();
    tv.loaded.complete();
    await start;
    expect((driver.state, tv.playing), (PlaybackState.paused, false));

    await driver.resume();
    expect((driver.state, tv.playing), (PlaybackState.playing, true));
    final positions = <Duration>[];
    driver.positionChanged.listen(positions.add);
    tv.position = 4000;
    await until(() => positions.contains(const Duration(seconds: 4)), reason: 'its position is told again');
  });

  test('stopped while the track loads, it stays silent', () async {
    final start = driver.play('http://server/1', format, Duration.zero);
    await pumpEventQueue();
    await driver.stop();
    tv.loaded.complete();
    await start;
    expect((driver.state, tv.playing), (PlaybackState.stopped, false));
  });

  test('a position the player can\'t tell is no error; the next one is told', () async {
    tv
      ..loaded.complete()
      ..failsPosition = true;
    await driver.play('http://server/1', format, Duration.zero);
    await Future<void>.delayed(const Duration(milliseconds: 600)); // asked twice meanwhile
    final positions = <Duration>[];
    driver.positionChanged.listen(positions.add);
    tv
      ..failsPosition = false
      ..position = 7000;
    await until(() => positions.contains(const Duration(seconds: 7)));
    expect(driver.state, PlaybackState.playing);
  });
}
