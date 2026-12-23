// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;

import '../localization/localizer.dart';
import '../localization/strings.dart';
import '../models/library_models.dart';
import '../models/protocol.dart';
import '../models/remote.dart';
import '../util/time.dart';

/// The server rejected the credentials (HTTP 401). [token] is the sign-in token the request carried, if any, and
/// [code] why ([ErrorCodes]: none sent, expired, the password changed, the account removed …). Where that makes no
/// difference it is caught as the [ServerRequestException] it is too.
class ServerUnauthorizedException extends ServerRequestException {
  ServerUnauthorizedException([this.token, String? code])
    : super(describeServerError(code) ?? Localizer.get('ErrorSignInRequired'), 401, code);

  final String? token;
}

/// A server call failed. [statusCode] is null when no answer arrived (unreachable, timed out, connection cut). The
/// [message] is in the user's language when the server's [code] ([ErrorCodes]) is one this player knows.
class ServerRequestException implements Exception {
  const ServerRequestException(this.message, [this.statusCode, this.code]);

  final String message;
  final int? statusCode;
  final String? code;

  @override
  String toString() => message;
}

/// The text in the user's language for an error [code] of the server ([ErrorCodes]), with the one detail it names
/// ([detail]: a path, a limit, a number of seconds); null for a code this player doesn't know.
String? describeServerError(String? code, [Object? detail]) {
  if (code == null || code.isEmpty) return null;
  final key = 'Error${code[0].toUpperCase()}${code.substring(1)}';
  return allStrings.containsKey(key) ? Localizer.format(key, [?detail]) : null;
}

/// Thin typed HTTP client for the Wiretune server REST API.
class ServerClient {
  ServerClient([http.Client? client]) : _ownsClient = client == null, _http = client ?? http.Client();

  static const Duration _probeTimeout = Duration(seconds: 15); // initial reachability check
  static const Duration _defaultTimeout = Duration(seconds: 30); // normal API calls
  static const Duration _libraryTimeout = Duration(minutes: 3); // large library fetch

  final http.Client _http;
  final bool _ownsClient;

  String? authToken;

  /// The server is an older version than this player: what it doesn't find may be a route it lacks, and the error says
  /// so.
  bool isServerOlder = false;

  /// This player's remote-control device ID, sent with each request ([RemoteRules.deviceHeader]): the server then tells
  /// the account's other players of the changes it makes, and not this one.
  String? deviceId;

  static String _notWiretune() => Localizer.get('ClientNotWiretune');

  static String _base(String baseUrl) => baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;

  static String _buildStreamUrl(String baseUrl, String trackId) =>
      '${_base(baseUrl)}/api/stream/${Uri.encodeComponent(trackId)}';

  /// The cover of a whole album, so that the tracks of one album share one image (and one download). The [version] the
  /// server gives it is part of the address, so a changed cover is a new image, never a stale one from a cache.
  static String _buildAlbumCoverUrl(String baseUrl, String albumId, [String? version]) =>
      '${_base(baseUrl)}/api/cover/album/${Uri.encodeComponent(albumId)}'
      '${version == null || version.isEmpty ? '' : '?v=${Uri.encodeQueryComponent(version)}'}';

  /// An artist's own picture on the server (`artist.jpg`); [version] changes with the file.
  static String _buildArtistPictureUrl(String baseUrl, String artistId, String version) =>
      '${_base(baseUrl)}/api/cover/artist/${Uri.encodeComponent(artistId)}?v=${Uri.encodeQueryComponent(version)}';

  Future<bool> checkSetupRequired(String baseUrl) async {
    final element = await _send('GET', baseUrl, '/api/auth/setup-required', authorize: false, timeout: _probeTimeout);
    if (element is! Map || element['setupRequired'] is! bool) throw ServerRequestException(_notWiretune(), 200);
    return element['setupRequired'] as bool;
  }

