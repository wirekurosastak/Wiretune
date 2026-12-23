// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import '../data/library_repository.dart';
import '../localization/localizer.dart';
import '../models/library_models.dart';
import '../models/protocol.dart';
import '../util/async_lock.dart';
import '../util/event.dart';
import '../util/time.dart';
import 'library_service.dart';
import 'server_client.dart';
import 'update_check.dart';
import 'wiretune_log.dart';

enum ServerConnectionState { notConfigured, connecting, offline, setupRequired, loginRequired, connected }

/// The player's connection to a Wiretune server: server address, sign-in, copying the server's track list into the
/// local [LibraryService], and keeping the signed-in account's favourites, play counts and playlists on the server.
/// Connecting, signing in and refreshing never throw: a failure becomes a [state] with a message the interface can
/// show. The administrator's calls and [changePassword] throw [ServerRequestException], for the caller to show.
class ServerSession {
  ServerSession(this._library, this._settings, [ServerClient? client]) : _client = client ?? ServerClient() {
    _unsubscribers.addAll([
      Localizer.instance.languageChanged.listen((_) => stateChanged.emit(null)),
      _library.favoriteToggled.listen((track) => _change(() => _pushFavorite(track))),
      _library.playRecorded.listen((track) {
        _unsentPlays.add((track.id, DateTime.now().toUtc()));
        _saveUnsentPlays();
        _change(_pushPlays);
      }),
      _library.playlistEdited.listen((playlist) => _change(() => _pushPlaylist(playlist.id))),
      _library.playlistRemoved.listen((id) => _change(() => _pushPlaylistRemoved(id))),
      _library.hiddenToggled.listen((change) => _change(() => _pushHidden(change.kind, change.id, change.hidden))),
    ]);
  }

  static const String defaultServerUrl = 'http://localhost:5200';

  /// The account the stored sign-in token belongs to.
  static const String _userIdSetting = 'auth_user_id';

  static const String _offlineModeSetting = 'offline_mode';

  /// A stream token is replaced once it has less than this left, so one handed out just now outlasts the longest track.
  static const Duration _streamTokenRefreshMargin = Duration(hours: 4);

  /// How long an unreachable server is left before it is asked again: twice as long each time, up to [_lastRetry].
  /// Tests shorten it.
  static Duration firstRetry = const Duration(seconds: 5);
  static const Duration _lastRetry = Duration(minutes: 2);

  final LibraryService _library;
  final LibraryRepository _settings;
  final ServerClient _client;
  final AsyncLock _gate = AsyncLock();
  final AsyncLock _streamTokenGate = AsyncLock();
  final List<void Function()> _unsubscribers = [];

  // Changes to the account's data go to the server one at a time, in the order they were made.
  final Queue<Future<void> Function()> _pushQueue = Queue();
  bool _pushLoopRunning = false;

  // How many changes were made here, so that a refresh can tell one made while it downloaded.
  int _localChanges = 0;

  // The server's track list, its artists' own pictures and the account's data as last downloaded, each with its version
  // (the server's ETag), so that a refresh downloads only what changed.
  List<Track> _serverTracks = const [];
  String? _serverTracksVersion;
  Map<String, String>? _artistPictures;
  String? _artistPicturesVersion;
  String? _relatedMusicVersion;
  String? _listeningPairsVersion;
  UserDataSnapshot? _userData;
  String? _userDataVersion;
  Timer? _retry;
  Duration _retryDelay = firstRetry;
  bool _userDataRefreshing = false;
  bool _userDataRefreshAgain = false;
  (String token, DateTime expiresUtc)? _streamToken;
  String? _statusKey;
  List<Object?> _statusArgs = const [];
  bool _offlineMode = false;
  bool _offlineByItself = false;

  bool _disposed = false;

  String serverUrl = defaultServerUrl;
  ServerConnectionState state = ServerConnectionState.notConfigured;
  UserInfo? currentUser;

  /// What the server said of itself when this device last signed in or connected; null before that, and from a server
  /// too old to say.
  ServerInfo? serverInfo;

  /// Whether the server is an older version than this player, and so may lack what the player asks for.
  bool get isServerOlder => _client.isServerOlder;

  /// Whether the server converts tracks for a lower streaming quality; one that can't sends the files as they are.
  bool get serverConverts => serverInfo?.converts ?? true;

