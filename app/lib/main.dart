// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' hide Track;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wiretune_core/wiretune_core.dart';

import 'src/app.dart';
import 'src/audio/media_kit_driver.dart';
import 'src/connect_link.dart';
import 'src/audio/media_session.dart';
import 'src/audio/mobile_audio.dart';
import 'src/audio/tizen_driver.dart';
import 'src/debug/ui_automation_server.dart';
import 'src/platform.dart';
import 'src/update_installer.dart';
import 'src/view_models/main_view_model.dart';
import 'src/widgets/cover_image.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final platform = await AppPlatform.detect();

  // A desktop keeps its data in the user's application data folder (AppPaths); the others in the app's private support
  // folder. Android downloads into the music folder the system lets the app write to without a permission.
  if (!platform.isDesktop) AppPaths.platformDataRoot = (await getApplicationSupportDirectory()).path;
  AppPaths.platformMusicFolder = await platform.androidMusicDirectory();
  WiretuneLog.initialize();
  // The server's covers are kept where the system keeps caches (and may clear them when space runs out); a player
  // given a data folder of its own keeps them there too.
  try {
    final ownData = (Platform.environment[AppPaths.dataDirectoryEnvironmentVariable] ?? '').isNotEmpty;
    final root = ownData ? AppPaths.getDataDirectory() : (await getApplicationCacheDirectory()).path;
    CoverArt.cacheDirectory = p.join(root, 'ServerCovers');
    unawaited(CoverArt.trimCache());
  } catch (e) {
    WiretuneLog.warn('Main', 'No cache folder for covers, so they are kept in memory only: $e');
  }

  if (platform.isAndroid || platform.isIOS) {
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  }
  if (platform.isDesktop) await _prepareWindow(platform);
  // A TV is steered with the remote: the focused item is always highlighted, not only after a key press.
  if (platform.isTv) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  // Covers are decoded at the size they are shown; a TV's large grid needs more room than the default 100 MB.
  PaintingBinding.instance.imageCache.maximumSizeBytes = (platform.isTv ? 160 : 120) << 20;

  final AudioDriver driver;
  if (platform.isTizen) {
    driver = TizenAudioDriver();
  } else {
    MediaKit.ensureInitialized();
    // A phone decodes for the spectrum with its own decoder (it has no ffmpeg), and only while one is on screen.
    final phone = platform.isMobile;
    driver = MediaKitAudioDriver(
      allowDeviceSelection: platform.isDesktop,
      enableSpectrum: platform.isDesktop || phone,
      spectrumOnlyWhenShown: phone,
      pcmDecoder: phone ? MobileAudio.decodeForSpectrum : null,
      // Android's starts where the track is after a jump; iOS's from the beginning always.
      pcmDecoderSeeks: platform.isAndroid,
    );
  }

  final repository = LibraryRepository(DatabaseManager());
  final library = LibraryService(repository, MetadataScanner());
  final session = ServerSession(library, repository);
  // Only a release build looks for updates: one built from source would replace itself with the release.
  final updateInstaller = kReleaseMode ? await UpdateInstaller.detect(platform) : null;
  late final MainViewModel vm;
  vm = MainViewModel(
    WiretuneAudioEngine(driver),
    library,
    session,
    onlineLyrics: OnlineLyrics.createDefault(),
    artistPictures: ArtistPictureService.createDefault(),
    capabilities: DeviceCapabilities(
      supportsLocalFolder: platform.supportsLocalFolder,
      requestFolderAccess: platform.requestAudioAccess,
      kind: _deviceKind(platform),
      // A computer goes by its host name; a phone's is "localhost", so it goes by "Phone" until it is given a name.
      name: platform.isDesktop ? Platform.localHostname : '',
      network: platform.isAndroid || platform.isIOS ? _network() : null,
    ),
    updateCheck: updateInstaller == null ? null : UpdateCheck(),
    updateInstaller: updateInstaller,
    // Streamers on the network: iOS lets an app search them only with a permission from Apple, and a TV is played on.
    upnp: platform.isIOS || platform.isTizen ? null : UpnpClient(),
    quit: ({relaunch}) async {
      await _shutDown(vm);
      if (relaunch != null) await Process.start(relaunch, const [], mode: ProcessStartMode.detached);
      await windowManager.destroy();
    },
  );
  // Cover requests to the server carry the sign-in token.
  session.stateChanged.listen((_) {
    CoverArt.serverUrl = session.serverUrl.isEmpty ? null : session.serverUrl;
    CoverArt.authToken = session.authToken;
  });
  CoverArt.localCopy = vm.downloadService.localCover;
  // Of what plays offline, and of each track as it plays, which the cache keeps; until the phone leaves Wi-Fi.
  void keepPictures(Iterable<Track> tracks) => unawaited(
    CoverArt.keep(vm.picturesOf(tracks).takeWhile((_) => session.isLoggedIn && !vm.downloadService.isOnMobileData)),
  );
  library.libraryChanged.listen((_) => keepPictures(vm.offlineTracks));
  vm.audioEngine.trackChanged.listen((track) => keepPictures([if (track != null && !track.isLocal) track]));
  unawaited(platform.excludeFromBackup(vm.downloadService.directory));
  unawaited(platform.excludeFromBackup(vm.downloadService.workDirectory));

  // Server tracks played whole are kept for the next time; not on a TV, short of space. On a computer in Cache, beside
  // the downloads (Music/Wiretune). On a phone in the app's own storage, which goes with the app when it is uninstalled
  // (Android leaves what is in Music/, and a Wiretune installed again could neither play nor delete it) and which other
  // music apps don't list: Android's on the shared storage, with the tracks still arriving beside it, so that keeping
  // one is a rename.
  if (!platform.isTv) {
    final own = platform.isAndroid ? (await getExternalStorageDirectory())?.path : null;
    final cache = own != null
        ? StreamCache(p.join(own, 'Cache'), workDirectory: p.join(own, 'CacheParts'))
        : StreamCache(
            platform.isMobile
                ? p.join(AppPaths.getDataDirectory(), 'Cache')
                : p.join(vm.downloadService.directory, 'Cache'),
          );
    vm.audioEngine.setStreamCache(cache);
    unawaited(platform.excludeFromBackup(cache.workDirectory));
    unawaited(platform.excludeFromBackup(cache.directory).then((_) => cache.start()));
  }

  // A failed command (locked database, full disk, ...) must not take the whole player down: log it with its stack
  // trace and show it as an error notice instead, over either layout (a phone's player line is gone without a track).
  // The notice is shown after the frame that is being built, never in the middle of it.
  void report(Object error, StackTrace? stack, {required bool show}) {
    WiretuneLog.error('App', 'Unhandled exception', error, stack);
    if (show) scheduleMicrotask(() => vm.showNotice(Localizer.format('UnexpectedError', ['$error']), isError: true));
  }

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    // What a button or a gesture handler threw is a command that failed; a layout or painting slip is a bug to fix in
    // the code, and only logged.
    report(details.exception, details.stack, show: details.library == 'gesture library');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    report(error, stack, show: true);
    return true;
  };

  if (platform.isAndroid || platform.isIOS) {
    try {
      await MobileAudio.attach(vm.audioEngine);
    } catch (e, s) {
      WiretuneLog.error('App', 'Audio session set-up failed', e, s);
    }
  }
  if (platform.supportsMediaSession) {
    try {
      await WiretuneMediaSession.start(vm);
    } catch (e, s) {
      WiretuneLog.error('App', 'Media session set-up failed', e, s);
    }
  }

  if (platform.isDesktop) {
    await windowManager.setPreventClose(true);
    windowManager.addListener(_DesktopWindowListener(vm));
  }

  runApp(WiretuneApp(vm: vm));
  // Opened by a QR code's link: Android and iOS hand it over as the first route.
  final link = ConnectLink.parse(PlatformDispatcher.instance.defaultRouteName);
  unawaited(vm.start().then((_) => link == null ? null : vm.openConnectLink(link)));
  if (UiAutomationServer.isEnabled) unawaited(UiAutomationServer(vm).start());
}