  Future<AuthResponse> setupAdmin(String baseUrl, String username, String password, [String? setupCode]) async =>
      _parse(
        AuthResponse.fromJson,
        await _send(
          'POST',
          baseUrl,
          '/api/auth/setup',
          body: {'username': username, 'password': password, 'setupCode': setupCode?.trim()},
          authorize: false,
        ),
      );

  Future<AuthResponse> login(String baseUrl, String username, String password, bool rememberMe) async => _parse(
    AuthResponse.fromJson,
    await _send(
      'POST',
      baseUrl,
      '/api/auth/login',
      body: {'username': username, 'password': password, 'rememberMe': rememberMe},
      authorize: false,
    ),
  );

  /// Signs in with a one-time code another device of the account showed ([createSignInCode]).
  Future<AuthResponse> loginWithCode(String baseUrl, String code) async {
    final Object? answer;
    try {
      answer = await _send('POST', baseUrl, '/api/auth/login-with-code', body: {'code': code}, authorize: false);
    } on ServerRequestException catch (e) {
      // Before a sign-in nothing tells the server's version: one without this route is older than the codes.
      if (e.statusCode != 404) rethrow;
      throw ServerRequestException(Localizer.get('ErrorUnknownRoute'), 404, ErrorCodes.unknownRoute);
    }
    return _parse(AuthResponse.fromJson, answer);
  }

  /// A one-time code that signs another device in to this account, for a few minutes.
  Future<SignInCode> createSignInCode(String baseUrl) async =>
      _parse(SignInCode.fromJson, await _send('POST', baseUrl, '/api/auth/sign-in-code'));

  /// A new sign-in token in exchange for this one: a sign-in that stays lasts its whole time again.
  Future<AuthResponse> renewSignIn(String baseUrl) async =>
      _parse(AuthResponse.fromJson, await _send('POST', baseUrl, '/api/auth/renew'));

  /// A short-lived token that opens only the audio and cover routes, for use in stream URLs.
  Future<StreamTokenResponse> getStreamToken(String baseUrl) async =>
      _parse(StreamTokenResponse.fromJson, await _send('POST', baseUrl, '/api/auth/stream-token'));

  /// How often the account played each track from [from] until [until], and since when the server keeps its plays.
  Future<({Map<String, int> plays, DateTime? since})> getPlays(String baseUrl, DateTime from, DateTime until) async {
    final query =
        'from=${Uri.encodeQueryComponent(formatIsoUtc(from.toUtc()))}'
        '&to=${Uri.encodeQueryComponent(formatIsoUtc(until.toUtc()))}';
    final answer = await _send('GET', baseUrl, '/api/me/plays?$query');
    if (answer is! Map || answer['plays'] is! Map) throw ServerRequestException(_notWiretune(), 200);
    return (
      plays: {
        for (final MapEntry(:key, :value) in (answer['plays'] as Map).entries)
          if (key is String && value is num) key: value.toInt(),
      },
      since: parseIsoUtc(answer['since']),
    );
  }

  /// Who did what on the track [trackId]: from its tags, and from MusicBrainz when the server may look it up.
  Future<List<Credit>> getCredits(String baseUrl, String trackId) async {
    final answer = await _send('GET', baseUrl, '/api/tracks/${Uri.encodeComponent(trackId)}/credits');
    if (answer is! Map || answer['credits'] is! List) throw ServerRequestException(_notWiretune(), 200);
    return [for (final credit in answer['credits'] as List) _parse(Credit.fromJson, credit)];
  }

  Future<UserInfo> getCurrentUser(String baseUrl) async =>
      _parse(UserInfo.fromJson, await _send('GET', baseUrl, '/api/auth/me'));

  /// What the server says of itself; null from a server too old to have the route.
  Future<ServerInfo?> getServerInfo(String baseUrl) async {
    final Object? answer;
    try {
      answer = await _send('GET', baseUrl, '/api/server');
    } on ServerRequestException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
    return _parse(ServerInfo.fromJson, answer);
  }

  Future<ServerLibraryStatus> getLibraryStatus(String baseUrl) async =>
      _parse(ServerLibraryStatus.fromJson, await _send('GET', baseUrl, '/api/library/status'));

