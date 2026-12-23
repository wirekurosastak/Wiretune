// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:async';

import 'package:wiretune_core/wiretune_core.dart';

import 'view_models/main_view_model.dart';
import 'widgets/cover_image.dart';

/// Keeps the pictures of what plays offline on this device while it is connected, until a phone leaves Wi-Fi: of
/// everything once it connects and when the library changes, of a track as it plays (the cache keeps it) or has
/// downloaded, and of an artist when [artistPictures] finds one, which is after the library has loaded.
void keepOfflinePictures(MainViewModel vm, ArtistPictureService artistPictures) {
  bool canFetch() => vm.session.isLoggedIn && !vm.downloadService.isOnMobileData;
  void keep(Iterable<String> pictures) => unawaited(CoverArt.keep(pictures.takeWhile((_) => canFetch())));
  void keepAll() {
    if (canFetch()) keep(vm.picturesOf(vm.offlineTracks));
  }

  vm.session.stateChanged.listen((_) => keepAll()); // the library loads just before the session is connected
  vm.library.libraryChanged.listen((_) => keepAll());
  vm.audioEngine.trackChanged.listen((track) {
    if (track != null && !track.isLocal) keep(vm.picturesOf([track]));
  });
  vm.downloadService.downloaded.listen((track) => keep(vm.picturesOf([track])));
  artistPictures.pictureResolved.listen((artist) {
    if (artist.tracks.any(vm.playsOffline)) keep([artist.picturePath!]);
  });
}