  /// Whether this device plays from a server: it keeps a sign-in for one, or still has its tracks from the last time.
  bool get usesServer => (_client.authToken ?? '').isNotEmpty || _library.rawTracks.any((t) => !t.isLocal);

  /// Whether this device has music of its own: a folder it scanned.
  bool get usesLocalFolder => _library.musicFolder.isNotEmpty || _library.rawTracks.any((t) => t.isLocal);

  /// Raised whenever state, user or status message changes.
  final Event<void> stateChanged = Event<void>();

  /// A change to the account's data that the server turned down (an account limit, a rule), with why, in the user's
  /// language; the change is undone where it can be (a favourite, a hidden item).
  final Event<String> changeRefused = Event<String>();

  /// The current status text in the active language; it follows language changes.
  String? get statusMessage => _statusKey == null ? null : Localizer.format(_statusKey!, _statusArgs);

  String? get authToken => _client.authToken;

  /// This player's remote-control device ID; the server leaves it out when it tells the account's players of a change
  /// this one made.
  set deviceId(String value) => _client.deviceId = value;

  bool get isLoggedIn => state == ServerConnectionState.connected && currentUser != null;

  bool get isServerReachable =>
      state == ServerConnectionState.setupRequired ||
      state == ServerConnectionState.loginRequired ||
      state == ServerConnectionState.connected;

  /// Lyrics of a server track; null for local tracks, when signed out, on any failure, or when there are none.
  Future<String?> getLyrics(Track track) async {
    if (track.isLocal || !isLoggedIn) return null;
    try {
      return await _client.getLyrics(serverUrl, track.id);
    } on ServerRequestException catch (e) {
      WiretuneLog.debug('ServerSession', "No lyrics for '${track.title}': $e");
    }
    return null;
  }

  void initialize() {
    final url = _settings.getSetting('server_url', defaultServerUrl);
    serverUrl = url != null && url.isNotEmpty ? url : defaultServerUrl;

    final token = _settings.getSetting('auth_token');
    _client.authToken = token == null || token.isEmpty ? null : token;
    // Until the server confirms the account, what the device kept of it (its hidden items) applies, also offline.
    if (_client.authToken != null) _library.setCurrentUser(_settings.getSetting(_userIdSetting));
    _offlineMode = _settings.getSetting(_offlineModeSetting) == '1';
    _loadUnsentPlays();
    _setState(usesServer ? ServerConnectionState.offline : ServerConnectionState.notConfigured, null);
  }

  /// Offline mode: the server is left alone, so nothing says it can't be reached. The session doesn't connect, nor ask
  /// now and then whether the server is back; it stays "offline" until offline mode is turned off, which connects, or
  /// the user connects to a server ([connect] with an address), which ends it. It lasts across restarts.
  bool get isOfflineMode => _offlineMode;

  /// [byItself]: without a network the app turns it on, and off again with one. That isn't kept across restarts, and
  /// leaves on what the user turned on.
  Future<void> setOfflineMode(bool enabled, {bool byItself = false}) async {
    if (enabled == _offlineMode || (byItself && !enabled && !_offlineByItself)) return;
    _offlineByItself = byItself && enabled;
    _storeOfflineMode(enabled);
    if (!usesServer) return stateChanged.emit(null);
    if (enabled) {
      // Once a connection under way has finished. Changes made before still go to the server, should it answer.
      await _gate.synchronized(() => _setState(ServerConnectionState.offline, null));
    } else {
      await connect();
    }
  }

  void _storeOfflineMode(bool enabled) {
    _offlineMode = enabled;
    _settings.setSetting(_offlineModeSetting, enabled && !_offlineByItself ? '1' : '');
    WiretuneLog.info('ServerSession', 'Offline mode ${enabled ? 'on' : 'off'}.');
  }