  Future<List<UserInfo>> getUsers(String baseUrl) async {
    final list = await _send('GET', baseUrl, '/api/users');
    if (list is! List) throw ServerRequestException(_notWiretune(), 200);
    return list.map((u) => _parse(UserInfo.fromJson, u)).toList();
  }

  /// Every account of the server by its name, as each sees the others.
  Future<List<AccountInfo>> getAccounts(String baseUrl) async {
    final list = await _send('GET', baseUrl, '/api/accounts');
    if (list is! List) throw ServerRequestException(_notWiretune(), 200);
    return list.map((a) => _parse(AccountInfo.fromJson, a)).toList();
  }

  /// What the other accounts recommended to this one, the newest first.
  Future<List<Recommendation>> getRecommendations(String baseUrl) async {
    final list = await _send('GET', baseUrl, '/api/me/recommendations');
    if (list is! List) throw ServerRequestException(_notWiretune(), 200);
    return list.map((r) => _parse(Recommendation.fromJson, r)).toList();
  }

  /// Recommends [itemId] to the accounts [to], with [note]; the IDs of what was sent, to take it back.
  Future<List<String>> recommend(
    String baseUrl,
    RecommendationKind kind,
    String itemId,
    List<String> to,
    String note,
  ) async {
    final answer = await _send(
      'POST',
      baseUrl,
      '/api/me/recommendations',
      body: {'kind': kind.name, 'itemId': itemId, 'to': to, 'note': note},
    );
    if (answer is! Map || answer['ids'] is! List) throw ServerRequestException(_notWiretune(), 200);
    return (answer['ids'] as List).whereType<String>().toList();
  }

  Future<void> markRecommendationsSeen(String baseUrl) => _send('POST', baseUrl, '/api/me/recommendations/seen');

  /// Dismisses one this account got, or takes back one it sent.
  Future<void> removeRecommendation(String baseUrl, String id) =>
      _send('DELETE', baseUrl, '/api/me/recommendations/${Uri.encodeComponent(id)}');

  /// Shares this account's playlist [playlistId] with [accountId] (an invitation), or stops sharing it ([shared]
  /// false).
  Future<void> setPlaylistMember(String baseUrl, String playlistId, String accountId, bool shared) => _send(
    shared ? 'PUT' : 'DELETE',
    baseUrl,
    '/api/me/playlists/${Uri.encodeComponent(playlistId)}/members/${Uri.encodeComponent(accountId)}',
  );

  /// The invitations to playlists other accounts share with this one, the newest first.
  Future<List<PlaylistInvite>> getPlaylistInvites(String baseUrl) async {
    final list = await _send('GET', baseUrl, '/api/me/playlist-invites');
    if (list is! List) throw ServerRequestException(_notWiretune(), 200);
    return list.map((i) => _parse(PlaylistInvite.fromJson, i)).toList();
  }

  /// Joins a playlist another account shares ([join]), or turns its invitation down.
  Future<void> answerPlaylistInvite(String baseUrl, String playlistId, bool join) =>
      _send(join ? 'POST' : 'DELETE', baseUrl, '/api/me/playlist-invites/${Uri.encodeComponent(playlistId)}');

  /// The Blends this account is in or invited to.
  Future<List<Blend>> getBlends(String baseUrl) async {
    final list = await _send('GET', baseUrl, '/api/me/blends');
    if (list is! List) throw ServerRequestException(_notWiretune(), 200);
    return list.map((b) => _parse(Blend.fromJson, b)).toList();
  }

  /// Invites [accountId] to a Blend, or accepts its invitation; the Blend as it now stands.
  Future<Blend> inviteToBlend(String baseUrl, String accountId) async =>
      _parse(Blend.fromJson, await _send('POST', baseUrl, '/api/me/blends', body: {'with': accountId}));

