// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'support.dart';

/// The session against a stand-in server: it comes back by itself, and a refresh downloads only what changed.
void main() {
  setUpAll(useTempDataDirectory);
  setUp(() => Localizer.instance.setLanguage('en'));

  late LibraryService library;

  setUp(() {
    library = LibraryService(testRepository(), MetadataScanner(), coverCacheDirectory: '/nonexistent');
    library.initialize();
  });

  test('a server that went away is asked again by itself, quietly, and the session connects when it answers', () async {
    final saved = ServerSession.firstRetry;
    ServerSession.firstRetry = const Duration(milliseconds: 20);
    addTearDown(() => ServerSession.firstRetry = saved);
    var down = false;
    var asked = 0;
    final session = await signedInSession(
      library,
      respond: (request) {
        if (!down) return null;
        asked++;
        throw const SocketException('Connection refused');
      },
    );
    addTearDown(session.dispose);

    down = true;
    await session.refreshLibrary();
    expect(session.state, ServerConnectionState.offline);
    final states = <ServerConnectionState>[];
    session.stateChanged.listen((_) => states.add(session.state));

    await until(() => asked >= 3);
    expect(states, isEmpty, reason: 'asking does not say "connecting" each time');

    down = false;
    await until(() => session.state == ServerConnectionState.connected);
  });

  test('why the server is out of reach is said once, and with what the system adds to it', () async {
    for (final (error, says) in const [
      (SocketException('Connection refused', osError: OSError('Connection refused', 111)), 'Connection refused'),
      (
        SocketException("Failed host lookup: 'nas'", osError: OSError('Name or service not known', -2)),
        "Failed host lookup: 'nas': Name or service not known",
      ),
      (SocketException('Closed'), 'Closed'),
    ]) {
      final session = ServerSession(library, testRepository(), ServerClient(MockClient((_) => throw error)));
      addTearDown(session.dispose);
      await session.connect('http://nas:5200');
      expect(session.statusMessage, endsWith(' $says'));
      expect(says.allMatches(session.statusMessage!), hasLength(1));
    }
  });

  test('offline mode the app turned on goes with the network, and is not kept; the user\'s own stays', () async {
    final repository = testRepository();
    ServerSession start() => ServerSession(library, repository, ServerClient(MockClient((_) => throw 'unused')));
    final session = start();
    addTearDown(session.dispose);
    await session.setOfflineMode(true, byItself: true);
    expect(session.isOfflineMode, isTrue);
    final restarted = start()..initialize();
    addTearDown(restarted.dispose);
    expect(restarted.isOfflineMode, isFalse);
    await session.setOfflineMode(false, byItself: true);
    expect(session.isOfflineMode, isFalse);

    await session.setOfflineMode(true);
    await session.setOfflineMode(false, byItself: true);
    expect(session.isOfflineMode, isTrue);
  });

  test('offline mode leaves the server alone, and says nothing of it, until it is turned off', () async {
    final saved = ServerSession.firstRetry;
    ServerSession.firstRetry = const Duration(milliseconds: 20);
    addTearDown(() => ServerSession.firstRetry = saved);
    var asked = 0;
    final session = await signedInSession(
      library,
      respond: (_) {
        asked++;
        return null;
      },
    );
    addTearDown(session.dispose);

    await session.setOfflineMode(true);
    expect((session.state, session.statusMessage), (ServerConnectionState.offline, null));
    expect(library.serverConnected, isFalse, reason: "the account's data isn't changed meanwhile");
    asked = 0;
    await session.connect();
    await session.resume();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(asked, 0, reason: 'neither connecting nor asking now and then whether the server is back');

    await session.setOfflineMode(false);
    expect(session.state, ServerConnectionState.connected);
  });

  test('offline mode lasts across a restart, and connecting to a server ends it', () async {
    (await signedInSession(library, tracks: [TestSupport.makeTrack('t1', 'One')])).dispose();
    final settings = testRepository();
    var asked = 0;
    ServerSession start() {
      final client = MockClient((request) async {
        asked++;
        return http.Response(jsonEncode({'setupRequired': false}), 200, headers: {'content-type': 'application/json'});
      });
      final session = ServerSession(library, settings, ServerClient(client))..initialize();
      addTearDown(session.dispose);
      return session;
    }

    await start().setOfflineMode(true);
    final restarted = start();
    expect(restarted.isOfflineMode, isTrue);
    await restarted.connect();
    expect(asked, 0);

    await restarted.connect('http://server:5200');
    expect(restarted.isOfflineMode, isFalse);
    expect(restarted.state, ServerConnectionState.loginRequired);
    expect(start().isOfflineMode, isFalse);
  });

  test("the server's artists' own pictures take the place of their album covers, also after a restart", () async {
    final id = stableId('miles davis');
    var pictures = {id: 'v1'};
    final session = await signedInSession(
      library,
      tracks: [TestSupport.makeTrack('t1', 'So What', artist: 'Miles Davis')],
      respond: (request) => request.url.path != '/api/artists/pictures'
          ? null
          : http.Response(jsonEncode(pictures), 200, headers: {'content-type': 'application/json'}),
    );
    addTearDown(session.dispose);
    Artist miles(LibraryService library) => library.artists.single;
    expect(miles(library).picturePath, 'http://server:5200/api/cover/artist/$id?v=v1');
    expect(miles(library).hasOwnPicture, isTrue);

    final restarted = LibraryService(library.repository, MetadataScanner(), coverCacheDirectory: '/nonexistent')
      ..initialize();
    expect(miles(restarted).picturePath, 'http://server:5200/api/cover/artist/$id?v=v1');

    pictures = {};
    await session.refreshLibrary();
    expect(miles(library).hasOwnPicture, isFalse);
  });

  test('a refresh downloads the track list and the account data only when they changed', () async {
    var tracks = [TestSupport.makeTrack('t1', 'One')];
    var tracksVersion = 1;
    final downloaded = <String>[];
    final session = await signedInSession(
      library,
      respond: (request) {
        final (etag, body) = switch (request.url.path) {
          '/api/tracks' => ('"tracks-$tracksVersion"', [for (final t in tracks) t.toJson()]),
          '/api/me/data' => ('"data"', const UserDataSnapshot([], [], []).toJson()),
          _ => (null, null),
        };
        if (etag == null) return null;
        if (request.headers['If-None-Match'] == etag) return http.Response('', 304, headers: {'etag': etag});
        downloaded.add(request.url.path);
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json', 'etag': etag});
      },
    );
    addTearDown(session.dispose);
    expect(downloaded, ['/api/tracks', '/api/me/data']);
    var rebuilt = 0;
    library.libraryChanged.listen((_) => rebuilt++);

    await session.refreshLibrary();
    expect(downloaded, hasLength(2));
    expect(rebuilt, 0, reason: 'nothing changed, so nothing is merged again');

    tracks = [...tracks, TestSupport.makeTrack('t2', 'Two')];
    tracksVersion++;
    await session.refreshLibrary();
    expect(downloaded.last, '/api/tracks');
    expect(library.tracks.map((t) => t.id), unorderedEquals(['t1', 't2']));
    expect(rebuilt, greaterThan(0));
    expect(session.state, ServerConnectionState.connected);

    // A change made here means the data shown is no longer the data downloaded: it is downloaded again.
    library.toggleFavorite('t1');
    await session.flushUserData();
    await session.refreshLibrary();
    expect(downloaded.last, '/api/me/data');
  });

  http.Response refusal(int status, String error) =>
      http.Response(jsonEncode({'error': error}), status, headers: {'content-type': 'application/json'});

  test('a server that refuses a change can be reached, so the session stays connected', () async {
    final requests = <String>[];
    final session = await signedInSession(
      library,
      respond: (request) {
        requests.add('${request.method} ${request.url.path}');
        return request.url.path.startsWith('/api/me/playlists/')
            ? refusal(409, 'An account can have at most 500 playlists.')
            : null;
      },
    );
    addTearDown(session.dispose);

    library.createPlaylist('One too many');
    await session.flushUserData();
    expect(requests.where((r) => r.startsWith('PUT /api/me/playlists/')), hasLength(1)); // sent, and refused
    expect(session.state, ServerConnectionState.connected);
    expect(library.serverConnected, isTrue);
  });

  test('a server older than this player is known as such, and what it lacks is said so', () async {
    http.Response notFound() => http.Response(jsonEncode({'error': 'Not found.', 'code': 'notFound'}), 404);
    // The first release: it has neither the route that tells its version nor the sign-in codes.
    final first = await signedInSession(
      library,
      respond: (request) =>
          const {'/api/server', '/api/auth/sign-in-code'}.contains(request.url.path) ? notFound() : null,
    );
    addTearDown(first.dispose);
    expect((first.isServerOlder, first.serverConverts), (true, true));
    await expectLater(
      first.createSignInCode(),
      throwsA(isA<ServerRequestException>().having((e) => e.message, 'message', Localizer.get('ErrorUnknownRoute'))),
    );

    Future<ServerSession> serverOf(ServerInfo info) async {
      final session = await signedInSession(
        library,
        respond: (request) => request.url.path == '/api/server' ? http.Response(jsonEncode(info.toJson()), 200) : null,
      );
      addTearDown(session.dispose);
      return session;
    }

    expect((await serverOf(const ServerInfo('1.0.2020'))).isServerOlder, isTrue);
    final same = await serverOf(ServerInfo(UpdateCheck.currentVersion, converts: false));
    expect((same.isServerOlder, same.serverConverts), (false, false));
    expect((await serverOf(const ServerInfo('99.0.2026'))).isServerOlder, isFalse);
  });

  test('a favourite the server refuses is shown as what it really is', () async {
    final requests = <String>[];
    final session = await signedInSession(
      library,
      tracks: [TestSupport.makeTrack('s1', 'Server song')],
      respond: (request) {
        requests.add('${request.method} ${request.url.path}');
        return request.url.path == '/api/me/favorites/s1' ? refusal(500, 'Database is locked.') : null;
      },
    );
    addTearDown(session.dispose);
    expect(library.serverConnected, isTrue);

    library.toggleFavorite('s1');
    await session.flushUserData();
    expect(requests, contains('PUT /api/me/favorites/s1'));
    expect(library.isFavorite('s1'), isFalse);
  });

  test('a connection cut in the middle of the library download is reported', () async {
    final user = UserInfo('u1', 'owner', true, DateTime.now().toUtc(), null);
    final client = MockClient.streaming((request, _) async {
      if (request.url.path == '/api/auth/setup-required') {
        return http.StreamedResponse(Stream.value(utf8.encode('{"setupRequired":false}')), 200);
      }
      if (request.url.path == '/api/auth/me') {
        return http.StreamedResponse(Stream.value(utf8.encode(jsonEncode(user.toJson()))), 200);
      }
      return http.StreamedResponse(Stream<List<int>>.error(const SocketException('Connection reset by peer')), 200);
    });
    final repo = testRepository()
      ..setSetting('server_url', 'http://wiretune.test')
      ..setSetting('auth_token', 'stored');
    final cut = LibraryService(repo, MetadataScanner(), coverCacheDirectory: '/nonexistent')..initialize();
    final session = ServerSession(cut, repo, ServerClient(client));
    addTearDown(session.dispose);
    session.initialize();
    expect(session.state, ServerConnectionState.offline); // a stored server source starts offline
    await session.connect();
    expect(session.state, ServerConnectionState.offline);
    expect(session.statusMessage, contains('connection was lost'));
  });

  test(
    'a play made while the server is out of reach is counted here, and sent with its time when it answers',
    () async {
      var down = false;
      final sent = <DateTime?>[];
      http.Response? respond(http.Request request) {
        if (down) throw const SocketException('Connection refused');
        if (request.url.path == '/api/me/plays/s1') sent.add(parseIsoUtc((jsonDecode(request.body) as Map)['at']));
        return null;
      }

      final session = await signedInSession(
        library,
        tracks: [TestSupport.makeServerTrack('s1', 'Server song')],
        respond: respond,
      );
      addTearDown(session.dispose);
      down = true;
      await session.refreshLibrary();
      expect(session.state, ServerConnectionState.offline);

      final played = DateTime.now().toUtc();
      library.recordPlay('s1');
      await session.flushUserData();
      expect(library.playCount('s1'), 1);
      expect(sent, isEmpty);

      // The server is back, a while later: the play arrives as made then.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      down = false;
      await session.connect();
      expect(session.state, ServerConnectionState.connected);
      expect(sent, hasLength(1));
      expect(sent.single!.difference(played).inMilliseconds.abs(), lessThan(20));

      // Nothing is sent twice.
      await session.connect();
      expect(sent, hasLength(1));
    },
  );

  test('a sign-in that stays is renewed when the device connects, and the new token kept', () async {
    final repo = testRepository()
      ..setSetting('server_url', 'http://wiretune.test')
      ..setSetting('auth_token', 'stored');
    final user = UserInfo('u1', 'owner', true, DateTime.utc(2026), null);
    final tokens = <String?>[];
    final client = MockClient((request) async {
      tokens.add(request.headers['authorization']);
      final body = switch (request.url.path) {
        '/api/auth/setup-required' => {'setupRequired': false},
        '/api/auth/me' => user.toJson(),
        '/api/auth/renew' => AuthResponse('renewed', user, DateTime.utc(2099)).toJson(),
        '/api/server' => ServerInfo(UpdateCheck.currentVersion).toJson(),
        '/api/tracks' => <Object?>[],
        '/api/me/data' => const UserDataSnapshot([], [], []).toJson(),
        _ => <String, Object?>{},
      };
      return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
    });
    final session = ServerSession(library, repo, ServerClient(client))..initialize();
    addTearDown(session.dispose);
    await session.connect();
    expect(session.state, ServerConnectionState.connected);
    expect((session.authToken, repo.getSetting('auth_token')), ('renewed', 'renewed'));
    expect(tokens.last, 'Bearer renewed', reason: 'what follows carries the new one');
  });

  test(
    "what the server knows of which music is alike is downloaded, kept on the device, and asked again only when it changed",
    () async {
      final repo = testRepository()
        ..replaceAllTracks([
          for (final name in ['A', 'B']) TestSupport.makeServerTrack(name, name, artist: name, album: name),
        ]);
      final shared = LibraryService(repo, MetadataScanner(), coverCacheDirectory: '/nonexistent')..initialize();
      final asked = <String>[];
      var etag = '"1"';
      final session = await signedInSession(
        shared,
        tracks: [
          for (final name in ['A', 'B']) TestSupport.makeServerTrack(name, name, artist: name, album: name),
        ],
        respond: (request) {
          if (request.url.path == '/api/library/related') {
            asked.add(request.headers['if-none-match'] ?? 'new');
            if (request.headers['if-none-match'] == etag) return http.Response('', 304);
            final facts = const RelatedMusicFacts(
              similarArtists: {
                'a': {'b': 0.9},
              },
            );
            return http.Response(jsonEncode(facts.toJson()), 200, headers: {'etag': etag});
          }
          if (request.url.path == '/api/me/listening') {
            return http.Response(
              jsonEncode(
                const ListeningPairs({
                  'b': {'a': 0.5},
                }).toJson(),
              ),
              200,
            );
          }
          return null;
        },
      );
      addTearDown(session.dispose);
      expect(shared.related.artistSimilarity('a', 'b'), greaterThan(0.8));
      await session.refreshLibrary();
      expect(asked, ['new', '"1"'], reason: 'unchanged: not downloaded again');

      // The player starts again offline: what it learned is still there.
      final again = LibraryService(repo, MetadataScanner(), coverCacheDirectory: '/nonexistent')..initialize();
      again.setCurrentUser('user-1');
      expect(again.related.artistSimilarity('a', 'b'), greaterThan(0.8));
    },
  );

  test('a server too old to know which music is alike leaves the player as it was', () async {
    final session = await signedInSession(library);
    addTearDown(session.dispose);
    expect(session.state, ServerConnectionState.connected, reason: 'its 404 is no failure');
    expect(library.related.facts.isEmpty, isTrue);
  });

  test('plays the server has not got yet wait across a restart of the player', () async {
    final repo = testRepository()
      ..replaceAllTracks([TestSupport.makeServerTrack('s1', 'Server song')])
      ..setSetting('server_url', 'http://wiretune.test')
      ..setSetting('auth_token', 'stored')
      ..setSetting('auth_user_id', 'u1');
    ServerSession start(http.Client client) {
      final offline = LibraryService(repo, MetadataScanner(), coverCacheDirectory: '/nonexistent')..initialize();
      final session = ServerSession(offline, repo, ServerClient(client))..initialize();
      addTearDown(session.dispose);
      offline.recordPlay('s1');
      return session;
    }

    start(MockClient((_) => throw const SocketException('Connection refused')));
    final sent = <String>[];
    final user = UserInfo('u1', 'owner', true, DateTime.utc(2026), null);
    final again = start(
      MockClient((request) async {
        if (request.url.path.startsWith('/api/me/plays/')) sent.add(request.url.path);
        final body = switch (request.url.path) {
          '/api/auth/setup-required' => {'setupRequired': false},
          '/api/auth/me' => user.toJson(),
          '/api/server' => ServerInfo(UpdateCheck.currentVersion).toJson(),
          '/api/tracks' => [TestSupport.makeServerTrack('s1', 'Server song').toJson()],
          '/api/me/data' => const UserDataSnapshot([], [], []).toJson(),
          _ => <String, Object?>{},
        };
        return http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
      }),
    );
    await again.connect();
    expect(again.state, ServerConnectionState.connected);
    expect(sent, ['/api/me/plays/s1', '/api/me/plays/s1'], reason: 'the play before the restart, and the one after');
  });

  test('while the server cannot be reached its tracks cannot be changed, but local ones can', () async {
    final repo = testRepository()
      ..replaceAllTracks([TestSupport.makeServerTrack('s1', 'Server song'), TestSupport.makeTrack('l1', 'Local song')]);
    final offline = LibraryService(repo, MetadataScanner(), coverCacheDirectory: '/nonexistent')..initialize();
    final session = ServerSession(
      offline,
      repo,
      ServerClient(MockClient((_) => throw StateError('no request expected'))),
    );
    addTearDown(session.dispose);
    session.initialize();
    expect(offline.serverConnected, isFalse);

    offline.toggleFavorite('s1');
    offline.recordPlay('s1');
    expect(offline.isFavorite('s1'), isFalse);
    expect(offline.playCount('s1'), 0);

    offline.toggleFavorite('l1');
    expect(offline.isFavorite('l1'), isTrue);
  });
}
