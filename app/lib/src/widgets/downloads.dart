// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../theme/app_theme.dart';
import 'buttons.dart';
import 'dialogs.dart';

/// The download button of a list (an album, a playlist, the favourites): keeps the whole list on this device, or lets
/// it go again (asked first). While the copies arrive a ring around it fills up (only as they do: nothing moves on its
/// own). Not there for a list without server tracks, which has nothing to download.
class DownloadListButton extends StatelessWidget {
  const DownloadListButton({
    super.key,
    required this.tracks,
    required this.name,
    required this.isDownloaded,
    required this.onPressed,
  });

  final List<Track> tracks;

  /// What the question before letting it go calls it.
  final String name;
  final bool Function() isDownloaded;
  final VoidCallback onPressed;

  /// The button for [tracks]; null when none of them can be downloaded (the list gets no button).
  static Widget? forTracks(
    List<Track> tracks, {
    required String name,
    required bool Function() isDownloaded,
    required VoidCallback onPressed,
  }) => tracks.any(DownloadService.canDownload)
      ? DownloadListButton(tracks: tracks, name: name, isDownloaded: isDownloaded, onPressed: onPressed)
      : null;

  @override
  Widget build(BuildContext context) {
    final downloads = context.vm.downloads;
    return ValueListenableBuilder(
      valueListenable: downloads.states,
      builder: (context, _, _) {
        final (done, total) = downloads.progressOf(tracks);
        if (total == 0) return const SizedBox.shrink();
        final downloaded = isDownloaded();
        final complete = downloaded && done == total;
        return HeaderIconButton(
          tooltip: !downloaded
              ? context.tr('Download')
              : (complete ? context.tr('RemoveDownload') : context.trf('DownloadsListProgress', [done, total])),
          icon: complete
              ? Icons.download_done_rounded
              : (downloaded ? Icons.downloading_rounded : Icons.download_rounded),
          // Muted like the buttons beside it (bright under the mouse) until it is kept: then the accent.
          color: downloaded ? context.colors.accent : null,
          progress: downloaded && !complete ? done / total : null,
          onPressed: () => toggleListDownload(context, name, downloaded: downloaded, toggle: onPressed),
        );
      },
    );
  }
}

/// A track's download state as an icon: the arrow (not kept), the arrow in progress (waiting or arriving) or the tick
/// (on this device). Null for a track that is not kept.
IconData? downloadIcon(DownloadState state) => switch (state) {
  DownloadState.none => null,
  DownloadState.queued || DownloadState.downloading => Icons.downloading_rounded,
  DownloadState.done => Icons.download_done_rounded,
};

/// What a row says of a track that is on this device: how its download stands, or in offline mode, which shows only what
/// plays without the server, that it is cached. Null for any other.
Widget? keptMark(BuildContext context, Track track) {
  final vm = context.vm;
  if (downloadIcon(vm.downloads.stateOf(track)) case final icon?) {
    return Icon(icon, size: 14, color: context.colors.accent);
  }
  if (track.isLocal || !vm.session.isOfflineMode) return null;
  return Tooltip(
    message: context.tr('TipCached'),
    child: Icon(Icons.cached_rounded, size: 14, color: context.colors.textMuted),
  );
}

/// The tooltip of a track's own download button: download, remove, or why it cannot be removed by itself.
String downloadTip(BuildContext context, Track track) {
  final downloads = context.vm.downloads;
  if (downloads.isDownloadedWithList(track)) return context.tr('TipDownloaded');
  return context.tr(downloads.isTrackDownloaded(track) ? 'RemoveDownload' : 'Download');
}