  /// Leaves a Blend, or turns down or takes back its invitation: it ends for both.
  Future<void> leaveBlend(String baseUrl, String id) =>
      _send('DELETE', baseUrl, '/api/me/blends/${Uri.encodeComponent(id)}');

  Future<UserInfo> addUser(String baseUrl, String username, String password) async => _parse(
    UserInfo.fromJson,
    await _send('POST', baseUrl, '/api/users', body: {'username': username, 'password': password}),
  );

  Future<void> deleteUser(String baseUrl, String userId) =>
      _send('DELETE', baseUrl, '/api/users/${Uri.encodeComponent(userId)}');

  /// Changes the signed-in account's password. The server ends the sessions signed in with the old one and answers
  /// with a new token for this one.
  Future<AuthResponse> changePassword(String baseUrl, String newPassword) async => _parse(
    AuthResponse.fromJson,
    await _send('POST', baseUrl, '/api/auth/change-password', body: {'newPassword': newPassword}),
  );

  Future<void> adminResetPassword(String baseUrl, String userId, String newPassword) =>
      _send('POST', baseUrl, '/api/users/${Uri.encodeComponent(userId)}/password', body: {'newPassword': newPassword});

  /// Gives the signed-in account a new name; the account as it is now.
  Future<UserInfo> changeUsername(String baseUrl, String username) async => _parse(
    UserInfo.fromJson,
    await _send('POST', baseUrl, '/api/auth/change-username', body: {'username': username}),
  );

  /// An administrator gives the account [userId] a new name.
  Future<UserInfo> renameUser(String baseUrl, String userId, String username) async => _parse(
    UserInfo.fromJson,
    await _send('POST', baseUrl, '/api/users/${Uri.encodeComponent(userId)}/username', body: {'username': username}),
  );

  /// An administrator turns the online lookups (albums' genres and labels, tracks' credits) on or off.
  Future<ServerConfigInfo> setOnlineLookups(String baseUrl, bool on) async => _parse(
    ServerConfigInfo.fromJson,
    await _send('POST', baseUrl, '/api/config/online-lookups', body: {'enabled': on}),
  );

  /// An administrator lets the other accounts change their own names, or stops them.
  Future<ServerConfigInfo> setMembersCanRename(String baseUrl, bool allowed) async => _parse(
    ServerConfigInfo.fromJson,
    await _send('POST', baseUrl, '/api/config/members-can-rename', body: {'enabled': allowed}),
  );

  /// The accounts this one blocked, by name.
  Future<List<AccountInfo>> getBlocked(String baseUrl) async {
    final list = await _send('GET', baseUrl, '/api/me/blocked');
    if (list is! List) throw ServerRequestException(_notWiretune(), 200);
    return list.map((a) => _parse(AccountInfo.fromJson, a)).toList();
  }

  /// Blocks the account [userId], or unblocks it.
  Future<void> setBlocked(String baseUrl, String userId, bool blocked) =>
      _send(blocked ? 'PUT' : 'DELETE', baseUrl, '/api/me/blocked/${Uri.encodeComponent(userId)}');

  Future<ServerConfigInfo> getServerConfig(String baseUrl) async =>
      _parse(ServerConfigInfo.fromJson, await _send('GET', baseUrl, '/api/config'));

  Future<ServerConfigInfo> saveServerFolder(String baseUrl, String folder) async => _parse(
    ServerConfigInfo.fromJson,
    await _send('POST', baseUrl, '/api/config/music-folder', body: {'musicFolder': folder}),
  );

  Future<void> triggerScan(String baseUrl) => _send('POST', baseUrl, '/api/library/scan');

  // ── The signed-in account's favourites, play statistics and playlists ──

  /// Everything the server keeps for the account (favourites, play statistics, playlists, hidden items) with its version
  /// (the ETag); null when it is still the data of [version].
  Future<({UserDataSnapshot data, String? version})?> getUserData(String baseUrl, [String? version]) async {
    final answer = await _exchange('GET', baseUrl, '/api/me/data', ifNoneMatch: version);
    if (answer.status == 304) return null;
    return (data: _parse(UserDataSnapshot.fromJson, answer.json), version: answer.etag);
  }