/// The network the phone is on; mobile data only with neither Wi-Fi nor a cable (a VPN rides on one of those).
Stream<Network> _network() async* {
  final connectivity = Connectivity();
  Network of(List<ConnectivityResult> networks) {
    if (networks.contains(ConnectivityResult.none)) return Network.none;
    final mobile =
        networks.contains(ConnectivityResult.mobile) &&
        !networks.contains(ConnectivityResult.wifi) &&
        !networks.contains(ConnectivityResult.ethernet);
    return mobile ? Network.mobile : Network.wifi;
  }

  try {
    yield of(await connectivity.checkConnectivity());
    yield* connectivity.onConnectivityChanged.map(of);
  } catch (e, s) {
    // Without it the phone streams in its Wi-Fi quality everywhere.
    WiretuneLog.error('App', "The phone's network can't be told", e, s);
  }
}

class _DesktopWindowListener with WindowListener {
  _DesktopWindowListener(this._vm);
  final MainViewModel _vm;

  @override
  void onWindowClose() async {
    await _shutDown(_vm);
    await windowManager.destroy();
  }
}

/// What closing a computer's window does before the window goes: the queue saved, the audio and the rest let go.
Future<void> _shutDown(MainViewModel vm) async {
  try {
    vm.player.saveSession();
    await vm.audioEngine.dispose();
    vm.dispose();
  } catch (e, s) {
    WiretuneLog.error('App', 'Error during desktop window close disposal', e, s);
  }
}

/// What the account's other players see this one as. A phone or a tablet tells by its screen, as the layout does
/// ([WiretuneApp.phoneShortestSide]).
DeviceKind _deviceKind(AppPlatform platform) {
  if (platform.isTv) return DeviceKind.tv;
  if (!platform.isMobile) return DeviceKind.desktop;
  final view = PlatformDispatcher.instance.views.firstOrNull;
  final shortest = view == null ? 0 : view.physicalSize.shortestSide / view.devicePixelRatio;
  return shortest >= WiretuneApp.phoneShortestSide ? DeviceKind.tablet : DeviceKind.phone;
}

/// The desktop window: on Linux and Windows without the system's title bar (the header is the title bar, with its own
/// window buttons) and maximized; on macOS with the usual title bar and traffic lights.
Future<void> _prepareWindow(AppPlatform platform) async {
  await windowManager.ensureInitialized();
  await windowManager.waitUntilReadyToShow(
    WindowOptions(
      title: 'Wiretune',
      minimumSize: const Size(720, 560),
      titleBarStyle: platform.hasCustomWindowFrame ? TitleBarStyle.hidden : TitleBarStyle.normal,
    ),
    () async {
      if (platform.hasCustomWindowFrame) await windowManager.maximize();
      await windowManager.show();
      await windowManager.focus();
    },
  );
}