  /// The address the user typed, made into a server URL: `http://` is added when no scheme is given, a query, a
  /// fragment and trailing slashes are dropped. Null for anything that is not an http(s) address of a host, or that
  /// carries "user:password@" (which would be stored and logged as part of the address).
  static String? normalizeServerUrl(String? input) {
    if (input == null || input.trim().isEmpty) return null;
    var candidate = input.trim();
    if (!candidate.contains('://')) candidate = 'http://$candidate';

    final uri = Uri.tryParse(candidate);
    if (uri == null || !uri.hasScheme || (uri.scheme != 'http' && uri.scheme != 'https') || uri.host.isEmpty) {
      return null;
    }
    if (uri.userInfo.isNotEmpty) return null;

    var normalized = Uri(
      scheme: uri.scheme,
      host: uri.host,
      port: uri.hasPort ? uri.port : null,
      path: uri.path,
    ).toString();
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  /// Checks the server and, if already signed in, refreshes the library from it. In offline mode only the user's
  /// connecting to an address does (and ends offline mode).
  Future<void> connect([String? newServerUrl]) => _gate.synchronized(
    () => _guarded(() async {
      if (_offlineMode) {
        if (newServerUrl == null) return;
        _storeOfflineMode(false);
      }
      if (newServerUrl != null) {
        final normalized = normalizeServerUrl(newServerUrl);
        if (normalized == null) {
          _setState(ServerConnectionState.offline, 'SessionInvalidUrl', [newServerUrl]);
          return;
        }
        if (normalized.toLowerCase() != serverUrl.toLowerCase()) {
          serverUrl = normalized;
          _forgetToken(); // a token is never sent to a different server
        }
        _settings.setSetting('server_url', serverUrl);
      }

      _setState(ServerConnectionState.connecting, 'SessionConnecting');
      WiretuneLog.info('ServerSession', "Connecting to '$serverUrl'");

      if (await _client.checkSetupRequired(serverUrl)) {
        _setState(ServerConnectionState.setupRequired, 'SessionSetupRequired');
        return;
      }
      if (_client.authToken == null || _client.authToken!.isEmpty) {
        _setState(ServerConnectionState.loginRequired, 'SessionLoginRequired');
        return;
      }

      final user = currentUser = await _client.getCurrentUser(serverUrl);
      _library.setCurrentUser(user.id);
      await _renewSignIn();
      await _refreshLibraryCore();
    }),
  );

  /// Runs a server operation and turns every failure into a session state the interface can show. The callers are
  /// fire-and-forget commands, where an escaping exception would end up unhandled, and the state must never be left
  /// at "connecting".
  Future<void> _guarded(Future<void> Function() operation) async {
    try {
      await operation();
    } on ServerUnauthorizedException catch (e) {
      if (e.token != null && e.token != _client.authToken) {
        // Refused for a token that has been replaced meanwhile (a password change): the session itself still stands.
        WiretuneLog.info('ServerSession', 'A request with a replaced sign-in token was refused.');
        return;
      }
      _forgetToken();
      _setState(ServerConnectionState.loginRequired, switch (e.code) {
        ErrorCodes.passwordChanged => 'ErrorPasswordChanged',
        ErrorCodes.accountRemoved => 'ErrorAccountRemoved',
        _ => 'ErrorSessionExpired',
      });
    } on ServerRequestException catch (e) {
      WiretuneLog.warn('ServerSession', "Server '$serverUrl' unavailable: ${e.message}");
      _setState(ServerConnectionState.offline, 'SessionUnreachable', [serverUrl, e.message]);
    } catch (e, s) {
      WiretuneLog.error('ServerSession', "Unexpected failure talking to '$serverUrl'", e, s);
      _setState(ServerConnectionState.offline, 'SessionUnexpected', ['$e']);
    }
  }

  /// A sign-in that stays is renewed each time the device connects, so one that is used never runs out. A server from
  /// before it could renew answers "not found", and the sign-in lasts its 90 days.
  Future<void> _renewSignIn() async {
    if ((_settings.getSetting('auth_token') ?? '').isEmpty) return;
    try {
      final auth = await _client.renewSignIn(serverUrl);
      _client.authToken = auth.token;
      _settings.setSetting('auth_token', auth.token);
    } on ServerRequestException catch (e) {
      WiretuneLog.debug('ServerSession', 'The sign-in was not renewed: ${e.message}');
    }
  }

  /// Returns null on success, otherwise a user-facing error message.
  Future<String?> login(String username, String password, bool rememberMe) => _authenticate(
    () => _client.login(serverUrl, username.trim(), password, rememberMe),
    rememberMe,
    'ErrorWrongCredentials',
  );

  /// Signs in with a one-time code from another device of the account (a QR code), staying signed in. Returns null on
  /// success, otherwise a user-facing error message.
  Future<String?> loginWithCode(String code) =>
      _authenticate(() => _client.loginWithCode(serverUrl, code), true, 'ErrorSignInCodeInvalid');

  /// A one-time code that signs another device in to this account ([loginWithCode]).
  Future<SignInCode> createSignInCode() => _client.createSignInCode(serverUrl);

  /// Creates the first (administrator) account. Returns null on success, otherwise a user-facing error message.
  Future<String?> setupAdmin(String username, String password, [String? setupCode]) =>
      _authenticate(() => _client.setupAdmin(serverUrl, username.trim(), password, setupCode), true, 'SessionRejected');

  Future<String?> _authenticate(Future<AuthResponse> Function() call, bool rememberMe, String unauthorizedKey) =>
      _gate.synchronized(() async {
        AuthResponse auth;
        try {
          auth = await call();
        } on ServerUnauthorizedException {
          return Localizer.get(unauthorizedKey);
        } on ServerRequestException catch (e) {
          if (e.statusCode == 409) {
            // Another player finished the first-run setup in the meantime.
            _setState(ServerConnectionState.loginRequired, 'SessionAlreadySetUp');
            return statusMessage;
          }
          if (e.statusCode == null) {
            _setState(ServerConnectionState.offline, 'SessionUnreachable', [serverUrl, e.message]);
            return e.message;
          }
          // A code the player knows is a whole sentence in the user's language already.
          return e.code != null && e.message != e.code
              ? e.message
              : Localizer.format('SessionRejectedWith', [e.message]);
        }

        _streamToken = null;
        _client.authToken = auth.token;
        currentUser = auth.user;
        _library.setCurrentUser(auth.user.id);
        await _guarded(() async {
          _settings.setSetting('auth_token', rememberMe ? auth.token : '');
          _settings.setSetting(_userIdSetting, rememberMe ? auth.user.id : '');
          await _refreshLibraryCore();
        });

        // The credentials were accepted; if the library download then failed, the state says why.
        return state == ServerConnectionState.connected ? null : statusMessage;
      });

  Future<void> logout() async {
    // Changes the user just made still have to reach the server while the token is valid, but a server that does not
    // answer must not keep the user from signing out.
    await flushUserData(const Duration(seconds: 10));

    await _gate.synchronized(() async {
      // The account's tracks, playlists and hidden items go while the library still knows whose they are.
      _library.removeServerTracks();
      _serverTracks = const [];
      _forgetToken();
      _setState(ServerConnectionState.loginRequired, 'SessionSignedOut');
    });
  }

  /// Downloads what changed on the server since the last download: the track list (a scan found new music), the
  /// account's data, or both. Quietly: the session stays connected meanwhile.
  Future<void> refreshLibrary() => _gate.synchronized(
    () => _guarded(() async {
      if (isLoggedIn) await _downloadLibrary(always: false);
    }),
  );

  /// The player came back to the front: a server that was out of reach is asked again at once, and a connected one
  /// whether its library changed meanwhile.
  Future<void> resume() async {
    if (state == ServerConnectionState.offline) {
      _retry?.cancel();
      _retry = null;
      _retryDelay = firstRetry;
      await _retryConnect();
    } else {
      await refreshLibrary();
    }
  }

  /// Downloads the account's favourites, play counts, playlists and hidden items again, when another of its players
  /// changed them, and applies them to the track list as it was last downloaded (which isn't downloaded again). A
  /// change made here meanwhile wins: the downloaded data is then dropped, and the server's word on that change brings
  /// the next refresh.
  Future<void> refreshUserData() async {
    if (_userDataRefreshing) {
      _userDataRefreshAgain = true;
      return;
    }
    _userDataRefreshing = true;
    try {
      do {
        _userDataRefreshAgain = false;
        await _gate.synchronized(() => _guarded(_refreshUserDataCore));
      } while (_userDataRefreshAgain);
    } finally {
      _userDataRefreshing = false;
    }
  }

  Future<void> _refreshUserDataCore() async {
    if (isLoggedIn && await _fetchUserData() && isLoggedIn) {
      _library.mergeServerTracks(_serverTracks, _userData!, artistPictures: _artistPictures);
    }
  }

  /// Downloads the account's data if it changed, once the changes made here have reached the server; true when it
  /// did. A change made while it downloads would be undone by it, so then it is asked again (a few times at most).
  Future<bool> _fetchUserData() async {
    var changed = false;
    for (var attempt = 1; attempt <= 3; attempt++) {
      // What the user changed so far must reach the server before its data is downloaded, or the download undoes it.
      await flushUserData(const Duration(seconds: 10));
      final changes = _localChanges;
      final answer = await _client.getUserData(serverUrl, _userDataVersion);
      if (answer != null) {
        _userData = answer.data;
        _userDataVersion = answer.version;
        changed = true;
      }
      if (changes == _localChanges) break;
    }
    return changed;
  }

  Future<List<UserInfo>> getUsers() => _client.getUsers(serverUrl);

  Future<UserInfo> addUser(String username, String password) => _client.addUser(serverUrl, username, password);

  Future<List<AccountInfo>> getAccounts() => _client.getAccounts(serverUrl);

  Future<List<Recommendation>> getRecommendations() => _client.getRecommendations(serverUrl);

  Future<List<String>> recommend(RecommendationKind kind, String itemId, List<String> to, String note) =>
      _client.recommend(serverUrl, kind, itemId, to, note);

  Future<void> markRecommendationsSeen() => _client.markRecommendationsSeen(serverUrl);

  Future<void> removeRecommendation(String id) => _client.removeRecommendation(serverUrl, id);

  Future<void> setPlaylistMember(String playlistId, String accountId, bool shared) =>
      _client.setPlaylistMember(serverUrl, playlistId, accountId, shared);

  Future<List<PlaylistInvite>> getPlaylistInvites() => _client.getPlaylistInvites(serverUrl);

  Future<void> answerPlaylistInvite(String playlistId, bool join) =>
      _client.answerPlaylistInvite(serverUrl, playlistId, join);

  Future<List<Blend>> getBlends() => _client.getBlends(serverUrl);

  Future<Blend> inviteToBlend(String accountId) => _client.inviteToBlend(serverUrl, accountId);

  Future<void> leaveBlend(String id) => _client.leaveBlend(serverUrl, id);

  Future<void> deleteUser(String userId) => _client.deleteUser(serverUrl, userId);

  /// Changes the account's password. The server signs out every other session of the account and hands this one a new
  /// token, which replaces the stored one. Throws [ServerRequestException] or [ServerUnauthorizedException] when the
  /// password could not be changed.
  Future<void> changePassword(String newPassword) async {
    // What is on its way to the server goes with the old token, before it stops working.
    await flushUserData(const Duration(seconds: 10));
    await _gate.synchronized(() async {
      final renewed = await _client.changePassword(serverUrl, newPassword);
      _client.authToken = renewed.token;
      _streamToken = null;
      // Kept only when the old one was ("stay signed in").
      if ((_settings.getSetting('auth_token') ?? '').isNotEmpty) {
        _settings.setSetting('auth_token', renewed.token);
      }
      stateChanged.emit(null);
    });
  }

  Future<void> adminResetPassword(String userId, String newPassword) =>
      _client.adminResetPassword(serverUrl, userId, newPassword);

  /// Gives the signed-in account the name [username]; it signs in with it from now on. Throws as [changePassword].
  Future<void> changeUsername(String username) async {
    final user = await _client.changeUsername(serverUrl, username.trim());
    if (currentUser?.id != user.id) return; // signed out or in as another meanwhile
    currentUser = user;
    stateChanged.emit(null);
  }

  /// Asks the server for the signed-in account again: another of its players renamed it, or the administrator did.
  Future<void> refreshCurrentUser() async {
    final user = currentUser;
    if (user == null || !isLoggedIn) return;
    try {
      final now = await _client.getCurrentUser(serverUrl);
      if (currentUser?.id != now.id) return;
      currentUser = now;
      stateChanged.emit(null);
    } catch (e) {
      WiretuneLog.debug('ServerSession', 'Could not ask for the account again: $e');
    }
  }

  Future<UserInfo> renameUser(String userId, String username) => _client.renameUser(serverUrl, userId, username.trim());

  Future<ServerConfigInfo> setMembersCanRename(bool allowed) => _client.setMembersCanRename(serverUrl, allowed);

  Future<ServerConfigInfo> setOnlineLookups(bool on) => _client.setOnlineLookups(serverUrl, on);

  Future<List<Credit>> getCredits(String trackId) => _client.getCredits(serverUrl, trackId);

  Future<({Map<String, int> plays, DateTime? since})> getPlays(DateTime from, DateTime until) =>
      _client.getPlays(serverUrl, from, until);

  Future<List<AccountInfo>> getBlocked() => _client.getBlocked(serverUrl);

  Future<void> setBlocked(String userId, bool blocked) => _client.setBlocked(serverUrl, userId, blocked);

  Future<ServerConfigInfo> getServerConfig() => _client.getServerConfig(serverUrl);

  Future<ServerConfigInfo> saveServerFolder(String folder) => _client.saveServerFolder(serverUrl, folder);

  Future<ServerLibraryStatus> getLibraryStatus() => _client.getLibraryStatus(serverUrl);

  Future<void> triggerServerScan() => _client.triggerScan(serverUrl);

  /// The local folder was scanned: without a server, the session says that the local library is in use.
  void useLocalLibrary() {
    if (!usesServer) {
      _setState(ServerConnectionState.notConfigured, 'SessionLocalInUse');
    } else if (state == ServerConnectionState.connected) {
      _setState(ServerConnectionState.connected, null);
    }
  }

  Future<void> _refreshLibraryCore() async {
    _setState(ServerConnectionState.connecting, 'SessionDownloading');
    // What was played while the server was away is counted before its counts are downloaded.
    if (_unsentPlays.isNotEmpty) {
      _enqueue(_pushPlays);
      await flushUserData(const Duration(seconds: 10));
    }
    final info = serverInfo = await _client.getServerInfo(serverUrl);
    _client.isServerOlder = info == null || UpdateCheck.compareVersions(info.version, UpdateCheck.currentVersion) < 0;
    await _downloadLibrary(always: true);
    _setState(ServerConnectionState.connected, null);
  }

  /// Downloads the track list, the artists' own pictures and the account's data, each unless it is still the one
  /// downloaded last, and puts them in the library. Unless [always], nothing changes when none did.
  Future<void> _downloadLibrary({required bool always}) async {
    final list = await _client.fetchTracks(serverUrl, _serverTracksVersion);
    if (list != null) {
      _serverTracks = list.tracks;
      _serverTracksVersion = list.version;
    }
    final pictures = await _client.fetchArtistPictures(serverUrl, _artistPicturesVersion);
    final known = _artistPictures;
    final picturesChanged =
        pictures != null &&
        (known == null ||
            known.length != pictures.pictures.length ||
            pictures.pictures.entries.any((e) => known[e.key] != e.value));
    if (pictures != null) {
      _artistPictures = pictures.pictures;
      _artistPicturesVersion = pictures.version;
    }
    await _fetchRelatedMusic();
    if (!await _fetchUserData() && list == null && !picturesChanged && !always) return;
    _library.mergeServerTracks(_serverTracks, _userData!, artistPictures: _artistPictures);
    WiretuneLog.info(
      'ServerSession',
      "Loaded ${_serverTracks.length} tracks from '$serverUrl'. Total library: ${_library.tracks.length} tracks.",
    );
  }

  /// What the server knows of which music is alike, and which artists the account plays together, each unless it is the
  /// one downloaded last. They only make Autoplay and the related rows better, so a server that fails to give them
  /// (rather than can't be reached) doesn't stop the library.
  Future<void> _fetchRelatedMusic() async {
    try {
      final related = await _client.fetchRelatedMusic(serverUrl, _relatedMusicVersion);
      if (related != null) {
        _relatedMusicVersion = related.version;
        _library.setRelatedMusic(facts: related.facts);
      }
      final pairs = await _client.fetchListeningPairs(serverUrl, _listeningPairsVersion);
      if (pairs != null) {
        _listeningPairsVersion = pairs.version;
        _library.setRelatedMusic(pairs: pairs.pairs);
      }
    } on ServerRequestException catch (e) {
      if (e.statusCode == null || e is ServerUnauthorizedException) rethrow;
      WiretuneLog.warn('ServerSession', 'Which music is alike could not be downloaded: ${e.message}');
    }
  }

  /// The token for stream URLs: a short-lived one that opens only the audio and cover routes, so that the URL (which
  /// ends up in decoder logs) never carries the sign-in token. Null when signed out or when no token could be had.
  Future<String?> getStreamToken() async {
    if ((_client.authToken ?? '').isEmpty) return null;
    if (_isFresh(_streamToken)) return _streamToken!.$1;

    return _streamTokenGate.synchronized(() async {
      if (_isFresh(_streamToken)) return _streamToken!.$1;
      try {
        final issued = await _client.getStreamToken(serverUrl);
        _streamToken = (issued.token, issued.expiresAt.toUtc());
      } on ServerRequestException catch (e) {
        // The token we hold (if any) may still be valid for a while; otherwise playback fails with the server's answer.
        WiretuneLog.warn('ServerSession', 'Could not get a stream token: $e');
      }
      final held = _streamToken;
      return held != null && held.$2.isAfter(DateTime.now().toUtc()) ? held.$1 : null;
    });
  }

  static bool _isFresh((String, DateTime)? token) =>
      token != null && token.$2.difference(DateTime.now().toUtc()) > _streamTokenRefreshMargin;

  void _forgetToken() {
    _streamToken = null;
    _serverTracksVersion = null;
    _artistPictures = null;
    _artistPicturesVersion = null;
    _relatedMusicVersion = null;
    _listeningPairsVersion = null;
    _userData = null;
    _userDataVersion = null;
    _client.authToken = null;
    _client.isServerOlder = false;
    _unsentPlays.clear(); // they were that account's
    _saveUnsentPlays();
    serverInfo = null;
    currentUser = null;
    _library.setCurrentUser(null);
    _settings.setSetting('auth_token', '');
    _settings.setSetting(_userIdSetting, '');
  }

  /// [messageKey] is the key of the status text; the text is rendered on demand so that it follows language changes.
  void _setState(ServerConnectionState newState, String? messageKey, [List<Object?> args = const []]) {
    // In offline mode being out of touch is what was asked for, whatever happened (a change sent earlier failing), and
    // nothing to tell.
    final asked = _offlineMode && newState == ServerConnectionState.offline;
    state = newState;
    _statusKey = asked ? null : messageKey;
    _statusArgs = asked ? const [] : args;
    _library.serverConnected = isLoggedIn;
    if (newState == ServerConnectionState.offline) {
      _retryLater();
    } else if (newState != ServerConnectionState.connecting) {
      _retry?.cancel();
      _retry = null;
      _retryDelay = firstRetry;
    }
    stateChanged.emit(null);
  }

  // ── Coming back by itself ──

  /// While the server is out of reach, it is asked now and then whether it is back, quietly: the session shows
  /// "offline" until it answers, and then connects.
  void _retryLater() {
    if (_retry != null || _disposed || _offlineMode) return;
    _retry = Timer(_retryDelay, () {
      _retry = null;
      final doubled = _retryDelay * 2;
      _retryDelay = doubled > _lastRetry ? _lastRetry : doubled;
      unawaited(_retryConnect());
    });
  }

  Future<void> _retryConnect() async {
    if (state != ServerConnectionState.offline || !usesServer || _offlineMode) return;
    try {
      await _client.checkSetupRequired(serverUrl);
    } on Exception {
      if (state == ServerConnectionState.offline) _retryLater();
      return;
    }
    if (state == ServerConnectionState.offline) await connect();
  }

  // ── The account's favourites, play counts and playlists ──

  /// Whether changes can be sent to the server now. Deliberately independent of [state]: a change made while connected
  /// is still sent when the session briefly shows "connecting" because of a refresh.
  bool get _canPush => currentUser != null && (_client.authToken ?? '').isNotEmpty;

  /// A change of the account's data made here, for the server. What the library shows is no longer the data downloaded
  /// last, so the next download can't be skipped as "not modified": that data may be what the server holds again.
  void _change(Future<void> Function() job) {
    _localChanges++;
    _userDataVersion = null;
    _enqueue(job);
  }

  void _enqueue(Future<void> Function() job) {
    _pushQueue.add(job);
    if (!_pushLoopRunning) unawaited(_pushLoop());
  }

  Future<void> _pushLoop() async {
    _pushLoopRunning = true;
    try {
      while (_pushQueue.isNotEmpty) {
        final job = _pushQueue.removeFirst();
        try {
          await job();
        } catch (e, s) {
          WiretuneLog.error('ServerSession', 'Sending a change to the server failed: $e', e, s);
        }
      }
    } finally {
      _pushLoopRunning = false;
    }
  }

  /// Completes when every change made so far has been sent (or failed), or after [timeout].
  Future<void> flushUserData([Duration timeout = const Duration(seconds: 30)]) async {
    final done = Completer<void>();
    _enqueue(() async => done.complete());
    try {
      await done.future.timeout(timeout);
    } on TimeoutException {
      WiretuneLog.warn('ServerSession', 'Gave up waiting for pending changes to reach the server.');
    }
  }

  /// The server answered, and said no: an invalid value, an account limit or a body that is too big.
  static bool _isRefusal(ServerRequestException e) => e.statusCode == 400 || e.statusCode == 409 || e.statusCode == 413;

  /// Sends one change. A server that refuses it can be reached, so the session keeps its state (the change is not
  /// kept); any other failure is handled like every server call. False says it was not sent.
  Future<bool> _sendChange(Future<void> Function() send) async {
    var sent = false;
    await _guarded(() async {
      try {
        await send();
        sent = true;
      } on ServerRequestException catch (e) {
        if (!_isRefusal(e)) rethrow;
        WiretuneLog.warn('ServerSession', 'The server did not accept a change: ${e.message}');
        changeRefused.emit(e.message);
      }
    });
    return sent;
  }

  Future<void> _pushFavorite(Track track) async {
    if (!_canPush) return;
    final favorite = _library.isFavorite(track.id);
    final sent = await _sendChange(() => _client.setFavorite(serverUrl, track.id, favorite));
    // The server did not take it: show the star as it really is instead of pretending.
    if (!sent) _library.setFavorite(track.id, !favorite);
  }

  /// The plays of server tracks the server hasn't been told of yet, each with its time: the ones made while it was out
  /// of reach wait here, across restarts, until it answers.
  final Queue<(String, DateTime)> _unsentPlays = Queue();
  static const String _unsentPlaysSetting = 'unsent_plays';

  void _loadUnsentPlays() {
    try {
      final saved = jsonDecode(_settings.getSetting(_unsentPlaysSetting) ?? '[]');
      for (final play in saved as List) {
        final at = parseIsoUtc((play as List)[1]);
        if (at != null) _unsentPlays.add((play[0] as String, at));
      }
    } catch (e) {
      WiretuneLog.warn('ServerSession', 'The plays kept for the server could not be read: $e');
    }
  }

  void _saveUnsentPlays() => _settings.setSetting(
    _unsentPlaysSetting,
    jsonEncode([
      for (final (id, at) in _unsentPlays) [id, formatIsoUtc(at)],
    ]),
  );

  /// Sends the plays the server hasn't got, oldest first. One it refuses (a track it no longer has, the account's limit)
  /// is dropped; when it can't be reached the rest wait.
  Future<void> _pushPlays() async {
    while (_canPush && _unsentPlays.isNotEmpty) {
      final (trackId, at) = _unsentPlays.first;
      var answered = false;
      await _guarded(() async {
        try {
          await _client.recordPlay(serverUrl, trackId, at);
        } on ServerRequestException catch (e) {
          if (e.statusCode == null || e.statusCode! >= 500) rethrow;
          WiretuneLog.warn('ServerSession', 'The server did not count a play: ${e.message}');
        }
        answered = true;
      });
      if (!answered) return;
      _unsentPlays.removeFirst();
      _saveUnsentPlays();
    }
  }

  Future<void> _pushPlaylist(String playlistId) async {
    if (!_canPush) return;
    // Read when it is this change's turn, so a burst of edits ends with the latest state on the server.
    final playlist = _library.getPlaylist(playlistId);
    if (playlist == null || !playlist.isServer) return;
    await _sendChange(() => _client.savePlaylist(serverUrl, playlist));
  }

  Future<void> _pushPlaylistRemoved(String playlistId) async {
    if (!_canPush) return;
    await _sendChange(() => _client.deletePlaylist(serverUrl, playlistId));
  }

  Future<void> _pushHidden(HiddenKind kind, String id, bool hidden) async {
    if (!_canPush) return;
    final sent = await _sendChange(() => _client.setHidden(serverUrl, kind, id, hidden));
    if (!sent) _library.setHiddenLocal(kind, id, !hidden);
  }

  void dispose() {
    _disposed = true;
    _retry?.cancel();
    for (final unsubscribe in _unsubscribers) {
      unsubscribe();
    }
    _unsubscribers.clear();
    _client.close();
  }
}
