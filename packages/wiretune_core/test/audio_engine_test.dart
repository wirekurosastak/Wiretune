// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// As on Linux, whose sound server pauses the players of an output that goes: one taken exclusively does.
class _PausedByTheSystem extends FakeAudioDriver {
  @override
  Future<void> initialize(AudioOutputDevice device, {required bool exclusive, required bool bitPerfect}) async {
    if (exclusive && state == PlaybackState.playing) await pause();
    await super.initialize(device, exclusive: exclusive, bitPerfect: bitPerfect);
  }
}

void main() {
  setUpAll(useTempDataDirectory);
  setUp(() => Localizer.instance.setLanguage('en'));

  test('bit-perfect locks the volume at unity gain, and the volume set before comes back after', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    engine.setVolume(0.75);
    expect(engine.volume, closeTo(0.75, 0.001));
    await engine.setBitPerfectMode(true);
    expect(engine.isBitPerfect, isTrue);
    expect(driver.volume, 1.0);

    engine.setVolume(0.5); // must stay at 0 dB: no digital attenuation of the bits
    expect(driver.volume, 1.0);
    expect(engine.volume, 1.0);

    await engine.setBitPerfectMode(false);
    expect(engine.volume, closeTo(0.75, 0.001));
    expect(driver.volume, closeTo(0.75, 0.001));
  });

  test('muting sends zero to the driver, but never in bit-perfect mode', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    engine.setVolume(0.6);
    engine.setMuted(true);
    expect(driver.volume, 0.0);
    expect(engine.volume, 0.0);
    engine.setMuted(false);
    expect(driver.volume, closeTo(0.6, 0.001));

    await engine.setBitPerfectMode(true);
    engine.setMuted(true);
    expect(driver.volume, 1.0);
  });

  test('bit-perfect switches exclusive on; switching exclusive off switches bit-perfect off', () async {
    final engine = TestSupport.createEngine();
    await engine.setBitPerfectMode(true);
    expect(engine.isBitPerfect, isTrue);
    expect(engine.isExclusiveMode, isTrue);

    await engine.setExclusiveMode(false);
    expect(engine.isExclusiveMode, isFalse);
    expect(engine.isBitPerfect, isFalse);

    await engine.setExclusiveMode(true);
    expect(engine.isExclusiveMode, isTrue);
    expect(engine.isBitPerfect, isFalse);
  });

  test(
    'when the device of exclusive and bit-perfect is gone, the default output takes over without the modes',
    () async {
      const systemDefault = AudioOutputDevice(id: 'auto', name: 'Default', driverType: 'System', isDefault: true);
      final driver = FakeAudioDriver(devices: [systemDefault, TestSupport.capableDevice]);
      final engine = WiretuneAudioEngine(driver);
      await engine.ready;
      engine.setVolume(0.4);
      await engine.setBitPerfectMode(true);
      expect((engine.isExclusiveMode, engine.isBitPerfect, driver.device?.id), (true, true, 'hw:1,0'));

      driver.devices = [systemDefault]; // the DAC was unplugged
      await engine.refreshDevices();
      expect(engine.currentDevice?.id, 'auto');
      expect((engine.isExclusiveMode, engine.isBitPerfect), (false, false));
      expect((driver.isExclusive, driver.isBitPerfect), (false, false));
      expect(driver.volume, closeTo(0.4, 0.001)); // the volume from before bit-perfect is back
    },
  );

  test('a track that waits for its stream token does not start after the one skipped to', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    final token = Completer<String?>();
    final streamed = TestSupport.makeServerTrack('s1', 'Streamed');
    final downloaded = TestSupport.makeServerTrack('s2', 'Downloaded');
    engine
      ..setStreamTokenProvider(() => token.future)
      ..setOfflineCopyProvider((t) => t.id == 's2' ? '/copies/s2.flac' : null);

    final first = engine.playTrack(streamed);
    await engine.playTrack(downloaded); // skipped to before the token arrived
    token.complete('stream-token');
    await first;

    expect(driver.playCalls, 1);
    expect(driver.lastSource, '/copies/s2.flac');
    expect(engine.currentTrack?.id, 's2');

    // Stopping while a token is on its way: nothing starts either.
    final again = Completer<String?>();
    engine.setStreamTokenProvider(() => again.future);
    final pending = engine.playTrack(streamed);
    await engine.stop();
    again.complete('stream-token');
    await pending;
    expect(driver.playCalls, 1);
  });

  test('a mode no device supports stays off and is reported', () async {
    final engine = TestSupport.createEngine(null, [TestSupport.sharedOnlyDevice]);
    final failures = <String>[];
    engine.playbackFailed.listen(failures.add);

    await engine.setExclusiveMode(true);
    await engine.setBitPerfectMode(true);

    expect(engine.isExclusiveMode, isFalse);
    expect(engine.isBitPerfect, isFalse);
    expect(failures, hasLength(2));
  });

  test('exclusive mode picks the hardware device of the shared sink\'s card, and back', () async {
    const sink = AudioOutputDevice(
      id: 'pw_81',
      name: 'SMSL USB AUDIO Pro',
      driverType: 'PipeWire',
      hardwareCard: 'SMSL USB DAC',
      isDefault: true,
    );
    const direct = AudioOutputDevice(
      id: 'hw:2,0',
      name: 'Direct ALSA: SMSL USB AUDIO',
      driverType: 'ALSA Direct',
      hardwareCard: 'SMSL USB AUDIO',
      isExclusiveSupported: true,
      isBitPerfectSupported: true,
    );
    final engine = TestSupport.createEngine(null, [sink, direct]);
    await engine.ready;
    expect(engine.currentDevice?.id, 'pw_81');

    await engine.setExclusiveMode(true);
    expect(engine.currentDevice?.id, 'hw:2,0');
    await engine.setExclusiveMode(false);
    expect(engine.currentDevice?.id, 'pw_81');
  });

  test('the signal path describes the modes', () async {
    final engine = TestSupport.createEngine();
    await engine.playTrack(
      Track(
        title: 'Test Track',
        artist: 'Test Artist',
        format: const AudioFormat(sampleRate: 44100, bitsPerSample: 16),
        filePath: '/path/to/test.flac',
      ),
    );
    expect(engine.signalPathDescription, contains('Shared mode'));
    await engine.setExclusiveMode(true);
    expect(engine.signalPathDescription, contains('Exclusive mode'));
    await engine.setBitPerfectMode(true);
    expect(engine.signalPathDescription, contains('Bit-perfect requested'));
    expect(engine.signalPathDescription, contains('no gain'));
    expect(engine.signalPathDescription, contains('Local file'));
  });

  group('the signal path says what the output really is', () {
    Track track({int rate = 96000, int bits = 24, bool lossless = true}) => Track(
      title: 'Test Track',
      artist: 'Test Artist',
      format: AudioFormat(
        sampleRate: rate,
        bitsPerSample: bits,
        isLossless: lossless,
        codec: lossless ? 'FLAC' : 'MP3',
      ),
      filePath: '/path/to/test.flac',
    );

    Future<(WiretuneAudioEngine, FakeAudioDriver)> start(Track playing, AudioOutputInfo? output) async {
      final driver = FakeAudioDriver()
        ..reportsOutput = true
        ..output = output;
      final engine = WiretuneAudioEngine(driver);
      addTearDown(engine.dispose);
      await engine.ready;
      await engine.playTrack(playing);
      return (engine, driver);
    }

    test('only once the player has opened it, and then in the description', () async {
      final (engine, driver) = await start(track(), null);
      expect(engine.measuredOutput, isNull);
      expect(engine.signalPathDescription, isNot(contains('Actual output')));

      driver.output = const AudioOutputInfo(sampleRate: 96000, sampleFormat: 's32', channels: 2, backend: 'alsa');
      await until(() => engine.measuredOutput != null, within: const Duration(seconds: 3));
      expect(engine.signalPathDescription, contains('Actual output: 96 kHz, s32, 2 ch, alsa'));
      expect(engine.signalPathDescription, isNot(contains('resampled')));
      expect(engine.signalPathDescription, isNot(contains('less bit depth')));
    });

    test('and says so when the rate or the bit depth is not the file\'s', () async {
      final (engine, _) = await start(
        track(rate: 96000, bits: 24),
        const AudioOutputInfo(sampleRate: 48000, sampleFormat: 's16', channels: 2),
      );
      await until(() => engine.measuredOutput != null);
      expect(
        engine.signalPathDescription,
        contains('Actual output: 48 kHz, s16, 2 ch – resampled, the source is 96 kHz'),
      );
      expect(engine.signalPathDescription, contains('less bit depth than the file'));
    });

    test('says nothing against a lossy file, which has no bit depth to keep', () async {
      final (engine, _) = await start(
        track(rate: 44100, bits: 16, lossless: false),
        const AudioOutputInfo(sampleRate: 48000, sampleFormat: 'float'),
      );
      await until(() => engine.measuredOutput != null);
      expect(engine.signalPathDescription, contains('Actual output: 48 kHz, float'));
      expect(engine.signalPathDescription, isNot(contains('resampled')));
    });

    test('is read again for the next track, and forgotten when playback stops', () async {
      final (engine, driver) = await start(
        track(rate: 44100, bits: 16),
        const AudioOutputInfo(sampleRate: 44100, sampleFormat: 's16'),
      );
      await until(() => engine.measuredOutput != null);

      driver.output = const AudioOutputInfo(sampleRate: 96000, sampleFormat: 's32');
      var measured = 0;
      engine.outputMeasured.listen((_) => measured++);
      await engine.playTrack(track());
      await until(() => measured == 1);
      expect(engine.measuredOutput?.sampleRate, 96000);

      await engine.stop();
      expect(engine.measuredOutput, isNull);
    });

    test('knows the bits of the formats the player names', () {
      int? bits(String format) => AudioOutputInfo(sampleRate: 44100, sampleFormat: format).bitsPerSample;
      expect(
        [bits('s16'), bits('s24'), bits('s32'), bits('s32p'), bits('u8'), bits('float'), bits('floatp')],
        [16, 24, 32, 32, 8, 32, 32],
      );
      expect([bits('double'), bits('mystery')], [64, null]);
    });
  });

  test('the next track is handed to the driver ahead, again after a new start, and takes over gaplessly', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    await engine.ready;
    final a = TestSupport.makeTrack('a', 'A');
    final b = TestSupport.makeTrack('b', 'B');
    final changes = <Track?>[];
    engine.trackChanged.listen(changes.add);

    await engine.setNextTrack(b);
    await engine.playTrack(a);
    expect(driver.nextSource, b.filePath, reason: 'given again once the new track started');

    driver.simulateGaplessEnd();
    expect(engine.currentTrack, b);
    expect(changes, [a, b]);
    expect(driver.playCalls, 1);

    await engine.setNextTrack(null);
    expect(driver.nextSource, isNull);
  });

  test('volume normalization reaches the driver and the signal path, which leaves it out for bit-perfect', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    await engine.ready;
    await engine.playTrack(TestSupport.makeTrack('a', 'A'));
    expect(engine.signalPathDescription, isNot(contains('normalization')));
    engine.setNormalization(VolumeNormalization.album);
    expect(driver.normalization, VolumeNormalization.album);
    expect(engine.signalPathDescription, contains('volume normalization: Per album'));
    await engine.setBitPerfectMode(true);
    expect(engine.signalPathDescription, isNot(contains('normalization')));
  });

  test('changing the device mid-track restarts the track at the current position', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver, [TestSupport.sharedOnlyDevice, TestSupport.capableDevice]);
    await engine.ready;
    await engine.playTrack(TestSupport.makeTrack('a', 'A'));
    await engine.seek(const Duration(seconds: 30));

    await engine.setOutputDevice(TestSupport.capableDevice);
    expect(driver.playCalls, 2);
    expect(driver.currentPosition, const Duration(seconds: 30));
    expect(driver.device?.id, TestSupport.capableDevice.id);
  });

  test('server tracks get the stream token appended, local tracks play from their path', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    var asked = 0;
    engine.setStreamTokenProvider(() async {
      asked++;
      return 'tok+en';
    });

    await engine.playTrack(TestSupport.makeServerTrack('s', 'Server'));
    expect(driver.lastSource, 'http://server/api/stream/s?token=tok%2Ben');
    await engine.playTrack(TestSupport.makeTrack('l', 'Local'));
    expect(driver.lastSource, '/music/l.flac');
    expect(asked, 1); // only server tracks need a token
  });

  test('offline a track plays from the cache in any quality; online only in the one asked for', () async {
    final folder = Directory.systemTemp.createTempSync('wiretune_engine_cache_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final kept = TestSupport.makeServerTrack('s', 'Kept on mobile data');
    final file = File(p.join(folder.path, '${WiretuneAudioEngine.cacheKey(kept, StreamingQuality.high)}.opus'))
      ..writeAsBytesSync([1, 2, 3]);
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver)..setStreamCache(StreamCache(folder.path));
    expect(engine.fetches(kept), isTrue, reason: 'the original is asked for');
    await engine.playTrack(kept);
    expect(driver.lastSource, isNot(file.path));

    // Given to the driver as the next one already: it is given again, as the file.
    await engine.setNextTrack(kept);
    expect(driver.nextSource, isNot(file.path));
    engine.isOffline = true;
    await pumpEventQueue();
    expect(driver.nextSource, file.path);
    expect(engine.fetches(kept), isFalse);
    await engine.playTrack(kept);
    expect(driver.lastSource, file.path);
    expect(engine.fetches(TestSupport.makeServerTrack('other', 'Never played')), isTrue);
  });

  test("a next track that can't be fetched is the server's doing, also after a downloaded one", () async {
    Localizer.instance.setLanguage('en');
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver)
      ..setOfflineCopyProvider((track) => track.id == 'here' ? '/downloads/here.flac' : null);
    final failures = <String>[];
    engine.playbackFailed.listen(failures.add);
    await engine.playTrack(TestSupport.makeServerTrack('here', 'Downloaded'));
    await engine.setNextTrack(TestSupport.makeServerTrack('away', 'Not downloaded'));
    driver.playbackFailed.emit('Playback failed: Failed to open http://server/api/stream/away.');
    driver.playbackFailed.emit('Playback failed: Failed to open /downloads/here.flac.');
    expect(failures, [
      "The server can't be reached, or can't send this track.",
      'Playback failed: Failed to open /downloads/here.flac.',
    ]);
  });

  test('a track the cache has kept starts without asking the server for a token', () async {
    final folder = Directory.systemTemp.createTempSync('wiretune_engine_cache_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final kept = TestSupport.makeServerTrack('s', 'Kept');
    final file = File(p.join(folder.path, '${WiretuneAudioEngine.cacheKey(kept, null)}.flac'))
      ..writeAsBytesSync([1, 2, 3]);
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver)
      ..setStreamCache(StreamCache(folder.path, workDirectory: p.join(folder.path, 'work')))
      // A server out of reach answers only once the request has timed out.
      ..setStreamTokenProvider(() => Completer<String?>().future);
    await engine.playTrack(kept).timeout(const Duration(seconds: 2));
    expect(driver.lastSource, file.path);
    await engine.setNextTrack(kept).timeout(const Duration(seconds: 2));
    expect(driver.nextSource, file.path);
  });

  test('bit-perfect switched on while a cached conversion plays asks for the original with a token', () async {
    final folder = Directory.systemTemp.createTempSync('wiretune_engine_cache_');
    addTearDown(() => folder.deleteSync(recursive: true));
    final kept = TestSupport.makeServerTrack('s', 'Kept as Opus');
    final file = File(p.join(folder.path, '${WiretuneAudioEngine.cacheKey(kept, StreamingQuality.dataSaver)}.opus'))
      ..writeAsBytesSync([1, 2, 3]);
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver)
      ..setStreamCache(StreamCache(folder.path))
      ..setStreamTokenProvider(() async => 'token');
    await engine.setStreamingQuality(StreamingQuality.dataSaver);
    await engine.playTrack(kept);
    expect(driver.lastSource, file.path);
    await engine.setBitPerfectMode(true);
    expect(driver.lastSource, 'http://server/api/stream/s?token=token');
  });

  test('a server track that plays to its end, alone or into the next, is handed to the cache to keep', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    final cache = _FinishedTracks();
    engine.setStreamCache(cache);
    final first = TestSupport.makeServerTrack('s1', 'One');
    final second = TestSupport.makeServerTrack('s2', 'Two');

    await engine.playTrack(first);
    await engine.setNextTrack(second);
    driver.simulateGaplessEnd();
    expect(cache.finished, [WiretuneAudioEngine.cacheKey(first, null)]);
    driver.simulateTrackEnded();
    expect(cache.finished.last, WiretuneAudioEngine.cacheKey(second, null));

    // A local track is nothing for the cache.
    await engine.playTrack(TestSupport.makeTrack('l', 'Local'));
    driver.simulateTrackEnded();
    expect(cache.finished, hasLength(2));
  });

  test('a fresh stream token is asked for each time a server track starts, and the old one kept on failure', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    var issued = 0;
    engine.setStreamTokenProvider(() async => 'fresh-${++issued}');
    final remote = TestSupport.makeServerTrack('s1', 'Remote');

    await engine.playTrack(remote);
    expect(driver.lastSource, 'http://server/api/stream/s1?token=fresh-1');
    await engine.playTrack(remote);
    expect(driver.lastSource, 'http://server/api/stream/s1?token=fresh-2');

    engine.setStreamTokenProvider(() async => throw const ServerRequestException('server unreachable'));
    await engine.playTrack(remote);
    expect(driver.lastSource, 'http://server/api/stream/s1?token=fresh-2');
  });

  group('streaming quality', () {
    Track lossy(String id, int kbps) => Track(
      id: id,
      title: id,
      streamUrl: 'http://server/api/stream/$id',
      format: AudioFormat(codec: 'MP3', bitrateKbps: kbps, isLossless: false),
    );

    (FakeAudioDriver, WiretuneAudioEngine) engineWithToken() {
      final driver = FakeAudioDriver();
      final engine = TestSupport.createEngine(driver)..setStreamTokenProvider(() async => 'tok');
      return (driver, engine);
    }

    test('is the original file unless the listener asked for less', () async {
      final (driver, engine) = engineWithToken();
      expect(engine.streamingQuality, StreamingQuality.original);
      await engine.playTrack(TestSupport.makeServerTrack('s', 'Server'));
      expect(driver.lastSource, 'http://server/api/stream/s?token=tok');
      expect(engine.signalPathDescription, contains('Server stream (lossless, no transcoding)'));
    });

    test('asks the server for Opus at the bitrate of the choice, token and all', () async {
      final (driver, engine) = engineWithToken();
      for (final (quality, kbps) in [
        (StreamingQuality.high, 160),
        (StreamingQuality.normal, 96),
        (StreamingQuality.dataSaver, 48),
      ]) {
        await engine.setStreamingQuality(quality);
        await engine.playTrack(TestSupport.makeServerTrack('s', 'Server'));
        expect(driver.lastSource, 'http://server/api/stream/s?format=opus&bitrate=$kbps&token=tok');
        expect(engine.signalPathDescription, contains('converted by the server to Opus, $kbps kbps'));
      }
      await engine.setStreamingQuality(StreamingQuality.original);
      await engine.playTrack(TestSupport.makeServerTrack('s', 'Server'));
      expect(driver.lastSource, 'http://server/api/stream/s?token=tok');
    });

    test('asks without a token when there is none', () async {
      final driver = FakeAudioDriver();
      final engine = TestSupport.createEngine(driver);
      await engine.setStreamingQuality(StreamingQuality.normal);
      await engine.playTrack(TestSupport.makeServerTrack('s', 'Server'));
      expect(driver.lastSource, 'http://server/api/stream/s?format=opus&bitrate=96');
    });

    test('holds from the next track on, and what plays says what it plays as', () async {
      final (_, engine) = engineWithToken();
      final (first, second) = (TestSupport.makeServerTrack('a', 'First'), TestSupport.makeServerTrack('b', 'Second'));
      await engine.playTrack(first);
      await engine.setStreamingQuality(StreamingQuality.dataSaver);
      expect(engine.playingFormat, first.format);
      expect(engine.signalPathDescription, isNot(contains('Opus')));

      await engine.playTrack(second);
      expect(engine.playingFormat?.tagSpec, 'OPUS 48kbps');
      expect(engine.signalPathDescription, contains('Opus, 48 kbps'));
    });

    test('leaves local files, downloaded copies and bit-perfect output alone', () async {
      final (driver, engine) = engineWithToken();
      await engine.setStreamingQuality(StreamingQuality.dataSaver);

      await engine.playTrack(TestSupport.makeTrack('l', 'Local'));
      expect(driver.lastSource, '/music/l.flac');

      final remote = TestSupport.makeServerTrack('s', 'Server');
      engine.setOfflineCopyProvider((_) => '/copies/s.flac');
      await engine.playTrack(remote);
      expect(driver.lastSource, '/copies/s.flac');
      engine.setOfflineCopyProvider(null);

      await engine.setBitPerfectMode(true);
      await engine.playTrack(remote);
      expect(driver.lastSource, 'http://server/api/stream/s?token=tok');
      expect(engine.isConverted(remote), isFalse);
      await engine.setBitPerfectMode(false);
      await engine.playTrack(remote);
      expect(driver.lastSource, contains('format=opus&bitrate=48'));
    });

    test('is not asked of a lossy file that is at or below the bitrate: the server would send it as it is', () async {
      final (driver, engine) = engineWithToken();
      await engine.setStreamingQuality(StreamingQuality.normal);

      await engine.playTrack(lossy('small', 96));
      expect(driver.lastSource, 'http://server/api/stream/small?token=tok');
      expect(engine.signalPathDescription, contains('Server stream (direct, no transcoding)'));
      await engine.playTrack(lossy('big', 320));
      expect(driver.lastSource, 'http://server/api/stream/big?format=opus&bitrate=96&token=tok');
    });

    test("is not asked of a server that can't convert, and the signal path says what arrives", () async {
      final (driver, engine) = engineWithToken();
      await engine.setStreamingQuality(StreamingQuality.dataSaver);
      final track = TestSupport.makeServerTrack('s', 'Server');
      await engine.setNextTrack(track);
      expect(driver.nextSource, contains('format=opus'));

      await engine.setServerConverts(false);
      expect(driver.nextSource, 'http://server/api/stream/s?token=tok', reason: 'the next track is offered again');
      await engine.playTrack(track);
      expect(driver.lastSource, 'http://server/api/stream/s?token=tok');
      expect(engine.isConverted(track), isFalse);
      expect(engine.signalPathDescription, isNot(contains('48')));
    });

    test('changes the next track at once, and not the one that plays', () async {
      final (driver, engine) = engineWithToken();
      await engine.playTrack(TestSupport.makeServerTrack('a', 'A'));
      await engine.setNextTrack(TestSupport.makeServerTrack('b', 'B'));
      expect(driver.nextSource, 'http://server/api/stream/b?token=tok');
      final plays = driver.playCalls;

      await engine.setStreamingQuality(StreamingQuality.dataSaver);
      expect(driver.nextSource, 'http://server/api/stream/b?format=opus&bitrate=48&token=tok');
      expect(driver.playCalls, plays, reason: 'the track that plays is not restarted');
    });
  });

  test(
    'music plays on as its output is taken exclusively, though the system pauses it for the output that went',
    () async {
      final driver = _PausedByTheSystem();
      final engine = TestSupport.createEngine(driver);
      await engine.playTrack(TestSupport.makeTrack('l', 'Local'));
      await engine.setExclusiveMode(true);
      expect((driver.isExclusive, driver.state), (true, PlaybackState.playing));

      await engine.pause();
      await engine.setExclusiveMode(false);
      expect(driver.state, PlaybackState.paused, reason: 'paused before, and after');
    },
  );

  test('a track without a source is reported, not played', () async {
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    final failures = <String>[];
    engine.playbackFailed.listen(failures.add);
    await engine.playTrack(Track(title: 'Nowhere', filePath: ''));
    expect(driver.playCalls, 0);
    expect(failures.single, contains('Nowhere'));
  });

  test("a stream that can't be opened is the server's doing, told without its address; a file's error stays", () async {
    Localizer.instance.setLanguage('en');
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver);
    final failures = <String>[];
    engine.playbackFailed.listen(failures.add);
    await engine.playTrack(TestSupport.makeServerTrack('s', 'Naima'));
    driver.simulateFailure('Playback failed: Failed to open http://127.0.0.1:35243/secret/s.flac.');
    expect(failures.last, allOf(contains('server'), isNot(contains('127.0.0.1'))));

    driver.simulateFailure('Playback failed: Failed to recognize file format.');
    expect(failures.last, contains('file format'), reason: 'it came, and is broken');
    await engine.playTrack(TestSupport.makeTrack('l', 'Local'));
    driver.simulateFailure('Playback failed: Failed to open /music/l.flac.');
    expect(failures.last, contains('/music/l.flac'));
  });

  test('switching to a device without bit-perfect support turns bit-perfect mode off', () async {
    const exclusiveOnlyDevice = AudioOutputDevice(
      id: 'excl_only',
      name: 'Exclusive Only DAC',
      driverType: 'ALSA Direct',
      isExclusiveSupported: true,
      isBitPerfectSupported: false,
    );
    final engine = TestSupport.createEngine(null, [
      TestSupport.capableDevice,
      exclusiveOnlyDevice,
      TestSupport.sharedOnlyDevice,
    ]);
    await engine.ready;
    engine.setVolume(0.7);
    await engine.setBitPerfectMode(true);
    expect(engine.isBitPerfect, isTrue);
    expect(engine.volume, 1.0);

    // Switch to device supporting exclusive mode but NOT bit-perfect
    await engine.setOutputDevice(exclusiveOnlyDevice);
    expect(engine.isBitPerfect, isFalse);
    expect(engine.isExclusiveMode, isTrue);
    expect(engine.volume, closeTo(0.7, 0.001));

    // Bit-perfect on the capable device again, then the switch to a shared-only one
    await engine.setOutputDevice(TestSupport.capableDevice);
    await engine.setBitPerfectMode(true);
    expect(engine.isBitPerfect, isTrue);

    await engine.setOutputDevice(TestSupport.sharedOnlyDevice);
    expect(engine.isBitPerfect, isFalse);
    expect(engine.isExclusiveMode, isFalse);
    expect(engine.volume, closeTo(0.7, 0.001));
  });
}

/// A cache that only notes which tracks played to their end.
class _FinishedTracks extends StreamCache {
  _FinishedTracks() : super('/nowhere');

  final List<String> finished = [];

  @override
  Future<void> finish(String key, String extension) async => finished.add(key);
}