  Future<void> setFavorite(String baseUrl, String trackId, bool favorite) =>
      _send(favorite ? 'PUT' : 'DELETE', baseUrl, '/api/me/favorites/${Uri.encodeComponent(trackId)}');

  Future<void> setHidden(String baseUrl, HiddenKind kind, String id, bool hidden) =>
      _send(hidden ? 'PUT' : 'DELETE', baseUrl, '/api/me/hidden/${kind.name}/${Uri.encodeComponent(id)}');

  /// Counts a play of the track, made [at] that time.
  Future<TrackPlayStats> recordPlay(String baseUrl, String trackId, DateTime at) async => _parse(
    TrackPlayStats.fromJson,
    await _send('POST', baseUrl, '/api/me/plays/${Uri.encodeComponent(trackId)}', body: {'at': formatIsoUtc(at)}),
  );

  /// Creates or replaces a playlist of the account with the given one.
  Future<void> savePlaylist(String baseUrl, Playlist playlist) => _send(
    'PUT',
    baseUrl,
    '/api/me/playlists/${Uri.encodeComponent(playlist.id)}',
    body: PlaylistUpdate(playlist.name, playlist.description, List.of(playlist.trackIds)).toJson(),
  );

  /// Deletes a playlist of the account; one the server no longer has counts as deleted.
  Future<void> deletePlaylist(String baseUrl, String playlistId) async {
    try {
      await _send('DELETE', baseUrl, '/api/me/playlists/${Uri.encodeComponent(playlistId)}');
    } on ServerRequestException catch (e) {
      if (e.statusCode != 404) rethrow; // already gone otherwise
    }
  }

