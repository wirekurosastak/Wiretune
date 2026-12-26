// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:wiretune_core/testing.dart';
import 'package:wiretune_core/wiretune_core.dart';

/// The cache of streamed tracks: the relay passes the server's answer on and keeps a track once all of it came by.
void main() {
  late Directory folder;
  late HttpServer server;
  late StreamCache cache;
  final track = Uint8List.fromList(List.generate(300 * 1024, (i) => Random(i).nextInt(256)));
  var served = 0;

  /// While set, the server sends the first half of its next answer and the rest once this completes.
  Completer<void>? hold;

  /// A server that sends the track, or the range asked for, as Wiretune's does.
  Future<void> serve(HttpRequest request) async {
    if (!request.uri.path.startsWith('/api/stream/')) {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final range = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(request.headers.value('range') ?? '');
    final start = range == null ? 0 : int.parse(range[1]!);
    final end = range == null || range[2]!.isEmpty ? track.length - 1 : int.parse(range[2]!);
    final response = request.response
      ..headers.contentType = ContentType('audio', 'flac')
      ..headers.set('accept-ranges', 'bytes')
      ..contentLength = end - start + 1;
    if (range != null) {
      response
        ..statusCode = 206
        ..headers.set('content-range', 'bytes $start-$end/${track.length}');
    }
    served += end - start + 1;
    final held = hold;
    hold = null;
    if (held == null) {
      response.add(track.sublist(start, end + 1));
    } else {
      final middle = (start + end) ~/ 2;
      response.add(track.sublist(start, middle));
      await response.flush();
      await held.future;
      response.add(track.sublist(middle, end + 1));
    }
    await response.close();
  }

  setUpAll(useTempDataDirectory);

  setUp(() async {
    folder = Directory.systemTemp.createTempSync('wiretune_stream_cache_');
    served = 0;
    hold = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(serve);
    cache = StreamCache(folder.path);
    await cache.start();
  });

  tearDown(() async {
    await cache.close();
    await server.close(force: true);
    folder.deleteSync(recursive: true);
  });

  String upstream(String name) => 'http://127.0.0.1:${server.port}/api/stream/$name?token=secret';

  Future<http.Response> get(String url, [String? range]) => http.get(Uri.parse(url), headers: {'range': ?range});

  test('a track streamed whole is kept, and played from the disk the next time', () async {
    final relay = cache.sourceFor('t1-v1', 'flac', upstream('t1'));
    expect(relay, startsWith('http://127.0.0.1:'));
    expect(relay, isNot(contains('token')), reason: "the server's address stays in the app");

    final answer = await get(relay);
    expect(answer.statusCode, 200);
    expect(answer.bodyBytes, track);
    expect(served, track.length);

    final kept = cache.sourceFor('t1-v1', 'flac', upstream('t1'));
    expect(kept, p.join(folder.path, 't1-v1.flac'), reason: 'an audio file, as Android wants in the music folder');
    expect(File(kept).readAsBytesSync(), track);
    expect(cache.has('t1-v1', 'flac'), isTrue);
  });

  test('a track kept meanwhile answers from the disk at its relay address, without the server', () async {
    final relay = cache.sourceFor('t7', 'flac', upstream('t7'));
    await get(relay);
    expect(cache.has('t7', 'flac'), isTrue);
    served = 0;

    // The player still holds the relay's address: a jump in the track, the spectrum decoding it.
    final whole = await get(relay);
    expect(whole.statusCode, 200);
    expect(whole.bodyBytes, track);
    final piece = await get(relay, 'bytes=1000-1999');
    expect((piece.statusCode, piece.headers['content-range']), (206, 'bytes 1000-1999/${track.length}'));
    expect(piece.bodyBytes, track.sublist(1000, 2000));
    expect((await get(relay, 'bytes=250000-')).bodyBytes, track.sublist(250000));
    expect(served, 0, reason: 'the server is not asked for a track that is here');
    expect((await get(relay, 'bytes=${track.length}-')).statusCode, 416);

    // Nothing is left to fill in or to fetch at the track's end.
    await cache.finish('t7', 'flac');
    expect(served, 0);
    expect([for (final f in folder.listSync()) p.basename(f.path)]..sort(), ['.nomedia', 't7.flac']);
  });

  test('two streams of a track ending one after the other keep it once', () async {
    final relay = cache.sourceFor('t8', 'flac', upstream('t8'));
    // The player's and the spectrum's: the first is still half way when the second has brought the whole track.
    final release = hold = Completer<void>();
    final slow = get(relay);
    await until(() => hold == null);
    await get(relay);
    expect(cache.has('t8', 'flac'), isTrue);

    final log = File(WiretuneLog.logPath!);
    final before = log.lengthSync();
    release.complete();
    expect((await slow).bodyBytes, track);
    await Future<void>.delayed(const Duration(milliseconds: 50)); // the relay ends its side of it
    expect(log.readAsStringSync().substring(before), isNot(contains("couldn't be kept")));
    expect(File(p.join(folder.path, 't8.flac')).readAsBytesSync(), track);
  });

  test("the pieces a player's seeks ask for add up to the track", () async {
    final relay = cache.sourceFor('t2', 'flac', upstream('t2'));
    final first = await get(relay, 'bytes=0-99999');
    expect(first.statusCode, 206);
    expect(first.bodyBytes, track.sublist(0, 100000));
    expect(cache.has('t2', 'flac'), isFalse);

    expect((await get(relay, 'bytes=200000-')).bodyBytes, track.sublist(200000));
    expect(cache.has('t2', 'flac'), isFalse, reason: 'a gap in the middle');
    await get(relay, 'bytes=90000-210000');
    expect(cache.has('t2', 'flac'), isTrue);
    expect(File(cache.sourceFor('t2', 'flac', upstream('t2'))).readAsBytesSync(), track);
    expect(served, 100000 + (track.length - 200000) + 120001, reason: 'nothing fetched but what the player asked for');
  });

  test('a track played to its end after a jump is kept, only the part jumped over fetched for it', () async {
    final relay = cache.sourceFor('t6', 'flac', upstream('t6'));
    await get(relay, 'bytes=0-49999');
    await get(relay, 'bytes=250000-');
    expect(cache.has('t6', 'flac'), isFalse);
    served = 0;

    await cache.finish('t6', 'flac');
    expect(cache.has('t6', 'flac'), isTrue);
    expect(File(cache.sourceFor('t6', 'flac', upstream('t6'))).readAsBytesSync(), track);
    expect(served, 200000, reason: 'the gap alone');

    // A track that didn't stream through the cache, or is kept already: nothing to do.
    served = 0;
    await cache.finish('t6', 'flac');
    await cache.finish('never-played', 'flac');
    expect(served, 0);
  });

  test('a server gone in the middle of a track is no answer, so that the player asks again', () async {
    final playing = cache.sourceFor('t9', 'flac', upstream('t9'));
    final next = cache.sourceFor('t10', 'flac', upstream('t10'));
    await get(playing, 'bytes=0-999');
    final port = server.port;
    await server.close(force: true);
    await expectLater(get(playing, 'bytes=1000-'), throwsA(isA<http.ClientException>()));
    expect((await get(next)).statusCode, 502, reason: 'one not begun');

    server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.listen(serve);
    expect((await get(playing, 'bytes=1000-')).bodyBytes, track.sublist(1000));
    expect(cache.has('t9', 'flac'), isTrue);
  });

  test('a server gone silent in the middle of a track counts as gone', () async {
    final silence = StreamCache.silence;
    addTearDown(() => StreamCache.silence = silence);
    StreamCache.silence = const Duration(milliseconds: 100);
    final release = hold = Completer<void>();
    addTearDown(release.complete);
    await expectLater(
      get(cache.sourceFor('t11', 'flac', upstream('t11'))).timeout(const Duration(seconds: 3)),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('a track only partly played is not kept, nor is a refusal', () async {
    await get(cache.sourceFor('t3', 'flac', upstream('t3')), 'bytes=0-999');
    expect(cache.has('t3', 'flac'), isFalse);
    List<String> files([Directory? of]) => [for (final f in (of ?? folder).listSync()) p.basename(f.path)]..sort();
    final work = Directory(cache.workDirectory);
    expect(files(), ['.nomedia'], reason: 'only whole tracks are seen there, and other music apps leave it alone');
    expect(files(work), ['t3.part.flac'], reason: "in the app's own folder");
    await cache.close();
    // What an earlier version left in the folder of the kept tracks.
    File(p.join(folder.path, 'old.part.flac')).writeAsBytesSync([1, 2, 3]);

    // Restarted: what was left unfinished is gone.
    cache = StreamCache(folder.path);
    await cache.start();
    expect(files(), ['.nomedia']);
    expect(files(work), isEmpty);

    final missing = cache.sourceFor('t4', 'flac', 'http://127.0.0.1:${server.port}/nothing');
    expect((await get(missing)).statusCode, 404, reason: "the server's answer, passed on");
    expect(cache.has('t4', 'flac'), isFalse);
    final unreachable = cache.sourceFor('t5', 'flac', upstream('t5'));
    await server.close(force: true);
    expect((await get(unreachable)).statusCode, 502, reason: 'the server is gone');
    expect(cache.has('t5', 'flac'), isFalse);
  });

  test(
    'a track is kept also where the folder is on another file system than the app (a phone), and no piece stays',
    () async {
      // /dev/shm and the temporary folder are two file systems on Linux: a rename between them is refused.
      final shared = Directory('/dev/shm').createTempSync('wiretune_stream_cache_');
      addTearDown(() => shared.deleteSync(recursive: true));
      await cache.close();
      cache = StreamCache(shared.path, workDirectory: p.join(folder.path, 'work'));
      await cache.start();

      final relay = cache.sourceFor('t9', 'flac', upstream('t9'));
      expect((await get(relay)).bodyBytes, track);
      await until(() => cache.has('t9', 'flac'));
      expect(File(p.join(shared.path, 't9.flac')).readAsBytesSync(), track);
      expect([for (final f in shared.listSync()) p.basename(f.path)]..sort(), ['.nomedia', 't9.flac']);
      expect(Directory(cache.workDirectory).listSync(), isEmpty);
    },
    skip: Directory('/dev/shm').existsSync() ? false : 'no second file system to try it on',
  );

  test('an evening of skipping leaves only the last few unfinished tracks open and on the disk', () async {
    List<String> unfinished() =>
        [for (final file in Directory(cache.workDirectory).listSync()) p.basename(file.path)]..sort();
    for (var i = 10; i < 20; i++) {
      await get(cache.sourceFor('t$i', 'flac', upstream('t$i')), 'bytes=0-99999'); // skipped a third in
    }
    expect(unfinished(), [for (var i = 14; i < 20; i++) 't$i.part.flac']);

    // Gone back to: one of the last goes on where it was, an earlier one starts anew; both are kept once whole.
    served = 0;
    await get(cache.sourceFor('t15', 'flac', upstream('t15')), 'bytes=100000-');
    expect(cache.has('t15', 'flac'), isTrue);
    expect(served, track.length - 100000);
    await get(cache.sourceFor('t10', 'flac', upstream('t10')));
    expect(File(p.join(folder.path, 't10.flac')).readAsBytesSync(), track);
  });

  test('the folder keeps to its limit, the tracks played longest ago going first', () async {
    await cache.close();
    cache = StreamCache(folder.path, limitBytes: track.length * 2);
    await cache.start();
    for (final (i, name) in ['a', 'b', 'c'].indexed) {
      await get(cache.sourceFor(name, 'flac', upstream(name)));
      File(p.join(folder.path, '$name.flac')).setLastModifiedSync(DateTime(2026, 1, 1 + i));
    }
    final kept = folder.listSync().map((f) => p.basename(f.path)).toList()..sort();
    expect(kept, ['.nomedia', 'b.flac', 'c.flac']);
  });

  test("another program on the device can't use the relay", () async {
    final relay = Uri.parse(cache.sourceFor('t5', 'flac', upstream('t5')));
    expect((await http.get(relay.replace(path: '/wrong/t5'))).statusCode, 404);
    expect((await http.get(relay.replace(path: '${relay.path}x'))).statusCode, 404);
    expect((await http.post(relay)).statusCode, 404);
    expect(served, 0);
  });

  test('a track heard in a lower quality is cached as its file, which then plays; not so on mobile data', () async {
    final song = TestSupport.makeServerTrack('s1', 'Naima')
      ..streamUrl = 'http://127.0.0.1:${server.port}/api/stream/s1'
      ..fileSizeBytes = track.length;
    final original = WiretuneAudioEngine.cacheKey(song, null);
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver)..setStreamCache(cache);
    await engine.setStreamingQuality(StreamingQuality.dataSaver);

    engine.cachesOriginals = false; // on mobile data
    await engine.playTrack(song);
    driver.simulateTrackEnded();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(cache.has(original, 'flac'), isFalse);

    engine.cachesOriginals = true;
    await engine.playTrack(song);
    expect(engine.playingFormat?.codec, 'OPUS', reason: 'heard in the quality chosen');
    driver.simulateTrackEnded();
    await until(() => cache.has(original, 'flac'));
    await engine.playTrack(song);
    expect(engine.playingFormat, song.format);
    expect(File(driver.lastSource!).readAsBytesSync(), track);
  });

  test('the original is fetched with a valid token, and never in offline mode', () async {
    final song = TestSupport.makeServerTrack('s2', 'Naima')
      ..streamUrl = 'http://127.0.0.1:${server.port}/api/stream/s2'
      ..fileSizeBytes = track.length;
    // Heard on mobile data before: its conversion is cached, which plays without asking for a token.
    File(
      '${folder.path}/${WiretuneAudioEngine.cacheKey(song, StreamingQuality.normal)}.opus',
    ).writeAsBytesSync([1, 2, 3]);
    var tokens = 0;
    final driver = FakeAudioDriver();
    final engine = TestSupport.createEngine(driver)
      ..setStreamCache(cache)
      ..setStreamTokenProvider(() async => 'token-${++tokens}');
    await engine.setStreamingQuality(StreamingQuality.normal);

    engine.isOffline = true;
    await engine.playTrack(song);
    driver.simulateTrackEnded();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect((served, tokens), (0, 0), reason: 'offline mode leaves the server alone');

    engine.isOffline = false;
    await engine.playTrack(song);
    expect(tokens, 0);
    driver.simulateTrackEnded();
    await until(() => served > 0);
    expect(tokens, 1);
  });

  test(
    'after a pause that outlasted the token, the rest of the track and the next one are asked for with another',
    () async {
      final asked = <String?>[];
      final night = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => night.close(force: true));
      night.listen((request) {
        asked.add(request.uri.queryParameters['token']);
        unawaited(serve(request));
      });
      Track at(String id) =>
          TestSupport.makeServerTrack(id, id)..streamUrl = 'http://127.0.0.1:${night.port}/api/stream/$id';
      var token = 'evening';
      final driver = FakeAudioDriver();
      final engine = TestSupport.createEngine(driver)
        ..setStreamCache(cache)
        ..setStreamTokenProvider(() async => token);
      await engine.playTrack(at('now'));
      await engine.setNextTrack(at('next'));
      await get(driver.lastSource!, 'bytes=0-999');
      await engine.pause();

      token = 'morning';
      await engine.resume();
      await pumpEventQueue();
      await get(driver.lastSource!, 'bytes=1000-');
      await get(driver.nextSource!);
      expect(asked, ['evening', 'morning', 'morning']);
    },
  );

  test('a cached track whose file went is not taken for cached; a folder that cannot be read has none', () async {
    final file = File('${folder.path}/gone.flac')..writeAsBytesSync([1]);
    final other = StreamCache(folder.path);
    expect(other.has('gone', 'flac'), isTrue);
    file.deleteSync();
    expect(other.has('gone', 'flac'), isFalse);
    // A file in the folder's place can't be listed, as a folder of another user can't.
    expect(StreamCache((File('${folder.path}/file')..createSync()).path).has('t1', 'flac'), isFalse);
  });

  test('a server track streams through the cache under its file and its quality', () {
    final track = TestSupport.makeServerTrack('s1', 'Naima')
      ..fileSizeBytes = 1234
      ..fileModifiedAt = DateTime.utc(2026);
    final time = DateTime.utc(2026).millisecondsSinceEpoch;
    expect(WiretuneAudioEngine.cacheKey(track, null), 's1-1234-$time');
    expect(WiretuneAudioEngine.cacheKey(track, StreamingQuality.normal), 's1-1234-$time-opus96');
  });
}
