# Development

For contributors. Pull request rules and the pre-push checks: [CONTRIBUTING.md](../CONTRIBUTING.md).

## The code

| Folder | What it is |
|---|---|
| `packages/wiretune_core/` | Pure Dart, shared by the server and every player |
| `server/` | The server: the core library with HTTP routes, accounts and per-account data on top |
| `app/` | The Flutter player for every platform |
| `packages/wiretune_platform/` | The player's Android code, as a Flutter plugin |
| `tool/build.dart` | Builds every target into `dist/` ([building.md](building.md)) |

### `packages/wiretune_core/lib/src/`

| | |
|---|---|
| `models/` | Formats (`audio_format.dart`), the library's records, the server's records and error codes (`protocol.dart`), remote-control messages (`remote.dart`) |
| `data/` | SQLite: `DatabaseManager` (schema and upgrades), `LibraryRepository` |
| `metadata/` | The tag reader (`tag_reader.dart`) for every format |
| `services/` | `LibraryService` (the library and user data), the scanner, `server_client.dart` and `ServerSession` (connecting, signing in), remote control, listening together, recommendations, Blends, streamers (`upnp.dart`, `streamers.dart`), downloads, the cache of streamed tracks (`stream_cache.dart`), online lyrics, artist pictures, the update check, the log |
| `audio/` | `WiretuneAudioEngine` (the playback state), the spectrum analyzer |
| `localization/strings.dart` | Every interface text ([how](#texts-and-languages)) |

`lib/testing.dart` has the test doubles every package's tests use.

### `server/lib/src/`

| | |
|---|---|
| `server.dart` | The route table |
| `auth_service.dart`, `jwt.dart`, `setup_code.dart` | Accounts, tokens, the setup code |
| `user_data_service.dart` | Favorites, play counts, playlists, hidden items |
| `recommendation_service.dart` | What the accounts recommend to each other |
| `blend_service.dart` | Blends: two accounts' listening mixed into one playlist |
| `block_service.dart` | Which accounts block which |
| `album_lookup_service.dart`, `credit_lookup_service.dart` | Album genres and labels from Deezer, track credits from MusicBrainz |
| `transcoder.dart` | Converting tracks for a lower streaming quality |
| `http_utils.dart` | JSON answers, errors, ETags |
| `library_scan_service.dart` | Scanning and watching the music folder |
| `remote_hub.dart` | Passing remote-control messages between the players of an account, and of a group listening together |
| `config.dart` | The options |

### `app/lib/src/`

`app/lib/main.dart` starts the player.

| | |
|---|---|
| `view_models/` | What the player shows and does: `MainViewModel` (navigation, settings), `PlayerViewModel` (the queue, playback, remote control), one view model per area |
| `layouts/` | The wide layout (its header, sidebar, player bar and status line in `wide/`) and the phone layout |
| `pages/` | The pages; Settings has a file for each card in `settings/` |
| `widgets/` | Parts shared by the pages: cards and tiles, track lists, the ⋮ menus, title bars, detail headers, sort buttons, player controls |
| `audio/` | `MediaKitAudioDriver` (libmpv), `TizenAudioDriver`, the media session |
| `theme/` | Colors |
| `debug/` | [UI automation](#ui-automation) |
| `connect_link.dart` | The link in the QR codes that connect a phone, and the address they give |
| `update_installer.dart` | Installing an update on each platform |
| `platform.dart` | The [platform channels](#platform-code) |

### How it fits together

- **The server is a headless player.** It runs the same `LibraryService`, scanner and database as the players, with
  HTTP on top.
- **The library** is an immutable `LibrarySnapshot`, rebuilt and swapped whole after each change. A track's ID comes
  from its file path; an album's (`Track.albumId`) from its title and album artist. `Track.tagged` holds the tags,
  `Track.filed` how the library files the track (recomputed on every rebuild).
- **User data** (favorites, play counts, playlists, hidden items) is stored by track ID in `LibraryService`, never on
  a `Track`. For server tracks it belongs to the account.
- **The connection** is the `ServerSession` state machine. Connecting, signing in and refreshing never throw. Server
  pushes (`dataChanged`, `libraryChanged`) share one WebSocket (`/api/remote`) with remote control.
- **Playback:** `WiretuneAudioEngine` owns the playback state and drives one `AudioDriver`. View models are
  `ChangeNotifier`s passed down by `AppScope` (`context.vm`).
- **The database** is SQLite in WAL mode with one synchronous connection. The schema version is in
  `PRAGMA user_version`: older databases are upgraded in place, newer ones are refused.
- **The player and the server** talk over the [HTTP API](api.md).

## Running from source

```bash
cd server && dart run bin/wiretune_server.dart --library /path/to/music --data-dir /tmp/wt-dev-server   # one terminal
cd app && WIRETUNE_DATA_DIR=/tmp/wt-dev flutter run -d linux       # another; or -d windows, -d macos, a phone
```

The throw-away data folders keep your real Wiretune data untouched.

- **Android:** run `flutter run -d <device>` in `app/`, for a phone with USB debugging, an emulator, or a TV after
  `adb connect <tv-ip>`.
- **Samsung TV:** run `sdb connect <tv-ip>`, then `flutter-tizen run -d <tv-ip>:26101` in `app/`
  ([preparing the TV](building.md#samsung-tv-player-tizen)).
- **Android Auto without a car:**
  1. Install the *Android Auto Desktop Head Unit Emulator* (Android Studio → SDK Manager → *SDK Tools*).
  2. On the phone, tap the version number in Android Auto's settings ten times to enable developer mode, allow
     *Unknown sources* and choose *Start head unit server*.
  3. Run `adb forward tcp:5277 tcp:5277` and `$ANDROID_HOME/extras/google/auto/desktop-head-unit`.

## Tests

Each package has its own tests: `dart test` in `packages/wiretune_core/` and `server/`, `flutter test` in `app/`. Run
one file with `dart test test/remote_test.dart`, or filter by name with `--name <pattern>`.

- Server tests start a real server per test, over a generated music folder.
- Core tests use real SQLite and files encoded with `ffmpeg`.
- App tests render every section in both layouts, both themes and several sizes.
  Those of the whole interface start from `shell_support.dart` (`setUpShell`, `pumpApp`) and have a file per topic:
  the player, the list pages, the detail pages, Settings, the search, the TV.

Tests that need `ffmpeg`, `dbus-daemon` or `libmpv` are skipped when it's missing: watch the skip count. Of the real
audio driver they cover only what needs no sound (a source that can't be opened). Nothing automated covers the media
session, Android Auto, audio hardware or the native shells.

### UI automation

Debug builds have a local HTTP remote control for scripted UI tests, started by `WIRETUNE_UI_AUTOMATION=1`:

```bash
cd app && flutter build linux --debug
WIRETUNE_UI_AUTOMATION=1 WIRETUNE_DATA_DIR=/tmp/wt-ui build/linux/x64/debug/bundle/wiretune
curl http://127.0.0.1:5201/api/ui/state
curl 'http://127.0.0.1:5201/api/ui/navigate?section=Albums'
curl 'http://127.0.0.1:5201/api/ui/screenshot?name=albums'        # saved to the temp folder; &scale=2 for a sharper one
curl 'http://127.0.0.1:5201/api/ui/resize?width=400&height=820'   # phone width
curl 'http://127.0.0.1:5201/api/ui/scan-folder?path=/tmp/music'    # a local folder, read
curl 'http://127.0.0.1:5201/api/ui/audio?device=alsa/hw:2,0&exclusive=1'  # the output; a wrong one lists them
curl 'http://127.0.0.1:5201/api/ui/close-window'                   # as the window's close button
```

On Linux, `busctl --user list | grep ReserveDevice` shows who holds each card and `fuser -v /dev/snd/pcmC*` who has
it open; after exclusive playback both must be back with WirePlumber (`pactl list short sinks` lists the card again).

Routes: `app/lib/src/debug/ui_automation_server.dart`. No authentication: only on a development machine
([SECURITY.md](../SECURITY.md#players)).

## Debugging

- Logs: the player writes `wiretune.log` in its data folder ([where](user-guide.md#where-things-are)), the server
  `wiretune-server.log` in its own ([where](server.md#data-directory)). `WIRETUNE_LOG_LEVEL=debug` adds paths and device
  names.
- Every log line goes through `WiretuneLog.redact`, which blanks `token=` values. Keep it that way when logging a URL.
- mpv's warnings and errors are logged under `MediaKitDriver`.
- The device list is mpv's (`mpv --audio-device=help`), plus on Linux the ALSA hardware from `aplay -l`.
- *Settings → Appearance → Performance statistics* shows Flutter's performance overlay.

## Platform code

- **Android:** `MainActivity.kt` shares its Flutter engine with the media service. `packages/wiretune_platform` has TV
  detection, the music folder, the audio permission, the CPU and Wi-Fi locks, installing updates, sharing the log
  (`WiretuneFileProvider.kt`), the spectrum's
  decoder (`PcmDecoder.kt`) and the home-screen widget (`NowPlayingWidget.kt`). Application ID: `com.wiretune.player`.
- **iOS and macOS:** `ios/Runner/Info.plist` declares background audio, local network access and plain HTTP.
  `ios/Runner/AppDelegate.swift` keeps downloads out of backups (`excludeFromBackup`), and `ios/Runner/PcmDecoder.swift`
  decodes for the spectrum. `macos/Runner/*.entitlements` leaves the app unsandboxed; its comment says why. Every
  platform's channel methods are listed on `AppPlatform._channel` (`app/lib/src/platform.dart`).
- **Linux and Windows:** `main.dart` hides the system title bar; the header draws its own window buttons.
- **Tizen:** `tizen/` is the .NET runner. Dart sees Tizen as Linux, so `App.cs` answers the `wiretune/platform` channel
  to report a TV. `tool/build.dart` builds Tizen against the TV's own SQLite and restores `app/pubspec.yaml` afterwards.

## Common changes

### An HTTP endpoint

1. Add the route to the table in `server/lib/src/server.dart` with its access level (never `Access.media` for a new
   one).
2. Validate every input. Answer errors with `errorResponse` and a code from `ErrorCodes`.
3. Put its records in `packages/wiretune_core/lib/src/models/protocol.dart`.
4. Follow the [trust boundaries](../CONTRIBUTING.md#code): never return a server path, take the account from the token
   (`call.principal`).
5. If the player needs it, add a method to `server_client.dart`.
6. Test it with the other server tests, including the `401` and `403` cases, and update [api.md](api.md).

### A file type

Add the extension to `AudioFileTypes` in `models/audio_format.dart`, teach `metadata/tag_reader.dart` its tags and
duration, and add it to the list in [server.md](server.md#scanning).

### Texts and languages

All interface text is in `packages/wiretune_core/lib/src/localization/strings.dart`, one line per key:
`'Key': ('hu', 'en', 'de'),`.

- Widgets use `context.tr('Key')` and `context.trf('Key', [args])`; other code uses `Localizer.get` and
  `Localizer.format`.
- A `_One` variant is used when the first argument is exactly `1`.
- Text built once and kept (status lines, badges) must be rebuilt in the view model's `refreshLocalizedTexts()` to
  follow a language change.
- The tests catch missing translations, mismatched placeholders, and keys used but undefined or defined but unused.

A fourth language is a code change: extend the record and fill in every key, add the constant, a `languages` entry and
the case in `Localizer.lookup`, and update the tests.

### A section or a setting

- A new section starts with an `AppSection` value. The compiler then points to the switches that need its page, icon
  and place in `navVisualOrder`.
- Add it by hand to the sidebar in `layouts/wide/sidebar.dart` and, if it belongs there, the phone's bottom bar in
  `layouts/phone_layout.dart`.
- A persistent setting is a key in the `settings` table, read and written through `LibraryService`.
- Anything the back button must respect goes in `MainViewModel.tryNavigateBack()`.

### An animation

- What moves on its own while music plays asks `AppPlatform.movesWithMusic`, so it runs on a computer only: a phone pays
  for every frame with its battery, and a TV's slow graphics need theirs for the remote.
- What changes often (a progress bar, the logo) sits in a `RepaintBoundary` of its own, or everything round it is
  painted with it.

### App icons

Generated from `app/assets/wiretune.png`: run `dart run flutter_launcher_icons` in `app/`. Tizen's and the Linux menu's
icons are made by hand; the commands are in `app/pubspec.yaml`.

## CI

`.github/workflows/ci.yml`:

- runs the checks in `test.yml` (which a release runs too): formatting and the license headers, `--fatal-infos`
  analysis of every package and `tool/`, and every test, with `ffmpeg` installed
- builds the server, the APKs, the desktop players, the Linux packages and an unsigned iOS app through
  `tool/build.dart`, and keeps `dist/server`, the APKs and the unsigned iOS app as artifacts

*Run workflow* runs it on any branch, for that branch's iPhone app.

It doesn't build Tizen and runs nothing on a device. Releases: [releasing.md](releasing.md).

## What has been tried

| Area | What has been tried |
|---|---|
| Core, server | The tests, on Linux. The server binary has run against a real folder: scanning, sign-in, ranges, covers and live folder changes. Big libraries: [below](#big-libraries) |
| App logic and layouts | The view-model and widget tests ([above](#tests)), including a small phone at 150 % font size and a 1080p TV |
| Downloads, remote control | Against the real server in the tests; remote control also between real devices |
| Linux desktop | Built and run against a real library (1,320 tracks) at several window sizes, with playback, the queue, the spectrum, MPRIS and the device list driven through UI automation |
| Linux packages | The `.deb` and `.rpm` installed and started on Ubuntu 24.04, Debian 13 and Fedora 44 (in containers) |
| Windows | Built and run |
| Android | Built and run on a phone. **Untested on a TV and in a car**, and so is downloading into the shared *Music* folder without a permission (Android 11 and later) |
| macOS | Built by CI only; **never run** |
| iOS | Sideloaded and run on an iPhone (iOS 27). The spectrum came after that and is **untested** |
| Tizen | Built on Fedora and tried briefly on a 2024 Samsung TV (Tizen 8.0): signs in, plays, the remote reaches everything, but navigation is slow and **needs more work** |
| Updates | In the tests: the check, the download and its checksum, and replacing a Linux folder. A Linux folder installed with `install.sh` updated itself from 1.0.2026 to 1.1.2026 on Fedora. The package, Windows, macOS and Android steps are untried |
| Exclusive, bit-perfect | Tried on Linux and Windows with an SMSL SU-1 DAC; not measured ([audio.md](audio.md#bit-perfect)) |

## Big libraries

`dart tool/make_library.dart <folder> <tracks>` makes a made-up library: tagged MP3 files with empty audio (sparse, so 100,000 tracks take 400 MB of disk, mostly folders). Point the server at it and time `GET /api/tracks` with `curl`. The same tracks and seed make the same library.

Measured on the Linux desktop (server built with `dart build cli`; the player side run from source), 2026-10-29. The files are in the disk cache and empty, so the scan time is the best case; a phone was **not** measured.

| Tracks | Scan | `/api/tracks` (plain, gzip) | Answering 304 | Fetch and decode | Snapshot | Merge (SQLite and snapshot) |
|---|---|---|---|---|---|---|
| 10,000 | 0.4 s | 4.9 MB, 0.5 MB | 2 ms | 0.07 s | 91 ms | 0.19 s |
| 50,000 | 2.2 s | 24 MB, 2.6 MB | 1 ms | 0.4 s | 232 ms | 0.55 s |
| 100,000 | 4.6 s | 49 MB, 5.3 MB | 1 ms | 0.8 s | 373 ms | 1.1 s |

The server hashes and compresses each list once after a scan, not for every request (before, a 304 for 100,000 tracks took 241 ms, and a fetch with decoding 1.3 s). The player decodes a big list in another isolate (the longest stall of its event loop during a fetch of 100,000 tracks fell from 870 ms to 200 ms). The snapshot and the merge run on the UI isolate, and stay there: another isolate would work on copies, and the player relies on a track being the same object everywhere. They do less instead since 2026-12-23: each album's and artist's ID is hashed once, equal names aren't compared letter by letter, and only tracks with a favourite or a play have theirs written. Merging again, before and after, with tracks made in memory: 103 and 57 ms at 10,000, 0.60 and 0.35 s at 50,000, 1.36 and 0.79 s at 100,000; hiding a track at 100,000: 0.73 and 0.33 s. About half of what is left at 100,000 is SQLite looking whether each row changed. The player process grew by about 5 KB per track in this run (resident memory, before garbage collection).