  /// The lyrics of a server track, or null when it has none.
  Future<String?> getLyrics(String baseUrl, String trackId) async {
    try {
      final element = await _send('GET', baseUrl, '/api/lyrics/${Uri.encodeComponent(trackId)}');
      return element is Map && element['lyrics'] is String ? element['lyrics'] as String : null;
    } on ServerRequestException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// Fetches the server library with the list's version (its ETag); null when it is still the list of [version]. Stream
  /// and cover URLs are token-free; authorisation is added at playback time. The tracks of an album point to the
  /// album's cover, so each cover is downloaded and cached once, not once per track.
  Future<({List<Track> tracks, String? version})?> fetchTracks(String baseUrl, [String? version]) async {
    final answer = await _exchange(
      'GET',
      baseUrl,
      '/api/tracks',
      timeout: _libraryTimeout,
      ifNoneMatch: version,
      decode: (bytes) => _decodeTracks(baseUrl, bytes),
    );
    if (answer.status == 304) return null;
    final tracks = answer.json;
    if (tracks is! List<Track>) throw ServerRequestException(_notWiretune(), 200);
    return (tracks: tracks, version: answer.etag);
  }

  /// From this size on, the library is decoded in another isolate: 100,000 tracks are 49 MB of JSON, which takes the
  /// player a second or more (a phone several), and the interface would stand still for that long.
  static const int _isolateDecodeFrom = 256 * 1024;

  static Future<List<Track>> _decodeTracks(String baseUrl, List<int> bytes) => bytes.length < _isolateDecodeFrom
      ? Future.value(_buildTracks(baseUrl, bytes))
      : Isolate.run(() => _buildTracks(baseUrl, bytes));

  /// The tracks of a `/api/tracks` body; a [FormatException] when it isn't one. Runs where [_decodeTracks] puts it, so
  /// it uses nothing but its arguments.
  static List<Track> _buildTracks(String baseUrl, List<int> bytes) {
    final list = jsonDecode(utf8.decode(bytes));
    if (list is! List) throw const FormatException('The answer is not a list of tracks.');
    return [for (final item in list) _serverTrack(baseUrl, item)];
  }

  /// The addresses of the artists' own pictures on the server, by artist ID, with the list's version (its ETag); null
  /// when it is still the list of [version].
  Future<({Map<String, String> pictures, String? version})?> fetchArtistPictures(
    String baseUrl, [
    String? version,
  ]) async {
    final answer = await _exchange('GET', baseUrl, '/api/artists/pictures', ifNoneMatch: version);
    if (answer.status == 304) return null;
    final versions = answer.json;
    if (versions is! Map) throw ServerRequestException(_notWiretune(), 200);
    return (
      pictures: {
        for (final MapEntry(:key, :value) in versions.entries)
          if (key is String && value is String) key: _buildArtistPictureUrl(baseUrl, key, value),
      },
      version: answer.etag,
    );
  }

  /// Which music of the library is alike, from what the server looked up online, with the list's version (its ETag);
  /// null when it is still the list of [version], or the server is too old to have it.
  Future<({RelatedMusicFacts facts, String? version})?> fetchRelatedMusic(String baseUrl, [String? version]) async {
    final answer = await _optional('/api/library/related', baseUrl, version);
    return answer == null ? null : (facts: RelatedMusicFacts.fromJson(answer.json), version: answer.etag);
  }

  /// Which artists the signed-in account plays together, with the list's version; null as [fetchRelatedMusic].
  Future<({ListeningPairs pairs, String? version})?> fetchListeningPairs(String baseUrl, [String? version]) async {
    final answer = await _optional('/api/me/listening', baseUrl, version);
    return answer == null ? null : (pairs: ListeningPairs.fromJson(answer.json), version: answer.etag);
  }

  /// A list at [path] the player can do without: null when it is still that of [version], or the server lacks it.
  Future<({Object? json, String? etag})?> _optional(String path, String baseUrl, String? version) async {
    try {
      final answer = await _exchange('GET', baseUrl, path, ifNoneMatch: version);
      return answer.status == 304 ? null : (json: answer.json, etag: answer.etag);
    } on ServerRequestException catch (e) {
      if (e.statusCode == 404) return null;
      rethrow;
    }
  }

  /// A track of the server's listing ([Track.toJson]'s form, and its album cover's `coverVersion`), with its stream and
  /// cover URLs.
  static Track _serverTrack(String baseUrl, Object? json) {
    if (json == null) throw const FormatException('A track is missing.');
    final track = Track.fromJson(json);
    final coverVersion = json is Map ? json['coverVersion'] : null;
    track.streamUrl = _buildStreamUrl(baseUrl, track.id);
    track.coverArtPath = track.hasCoverArt
        ? _buildAlbumCoverUrl(baseUrl, track.albumId, coverVersion is String ? coverVersion : null)
        : null;
    return track;
  }

  static T _parse<T>(T Function(Object?) parse, Object? json) {
    if (json == null) throw ServerRequestException(Localizer.get('ClientEmptyResponse'), 200);
    try {
      return parse(json);
    } on FormatException {
      throw ServerRequestException(_notWiretune(), 200);
    }
  }

  /// Sends one request and returns the decoded JSON body (null for an empty one). Every failure becomes a
  /// [ServerUnauthorizedException] or a [ServerRequestException].
  Future<Object?> _send(
    String method,
    String baseUrl,
    String path, {
    Object? body,
    bool authorize = true,
    Duration timeout = _defaultTimeout,
  }) async => (await _exchange(method, baseUrl, path, body: body, authorize: authorize, timeout: timeout)).json;

  /// [_send], with the answer's status and ETag; with [ifNoneMatch], "not modified" (304) is an answer too. [decode]
  /// turns the body into the answer's `json` where the plain JSON decoding is not enough (the list of tracks); it
  /// throws a [FormatException] for a body that is not what the server sends.
  Future<({int status, String? etag, Object? json})> _exchange(
    String method,
    String baseUrl,
    String path, {
    Object? body,
    bool authorize = true,
    Duration timeout = _defaultTimeout,
    String? ifNoneMatch,
    Future<Object?> Function(List<int> bytes)? decode,
  }) async {
    final Uri uri;
    try {
      uri = Uri.parse(_base(baseUrl) + path);
    } on FormatException catch (e) {
      throw ServerRequestException(e.message);
    }

    final request = http.Request(method, uri)..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    }
    final token = authToken;
    if (authorize && token != null && token.isNotEmpty) request.headers['Authorization'] = 'Bearer $token';
    final device = deviceId;
    if (authorize && device != null && device.isNotEmpty) request.headers[RemoteRules.deviceHeader] = device;
    if (ifNoneMatch != null && ifNoneMatch.isNotEmpty) request.headers['If-None-Match'] = ifNoneMatch;

    final deadline = DateTime.now().add(timeout);
    http.StreamedResponse response;
    try {
      response = await _http.send(request).timeout(timeout);
    } on TimeoutException {
      throw ServerRequestException(Localizer.format('ClientTimeout', [timeout.inSeconds]));
    } on SocketException catch (e) {
      // The system's reason, once: a refused connection says it in both.
      final reason = e.osError?.message ?? '';
      throw ServerRequestException(e.message.contains(reason) ? e.message : '${e.message}: $reason');
    } on HandshakeException catch (e) {
      throw ServerRequestException(e.message);
    } on http.ClientException catch (e) {
      throw ServerRequestException(e.message);
    } on HttpException catch (e) {
      throw ServerRequestException(e.message);
    }

    List<int> bytes;
    try {
      final remaining = deadline.difference(DateTime.now());
      bytes = await response.stream.toBytes().timeout(remaining.isNegative ? Duration.zero : remaining);
    } on TimeoutException {
      throw ServerRequestException(Localizer.format('ClientBodyTimeout', [timeout.inSeconds]));
    } on Exception catch (e) {
      // The connection dropped after the headers arrived, e.g. a server restart in the middle of the library download.
      throw ServerRequestException(Localizer.format('ClientConnectionCutOff', ['$e']));
    }

    final status = response.statusCode;
    final etag = response.headers['etag'];
    if (status == 401) {
      throw ServerUnauthorizedException(authorize ? token : null, _errorBody(bytes)?['code'] as String?);
    }
    if (status == 304 && ifNoneMatch != null) return (status: status, etag: etag, json: null);
    if (status < 200 || status > 299) {
      final (message, code) = _error(response, bytes);
      // A server from before it named its unknown routes answers them "not found".
      if (status == 404 && code == ErrorCodes.notFound && isServerOlder) {
        throw ServerRequestException(Localizer.get('ErrorUnknownRoute'), status, ErrorCodes.unknownRoute);
      }
      throw ServerRequestException(message, status, code);
    }

    if (bytes.isEmpty) return (status: status, etag: etag, json: null);
    try {
      return (status: status, etag: etag, json: decode == null ? jsonDecode(utf8.decode(bytes)) : await decode(bytes));
    } on FormatException {
      throw ServerRequestException(_notWiretune(), status);
    }
  }

  /// What went wrong, as the user should read it, and the server's code for it: the code's text in the user's
  /// language, else the server's own text, else the HTTP status.
  static (String, String?) _error(http.StreamedResponse response, List<int> bytes) {
    final body = _errorBody(bytes);
    final code = body?['code'] is String ? body!['code'] as String : null;
    final detail = body?['path'] ?? body?['limit'] ?? body?['max'] ?? body?['min'] ?? body?['retryAfter'];
    final message =
        describeServerError(code, detail) ??
        (body?['error'] is String ? body!['error'] as String : null) ??
        'HTTP ${response.statusCode} ${response.reasonPhrase ?? ''}'.trim();
    return (message, code);
  }

  /// The JSON object of an error answer (`{ "error", "code", … }`), or null.
  static Map<Object?, Object?>? _errorBody(List<int> bytes) {
    try {
      final element = jsonDecode(utf8.decode(bytes, allowMalformed: true));
      return element is Map ? element : null;
    } catch (_) {
      return null; // not a JSON error body
    }
  }

  void close() {
    if (_ownsClient) _http.close();
  }
}
