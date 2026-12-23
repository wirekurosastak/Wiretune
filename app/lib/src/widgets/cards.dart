// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'app_icons.dart';
import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../platform.dart';
import '../theme/app_theme.dart';
import '../view_models/library_view_models.dart';
import '../view_models/main_view_model.dart';
import '../view_models/player_view_model.dart';
import 'badges.dart';
import 'buttons.dart';
import 'cover_flight.dart';
import 'cover_image.dart';
import 'dialogs.dart';
import 'friends.dart';
import 'page_parts.dart';
import 'player_controls.dart';
import 'title_bars.dart';
import 'tv_focus.dart';

/// An album: cover (with its format on it), title, artist, track count and release year, and a play button.
class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.album, required this.onOpen, required this.onPlay, this.withArtist = true});

  final Album album;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  /// Whether its menu leads to the album's artist ([ListMenu.album]).
  final bool withArtist;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cover = CoverImage(path: album.coverArtPath, radius: Radii.medium, placeholderIcon: Icons.album);
    final details = [
      context.trf('TrackCount', [album.trackCount]),
      if (album.releaseYear != null) '${album.releaseYear}',
    ].join('  •  ');
    final menu = ListMenu.album(album, onPlay: onPlay, withArtist: withArtist);
    return _DesktopTile(
      accent: colors.accent,
      onTap: onOpen,
      onSecondaryTap: (position) => menu.showAt(context, position),
      onLongPress: () => menu.preview(context, onOpen: onOpen),
      flightTag: 'album:${album.id}',
      menu: menu.coverButton(context),
      cover: cover,
      lines: [
        _line(album.title, FontSizes.name, FontWeight.w700, colors.textMain),
        _line(album.artist, FontSizes.small, FontWeight.w500, colors.textMuted),
        _line(details, FontSizes.caption, FontWeight.w500, colors.textMuted),
      ],
      badge: QualityTag(tier: album.quality.tier, spec: album.quality.spec),
      play: TilePlayButton(color: colors.accent, onPressed: onPlay, tracks: album.tracks),
    );
  }
}

/// An artist: round picture, name, track count and a play button.
class ArtistCard extends StatelessWidget {
  const ArtistCard({super.key, required this.artist, required this.onOpen, required this.onPlay});

  final Artist artist;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final picture = CoverImage(path: artist.picturePath, circle: true, placeholderIcon: Icons.person);
    final menu = ListMenu.artist(artist, onPlay: onPlay);
    return _DesktopTile(
      accent: colors.accent,
      onTap: onOpen,
      onSecondaryTap: (position) => menu.showAt(context, position),
      onLongPress: () => menu.preview(context, onOpen: onOpen),
      flightTag: 'artist:${artist.id}',
      menu: menu.coverButton(context),
      circle: true,
      cover: picture,
      lines: [
        _line(artist.name, FontSizes.name, FontWeight.w700, colors.textMain, center: true),
        _line(artistCounts(context, artist), FontSizes.small, FontWeight.w500, colors.textMuted, center: true),
      ],
      play: TilePlayButton(color: colors.accent, onPressed: onPlay, tracks: artist.tracks),
    );
  }
}

/// An album's cover as large as a preview shows it.
Widget albumPreviewCover(BuildContext context, Album album) =>
    CoverImage(path: album.coverArtPath, radius: Radii.card, decodeWidth: 640, placeholderIcon: Icons.album);

/// An artist's picture as large as a preview shows it.
Widget artistPreviewPicture(BuildContext context, Artist artist) =>
    CoverImage(path: artist.picturePath, circle: true, decodeWidth: 640, placeholderIcon: Icons.person);

/// How many albums and tracks an artist has, as its tile and its row say it.
String artistCounts(BuildContext context, Artist artist) =>
    '${context.trf('AlbumCount', [artist.albumCount])}  •  ${context.trf('TrackCount', [artist.trackCount])}';

/// In the order they show, in the menu and as a page's header buttons ([PlayShuffleButtons]); a track's ([TrackAction])
/// are in the same.
enum _ListAction { play, shuffle, playNext, addToQueue, addToPlaylist, download, openArtist, recommend, share, remove }

/// The menu of an album, an artist or a playlist: on its tile (the ⋮ on the cover, or a right click), its phone row (the
/// ⋮), a long press's preview ([preview]) and a phone page's top bar (which leaves out the header's buttons; a wide
/// page's header has hiding or deleting as a button too). Play, shuffle, the queue's two, a playlist, the download (when a
/// track of it can be), an album's way to its artist (whose name is no link on a tile or a row), and hiding it
/// (deleting a playlist). On a phone it is a sheet, with the cover and the names on top ([showMenuSheet]).
class ListMenu {
  ListMenu._(
    this.tracks, {
    required this.flightTag,
    required this.name,
    required this.label,
    required this.downloadable,
    required this.onPlay,
    required this.isDownloaded,
    required this.onDownload,
    required this.cover,
    required this.subtitle,
    this.round = false,
    this.artist,
    this.recommend,
    this.removeKey,
    this.removeIcon = Icons.delete_outline_rounded,
    this.onRemove,
    this.removeIsDanger = false,
    this.onShare,
    this.onOpen,
  });

  /// [withArtist]: the menu leads to the album's (first) artist, except on that artist's page.
  factory ListMenu.album(Album album, {required VoidCallback onPlay, bool withArtist = true}) => ListMenu._(
    album.tracks,
    flightTag: 'album:${album.id}',
    name: album.title,
    label: '${album.title} • ${album.artist}',
    downloadable: album.tracks,
    onPlay: onPlay,
    isDownloaded: (vm) => vm.downloads.isAlbumDownloaded(album),
    onDownload: (vm) => vm.downloads.toggleAlbum(album),
    cover: (context, {required large}) => large
        ? albumPreviewCover(context, album)
        : CoverImage(path: album.coverArtPath, size: menuSheetCoverSize, placeholderIcon: Icons.album),
    subtitle: (context) => album.artist,
    artist: withArtist ? album.artistNames.first : null,
    onOpen: (context) => context.vm.openAlbum(album),
    recommend: (RecommendationKind.album, album.id),
    removeKey: 'HideAlbum',
    removeIcon: Icons.visibility_off_outlined,
    onRemove: (context) {
      final vm = context.vm;
      final open = vm.albums.selectedAlbum?.id == album.id;
      // Shown again, it is a new album of the library's: found by its ID.
      vm.hide(
        HiddenKind.album,
        album.id,
        album.title,
        reopen: open ? () => vm.openAlbum(vm.library.getAlbum(album.id)) : null,
      );
      if (vm.albums.selectedAlbum?.id == album.id) vm.albums.closeAlbumDetail();
    },
  );

  factory ListMenu.artist(Artist artist, {required VoidCallback onPlay}) => ListMenu._(
    artist.tracks,
    flightTag: 'artist:${artist.id}',
    name: artist.name,
    label: artist.name,
    // The download keeps the artist's albums, as the button on its page does.
    downloadable: [for (final album in artist.albums) ...album.tracks],
    onPlay: onPlay,
    isDownloaded: (vm) => vm.downloads.isArtistDownloaded(artist),
    onDownload: (vm) => vm.downloads.toggleArtist(artist),
    cover: (context, {required large}) => large
        ? artistPreviewPicture(context, artist)
        : CoverImage(path: artist.picturePath, size: menuSheetCoverSize, circle: true, placeholderIcon: Icons.person),
    subtitle: (context) => artistCounts(context, artist),
    round: true,
    onOpen: (context) => context.vm.openArtist(artist),
    recommend: (RecommendationKind.artist, artist.id),
    removeKey: 'HideArtist',
    removeIcon: Icons.visibility_off_outlined,
    onRemove: (context) {
      final vm = context.vm;
      final open = vm.artists.selectedArtist?.id == artist.id;
      vm.hide(
        HiddenKind.artist,
        artist.id,
        artist.name,
        reopen: open ? () => vm.openArtist(vm.library.getArtist(artist.id)) : null,
      );
      if (vm.artists.selectedArtist?.id == artist.id) vm.artists.closeArtistDetail();
    },
  );

  /// An automatic playlist (most played, recently played) can't be downloaded or deleted.
  factory ListMenu.playlist(Playlist playlist, List<Track> tracks, {required VoidCallback onPlay}) => ListMenu._(
    tracks,
    flightTag: 'playlist:${playlist.id}',
    name: playlist.name,
    label: playlist.name,
    downloadable: playlist.isAutomatic ? const [] : tracks,
    onPlay: onPlay,
    isDownloaded: (vm) => vm.downloads.isPlaylistDownloaded(playlist),
    onDownload: (vm) => vm.downloads.togglePlaylist(playlist),
    cover: (context, {required large}) =>
        PlaylistCover(covers: playlistCovers(tracks), radius: large ? Radii.card : Radii.small),
    subtitle: (context) => context.trf('TrackCount', [playlist.trackCount]),
    onOpen: (context) => context.vm.openPlaylist(playlist),
    removeKey: PlaylistsViewModel.isBlend(playlist)
        ? 'BlendLeave'
        : playlist.isSharedWithMe
        ? 'PlaylistLeave'
        : playlist.isAutomatic
        ? null
        : 'PlaylistDeleteAction',
    removeIcon: PlaylistsViewModel.isBlend(playlist) || playlist.isSharedWithMe
        ? Icons.logout_rounded
        : Icons.delete_outline_rounded,
    removeIsDanger: true,
    // Asked first.
    onRemove: (context) => PlaylistsViewModel.isBlend(playlist)
        ? confirmLeaveBlend(context, playlist)
        : playlist.isSharedWithMe
        ? confirmLeavePlaylist(context, playlist)
        : confirmDeletePlaylist(context, playlist),
    // A server playlist of this account's own: its friends can have it too.
    onShare: playlist.isServer && !playlist.isAutomatic && !playlist.isSharedWithMe
        ? (context) => showPlaylistShare(context, playlist)
        : null,
  );

  /// The favourite tracks, as a list: [name] is the page's.
  factory ListMenu.favorites(List<Track> tracks, {required String name, required VoidCallback onPlay}) => ListMenu._(
    tracks,
    flightTag: 'favorites',
    name: name,
    label: name,
    downloadable: tracks,
    onPlay: onPlay,
    isDownloaded: (vm) => vm.downloads.areFavoritesDownloaded,
    onDownload: (vm) => vm.downloads.toggleFavorites(),
    cover: (context, {required large}) =>
        PlaylistCover(covers: playlistCovers(tracks), radius: large ? Radii.card : Radii.small),
    subtitle: (context) => context.trf('TrackCount', [tracks.length]),
  );

  /// What playing, shuffling, queueing and a playlist take.
  final List<Track> tracks;

  /// Opens its page: a tap on the cover and the names on top of its sheet does, as a tap on its row does.
  final void Function(BuildContext context)? onOpen;

  /// What its cover shows ([CoverFlight]): queued, it flies into the player's.
  final String flightTag;

  /// What a notice calls it (its title or name), and what the playlist dialog does (with the album's artist).
  final String name;
  final String label;
  final List<Track> downloadable;
  final VoidCallback onPlay;
  final bool Function(MainViewModel vm) isDownloaded;
  final void Function(MainViewModel vm) onDownload;

  /// Its cover (an artist's picture), [large] as a long press's preview shows it, else as a phone's menu does.
  final Widget Function(BuildContext context, {required bool large}) cover;

  /// The cover is round (an artist's picture).
  final bool round;

  /// What is under its [name] on a preview and a phone's menu: the album's artist, the counts.
  final String Function(BuildContext context) subtitle;

  /// The artist "Go to artist" opens; null leaves it out.
  final String? artist;

  /// What "Recommend…" sends (an album, an artist); null leaves it out.
  final (RecommendationKind, String)? recommend;
  final String? removeKey;
  final IconData removeIcon;
  final bool removeIsDanger;
  final void Function(BuildContext context)? onRemove;

  /// Shares a playlist with friends; null leaves "Share…" out.
  final void Function(BuildContext context)? onShare;

  /// [header]: the page's header has play, shuffle, the download, the playlist and the queue's two as buttons of their
  /// own. [only]: just those entries. What removes something (the download, a playlist) is red, as in every menu.
  List<PopupMenuEntry<_ListAction>> _items(BuildContext context, {bool header = false, Set<_ListAction>? only}) {
    final vm = context.vm;
    final colors = context.colors;
    PopupMenuItem<_ListAction> item(_ListAction action, IconData? icon, String text, {Color? color, Widget? glyph}) =>
        PopupMenuItem(
          value: action,
          enabled: tracks.isNotEmpty || action == _ListAction.remove,
          child: Row(
            children: [
              IconTheme.merge(
                data: IconThemeData(size: 20, color: color ?? colors.textMuted),
                child: glyph ?? Icon(icon),
              ),
              const SizedBox(width: Gaps.medium),
              Flexible(
                child: Text(text, style: TextStyle(color: color)),
              ),
            ],
          ),
        );
    final downloaded = isDownloaded(vm);
    final entries = [
      if (!header) ...[
        item(_ListAction.play, Icons.play_arrow_rounded, context.tr('Play')),
        item(_ListAction.shuffle, Icons.shuffle_rounded, context.tr('Shuffle')),
      ],
      if (!header) ...[
        item(_ListAction.playNext, null, context.tr('PlayNext'), glyph: const PlayNextIcon()),
        item(_ListAction.addToQueue, Icons.format_list_bulleted_add, context.tr('AddToQueue')),
      ],
      // The page's header has it as a button of its own.
      if (!header) item(_ListAction.addToPlaylist, Icons.playlist_add_rounded, context.tr('AddToPlaylist')),
      if (!header && downloadable.any(vm.downloads.canDownload))
        item(
          _ListAction.download,
          downloaded ? Icons.delete_outline_rounded : Icons.download_rounded,
          context.tr(downloaded ? 'RemoveDownload' : 'Download'),
          color: downloaded ? colors.danger : null,
        ),
      // The page's header has the artist's name as a link.
      if (!header && artist != null) item(_ListAction.openArtist, Icons.person_rounded, context.tr('GoToArtist')),
      if (recommend != null && vm.friends.canRecommend(tracks))
        item(_ListAction.recommend, Icons.send_rounded, context.tr('Recommend')),
      if (onShare != null && vm.friends.isAvailable)
        item(_ListAction.share, Icons.group_add_rounded, context.tr('PlaylistShare')),
      // Hiding or deleting comes last.
      if (removeKey case final key?)
        item(_ListAction.remove, removeIcon, context.tr(key), color: removeIsDanger ? colors.danger : null),
    ];
    return only == null
        ? entries
        : [
            for (final entry in entries)
              if (only.contains(entry.value)) entry,
          ];
  }

  void _run(BuildContext context, _ListAction? action) {
    if (action == null || !context.mounted) return;
    final vm = context.vm;
    switch (action) {
      case _ListAction.play:
        onPlay();
      case _ListAction.shuffle:
        vm.player.shuffleQueue(tracks, () => name);
      case _ListAction.playNext:
        vm.queue(tracks, next: true, name: name);
        CoverFlight.toPlayer(flightTag);
      case _ListAction.addToQueue:
        vm.queue(tracks, next: false, name: name);
        CoverFlight.toPlayer(flightTag);
      case _ListAction.addToPlaylist:
        showAddToPlaylistDialog(context, tracks, label: label, suggestedName: name);
      case _ListAction.download:
        toggleListDownload(context, name, downloaded: isDownloaded(vm), toggle: () => onDownload(vm));
      case _ListAction.openArtist:
        vm.openArtistByName(artist);
      case _ListAction.recommend:
        final (kind, itemId) = recommend!;
        showRecommendDialog(context, kind: kind, itemId: itemId, label: label);
      case _ListAction.share:
        onShare?.call(context);
      case _ListAction.remove:
        onRemove?.call(context);
    }
  }

  /// Opens the menu at [position]; on a phone, as a sheet.
  Future<void> _show(BuildContext context, Offset position) async {
    if (PhoneChrome.isPhone(context)) return _showSheet(context);
    final action = await showMenu<_ListAction>(
      context: context,
      position: RelativeRect.fromLTRB(position.dx, position.dy, position.dx, position.dy),
      items: _items(context),
    );
    if (context.mounted) _run(context, action);
  }

  /// [header]: the page's own menu, whose top doesn't lead to the page it is on.
  Future<void> _showSheet(BuildContext context, {bool header = false, Set<_ListAction>? only}) async {
    final open = onOpen;
    final action = await showMenuSheet(
      context,
      cover: cover(context, large: false),
      round: round,
      title: name,
      subtitle: subtitle(context),
      items: _items(context, header: header, only: only),
      onOpen: header || open == null ? null : () => open(context),
    );
    if (context.mounted) _run(context, action);
  }

  /// Opens the menu at [position] (a right click on a tile).
  Future<void> showAt(BuildContext context, Offset position) => _show(context, position);

  /// A long press's preview: the [cover] large ([round]: an artist's), the [name] and [subtitle] and the whole menu under
  /// them, floating over the page, which blurs behind it. While the finger that pressed is still down, it can slide
  /// onto an entry and choose it by letting go there ([_PressSlide]); let go elsewhere, the preview stays. A tap on the
  /// cover then opens its page ([onOpen]), the cover flying there; a tap anywhere else but the menu closes it.
  Future<void> preview(BuildContext context, {required VoidCallback onOpen}) async {
    var open = false;
    final large = cover(context, large: true);
    final subtitle = this.subtitle(context);
    Widget card(BuildContext dialog, _PressSlide? slide) => _Preview(
      cover: large,
      round: round,
      title: name,
      subtitle: subtitle,
      flightTag: flightTag,
      onOpen: () {
        open = true;
        Navigator.pop(dialog);
      },
      items: _items(dialog),
      slide: slide,
    );

    // While the finger is down, in the screen's overlay: a dialog (a route) would take the finger away.
    final overlay = Overlay.of(context, rootOverlay: true);
    final shown = AnimationController(vsync: overlay, duration: _previewDuration)..forward();
    final slide = _PressSlide();
    final held = OverlayEntry(
      builder: (overlayContext) => IgnorePointer(
        child: AnimatedBuilder(
          animation: shown,
          builder: (context, child) => ColoredBox(
            color: _previewBarrier.withValues(alpha: 0.3 * shown.value),
            child: child,
          ),
          child: _previewFrame(shown, card(overlayContext, slide)),
        ),
      ),
    );
    overlay.insert(held);
    final (chose, choice) = await slide.released;

    _ListAction? action = choice;
    if (chose) {
      // Chosen with the finger: away, and done.
      await shown.reverse();
      held.remove();
    } else {
      // Let go elsewhere: the preview stays, now as a dialog (Back closes it), already in place.
      final route = PageRouteBuilder<_ListAction>(
        opaque: false,
        barrierDismissible: true,
        barrierLabel: context.mounted ? MaterialLocalizations.of(context).modalBarrierDismissLabel : null,
        barrierColor: _previewBarrier.withValues(alpha: 0.3),
        transitionDuration: Duration.zero,
        reverseTransitionDuration: _previewDuration,
        pageBuilder: (dialog, _, _) => card(dialog, null),
        transitionsBuilder: (context, animation, _, child) => _previewFrame(animation, child),
      );
      final result = context.mounted ? Navigator.of(context, rootNavigator: true).push(route) : null;
      WidgetsBinding.instance.addPostFrameCallback((_) => held.remove());
      action = await result;
    }
    held.dispose();
    shown.dispose();
    if (open) onOpen();
    if (context.mounted) _run(context, action);
  }

  static const Duration _previewDuration = Duration(milliseconds: 240);
  static const Color _previewBarrier = Colors.black;

  /// The preview coming in as [animation] runs: the page blurring behind it, the card fading in and growing to its size.
  static Widget _previewFrame(Animation<double> animation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        final blur = 14 * animation.value;
        return BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: child,
        );
      },
      child: FadeTransition(
        opacity: curved,
        child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(curved), child: child),
      ),
    );
  }

  /// The ⋮ button of a row (a phone's, the search's).
  Widget button(BuildContext context) {
    final icon = Icon(Icons.more_vert_rounded, size: 20, color: context.colors.textMuted);
    return PhoneChrome.isPhone(context)
        ? IconButton(icon: icon, tooltip: context.tr('TipMore'), onPressed: () => _showSheet(context))
        : PopupMenuButton<_ListAction>(
            icon: icon,
            tooltip: context.tr('TipMore'),
            onSelected: (action) => _run(context, action),
            itemBuilder: _items,
          );
  }

  /// The ⋮ on a tile's cover: a dark disc, for the white dots to show on any cover.
  Widget coverButton(BuildContext context) => Tooltip(
    message: context.tr('TipMore'),
    child: Material(
      color: const Color(0x99000000),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: SizedBox.square(
        dimension: 32,
        child: PhoneChrome.isPhone(context)
            ? IconButton(
                padding: EdgeInsets.zero,
                iconSize: 18,
                icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                onPressed: () => _showSheet(context),
              )
            : PopupMenuButton<_ListAction>(
                tooltip: '',
                padding: EdgeInsets.zero,
                iconSize: 18,
                icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
                onSelected: (action) => _run(context, action),
                itemBuilder: _items,
              ),
      ),
    ),
  );

  /// The header's button that puts the tracks into a playlist (taken out of its menu), beside the download.
  Widget addToPlaylistButton() => Builder(
    builder: (context) => HeaderIconButton(
      tooltip: context.tr('AddToPlaylist'),
      icon: Icons.playlist_add_rounded,
      onPressed: tracks.isEmpty
          ? null
          : () => showAddToPlaylistDialog(context, tracks, label: label, suggestedName: name),
    ),
  );

  /// The header's Play next and Add to queue (taken out of its menu).
  Widget playNextButton() => _queueButton(_ListAction.playNext, 'PlayNext', glyph: const PlayNextIcon());
  Widget addToQueueButton() => _queueButton(_ListAction.addToQueue, 'AddToQueue', icon: Icons.format_list_bulleted_add);

  Widget _queueButton(_ListAction action, String key, {IconData? icon, Widget? glyph}) => Builder(
    builder: (context) => HeaderIconButton(
      tooltip: context.tr(key),
      icon: icon,
      glyph: glyph,
      onPressed: tracks.isEmpty ? null : () => _run(context, action),
    ),
  );

  /// A phone tab's ⋮ in place of its download button, beside Play and Shuffle (the favourites'): Play next, Add to
  /// queue and the download, the rest of what the list does.
  Widget queueAndDownloadButton() => Builder(
    builder: (context) => HeaderIconButton(
      tooltip: context.tr('TipMore'),
      icon: Icons.more_vert_rounded,
      onPressed: () =>
          _showSheet(context, only: const {_ListAction.playNext, _ListAction.addToQueue, _ListAction.download}),
    ),
  );

  /// Whether the page has anything beside the header's buttons: hiding it, deleting it (an automatic playlist has
  /// neither, and no ⋮).
  bool get _removable => removeKey != null;

  /// The ⋮ of a phone page's top bar ([PinnedTitleBar.menu]): the rest of the menu (play, shuffle, the download, the
  /// playlist and the queue's two are the header's), at hand however far the page is scrolled.
  Widget? topBarButton() => !_removable
      ? null
      : Builder(
          builder: (context) => SizedBox.square(
            dimension: PinnedTitleBar.buttonSize,
            child: IconButton(
              tooltip: context.tr('TipMore'),
              onPressed: () => _showSheet(context, header: true),
              icon: Icon(Icons.more_vert_rounded, size: 24, color: context.colors.textMain),
            ),
          ),
        );

  /// A wide page's "Share…", as a header button of its own; on a phone it is in the top bar's ⋮ ([topBarButton]).
  Widget? shareButton() => onShare == null
      ? null
      : Builder(
          builder: (context) => !context.vm.friends.isAvailable
              ? const SizedBox.shrink()
              : HeaderIconButton(
                  tooltip: context.tr('PlaylistShare'),
                  icon: Icons.group_add_rounded,
                  onPressed: () => _run(context, _ListAction.share),
                ),
        );

  /// A wide page's hide or delete, as a header button of its own beside the others: there is room for it there. On a
  /// phone it is in the top bar's ⋮ instead ([topBarButton]).
  Widget? removeButton() => !_removable
      ? null
      : Builder(
          builder: (context) => HeaderIconButton(
            tooltip: context.tr(removeKey!),
            icon: removeIcon,
            color: removeIsDanger ? context.colors.danger : null,
            onPressed: () => _run(context, _ListAction.remove),
          ),
        );
}

/// The card of [ListMenu.preview]: the cover, which opens its page, the names, and the menu's entries, which close it
/// with their choice. A tap on anything else closes it too.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.cover,
    required this.round,
    required this.title,
    required this.subtitle,
    required this.flightTag,
    required this.onOpen,
    required this.items,
    required this.slide,
  });

  final Widget cover;
  final bool round;
  final String title;
  final String? subtitle;
  final String flightTag;
  final VoidCallback onOpen;
  final List<PopupMenuEntry<_ListAction>> items;

  /// The finger still down from the long press, while it is.
  final _PressSlide? slide;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // A Material under it, for the app's text style: a dialog's page has none of its own.
    return Material(
      type: MaterialType.transparency,
      // The gaps between the cover, the names and the menu, and the names themselves, are the page's: a tap there
      // closes it, as one beside it does.
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.pop(context),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: round ? BoxShape.circle : BoxShape.rectangle,
                        borderRadius: round ? null : BorderRadius.circular(Radii.card),
                        boxShadow: [
                          BoxShadow(color: colors.palette.shadow, blurRadius: 40, offset: const Offset(0, 18)),
                        ],
                      ),
                      child: Semantics(
                        button: true,
                        label: title,
                        child: GestureDetector(
                          onTap: onOpen,
                          child: CoverFlightSource(
                            tag: flightTag,
                            radius: round ? null : Radii.card,
                            cover: SizedBox.square(dimension: 240, child: cover),
                            builder: (context, cover) => cover,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: Gaps.large),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final (:text, :style) = wrapByWords(
                          context,
                          title,
                          TextStyle(fontSize: FontSizes.heading, fontWeight: FontWeight.w800, color: colors.textMain),
                          constraints.maxWidth,
                        );
                        return Text(
                          text,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: style,
                        );
                      },
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          subtitle!,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: FontSizes.body, color: colors.textMuted),
                        ),
                      ),
                    const SizedBox(height: Gaps.large),
                    Material(
                      color: colors.palette.modal,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Radii.card),
                        side: BorderSide(color: colors.glassBorder),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        // A menu, as a screen reader tells it, as the ⋮'s is.
                        child: Semantics(
                          role: ui.SemanticsRole.menu,
                          explicitChildNodes: true,
                          label: title,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: slide?.entries(context, items) ?? items,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The finger of a long press, still down as its preview opens: slid onto one of the menu's entries, which lights up
/// under it, and let go there, it chooses it, as in iOS. Let go without having slid onto one, it chooses nothing
/// ([released]).
class _PressSlide {
  _PressSlide() {
    GestureBinding.instance.pointerRouter.addGlobalRoute(_follow);
  }

  final Completer<(bool chose, _ListAction? action)> _released = Completer();

  /// Completes when the finger lets go: whether it chose an entry, and which.
  Future<(bool, _ListAction?)> get released => _released.future;

  /// The entry under the finger, by its place in the menu.
  final ValueNotifier<int?> _over = ValueNotifier(null);
  List<GlobalKey> _keys = const [];
  List<PopupMenuEntry<_ListAction>> _items = const [];
  Offset? _start;
  bool _moved = false;

  /// How far the finger goes before it is sliding (not just held).
  static const double _slop = 12;

  /// [items], each marked for the finger to find, and lit while it is over it.
  List<Widget> entries(BuildContext context, List<PopupMenuEntry<_ListAction>> items) {
    if (_items.length != items.length) _keys = [for (final _ in items) GlobalKey()];
    _items = items;
    final colors = context.colors;
    return [
      for (final (i, item) in items.indexed)
        ValueListenableBuilder<int?>(
          key: _keys[i],
          valueListenable: _over,
          builder: (context, over, child) =>
              ColoredBox(color: over == i ? colors.accent.withValues(alpha: 0.16) : Colors.transparent, child: child),
          child: item,
        ),
    ];
  }

  void _follow(PointerEvent event) {
    if (_released.isCompleted) return;
    if (event is PointerMoveEvent) {
      final start = _start ??= event.position;
      if (!_moved && (event.position - start).distance < _slop) return;
      _moved = true;
      final over = _entryAt(event.position);
      if (over != _over.value && over != null) unawaited(HapticFeedback.selectionClick());
      _over.value = over;
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_follow);
      final over = event is PointerUpEvent ? _over.value : null;
      _over.value = null;
      _released.complete(switch (over == null ? null : _items[over]) {
        PopupMenuItem<_ListAction>(enabled: true, :final value) => (true, value),
        _ => (false, null),
      });
    }
  }

  /// The enabled entry at [position] on the screen, if any.
  int? _entryAt(Offset position) {
    for (final (i, key) in _keys.indexed) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      if ((box.localToGlobal(Offset.zero) & box.size).contains(position)) {
        return switch (_items[i]) {
          PopupMenuItem<_ListAction>(enabled: true) => i,
          _ => null,
        };
      }
    }
    return null;
  }
}

/// Albums as a sliver: on a phone a list of rows (the cover, the title, the artist and the release year), on a wide screen a grid
/// of tiles.
class AlbumsSliver extends StatelessWidget {
  const AlbumsSliver({
    super.key,
    required this.albums,
    required this.onOpen,
    required this.onPlay,
    this.withArtist = true,
  });

  final List<Album> albums;
  final void Function(Album album) onOpen;
  final void Function(Album album) onPlay;

  /// Whether the albums' menus lead to their artist: not on that artist's page.
  final bool withArtist;

  @override
  Widget build(BuildContext context) {
    if (!PhoneChrome.isPhone(context)) {
      return TileGridSliver(
        itemCount: albums.length,
        itemBuilder: (context, index) => AlbumCard(
          album: albums[index],
          onOpen: () => onOpen(albums[index]),
          onPlay: () => onPlay(albums[index]),
          withArtist: withArtist,
        ),
      );
    }
    return _rows(albums.length, (index) {
      final album = albums[index];
      final menu = ListMenu.album(album, onPlay: () => onPlay(album), withArtist: withArtist);
      return _ListRow(
        onTap: () => onOpen(album),
        onLongPress: () => menu.preview(context, onOpen: () => onOpen(album)),
        flightTag: 'album:${album.id}',
        picture: CoverImage(
          path: album.coverArtPath,
          size: _ListRow.pictureSize,
          radius: Radii.small,
          placeholderIcon: Icons.album,
        ),
        title: album.title,
        subtitle: [album.artist, if (album.releaseYear != null) '${album.releaseYear}'].join('  •  '),
        badge: QualityTag(
          tier: album.quality.tier,
          spec: album.quality.compactSpec,
          fontSize: FontSizes.tag,
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        ),
        trailing: menu.button(context),
      );
    });
  }
}

/// Artists as a sliver: on a phone a list of rows (the round picture, the name, the albums and tracks), on a wide
/// screen a grid of tiles.
class ArtistsSliver extends StatelessWidget {
  const ArtistsSliver({super.key, required this.artists, required this.onOpen, required this.onPlay});

  final List<Artist> artists;
  final void Function(Artist artist) onOpen;
  final void Function(Artist artist) onPlay;

  @override
  Widget build(BuildContext context) {
    if (!PhoneChrome.isPhone(context)) {
      return TileGridSliver(
        kind: TileKind.twoLines,
        itemCount: artists.length,
        itemBuilder: (context, index) => ArtistCard(
          artist: artists[index],
          onOpen: () => onOpen(artists[index]),
          onPlay: () => onPlay(artists[index]),
        ),
      );
    }
    return _rows(artists.length, (index) {
      final artist = artists[index];
      final menu = ListMenu.artist(artist, onPlay: () => onPlay(artist));
      return _ListRow(
        onTap: () => onOpen(artist),
        onLongPress: () => menu.preview(context, onOpen: () => onOpen(artist)),
        flightTag: 'artist:${artist.id}',
        circle: true,
        picture: CoverImage(
          path: artist.picturePath,
          size: _ListRow.pictureSize,
          circle: true,
          placeholderIcon: Icons.person,
        ),
        title: artist.name,
        subtitle: artistCounts(context, artist),
        trailing: menu.button(context),
      );
    });
  }
}

/// Playlists as a sliver: on a phone a list of rows (matching album cover size), on a wide screen a grid of tiles.
class PlaylistsSliver extends StatelessWidget {
  const PlaylistsSliver({
    super.key,
    required this.playlists,
    required this.tracksOf,
    required this.onOpen,
    required this.onPlay,
  });

  final List<Playlist> playlists;
  final List<Track> Function(Playlist playlist) tracksOf;
  final void Function(Playlist playlist) onOpen;
  final void Function(Playlist playlist) onPlay;

  @override
  Widget build(BuildContext context) {
    if (!PhoneChrome.isPhone(context)) {
      return TileGridSliver(
        kind: TileKind.twoLines,
        itemCount: playlists.length,
        itemBuilder: (context, index) {
          final playlist = playlists[index];
          final tracks = tracksOf(playlist);
          return PlaylistCard(
            playlist: playlist,
            covers: playlistCovers(tracks),
            menu: ListMenu.playlist(playlist, tracks, onPlay: () => onPlay(playlist)),
            onOpen: () => onOpen(playlist),
            onPlay: () => onPlay(playlist),
          );
        },
      );
    }
    return _rows(playlists.length, (index) {
      final playlist = playlists[index];
      final tracks = tracksOf(playlist);
      final covers = playlistCovers(tracks);
      final menu = ListMenu.playlist(playlist, tracks, onPlay: () => onPlay(playlist));
      return _ListRow(
        onTap: () => onOpen(playlist),
        onLongPress: () => menu.preview(context, onOpen: () => onOpen(playlist)),
        flightTag: 'playlist:${playlist.id}',
        picture: PlaylistCover(covers: covers, radius: Radii.small),
        title: playlist.name,
        subtitle: context.trf('TrackCount', [playlist.trackCount]),
        trailing: menu.button(context),
      );
    });
  }
}

/// A phone's list of [count] rows, all as tall as the first: that follows the user's font size, and the list still
/// knows where every row is without building it.
Widget _rows(int count, Widget Function(int index) row) => count == 0
    ? const SliverToBoxAdapter()
    : SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        sliver: SliverPrototypeExtentList.builder(
          prototypeItem: NoCoverFlights(child: row(0)),
          itemCount: count,
          itemBuilder: (context, index) => row(index),
        ),
      );

/// A phone's list row, as large as the music apps' lists: the picture, the title and below it the [subtitle]; a tap
/// opens what it shows.
class _ListRow extends StatelessWidget {
  const _ListRow({
    required this.onTap,
    this.onLongPress,
    this.flightTag,
    this.circle = false,
    required this.picture,
    required this.title,
    required this.subtitle,
    this.badge,
    this.trailing,
  });

  static const double pictureSize = 60;

  final VoidCallback onTap;

  /// A long press: the preview ([ListMenu.preview]).
  final VoidCallback? onLongPress;

  /// What the picture shows, for it to fly to the page the row opens ([CoverFlightSource]).
  final String? flightTag;

  /// The picture is round (an artist's).
  final bool circle;
  final Widget picture;
  final String title;
  final String subtitle;
  final Widget? badge;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tag = flightTag;
    return tag == null
        ? _build(context, picture)
        : CoverFlightSource(tag: tag, radius: circle ? null : Radii.small, cover: picture, builder: _build);
  }

  Widget _build(BuildContext context, Widget picture) {
    final colors = context.colors;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(Radii.medium),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              SizedBox.square(
                dimension: pictureSize,
                child: badge == null
                    ? picture
                    : Stack(
                        children: [
                          Positioned.fill(child: picture),
                          Positioned(
                            left: 4,
                            right: 4,
                            bottom: 4,
                            child: Align(
                              alignment: Alignment.bottomLeft,
                              heightFactor: 1,
                              child: FittedBox(fit: BoxFit.scaleDown, child: badge!),
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: Gaps.medium),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A phone list's row text, the same in every list (the tracks', the queue's).
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: FontSizes.large, fontWeight: FontWeight.w600, color: colors.textMain),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: FontSizes.body, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }
}

/// A playlist's cover: a 2x2 collage of its albums, one cover, or an icon.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover({super.key, required this.covers, this.radius = Radii.small});

  final List<String> covers;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (covers.isEmpty) {
      return CoverImage(path: null, radius: radius, placeholderIcon: Icons.queue_music);
    }
    if (covers.toSet().length == 1) {
      return CoverImage(path: covers.first, radius: radius, placeholderIcon: Icons.queue_music);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: GridView.count(
        crossAxisCount: 2,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [for (final c in covers.take(4)) CoverImage(path: c, radius: 0, decodeWidth: 256)],
      ),
    );
  }
}

/// A playlist: its cover collage, name, track count and a play button. No quality tag: a playlist's tracks are too mixed
/// for one to say much; each track has its own.
class PlaylistCard extends StatelessWidget {
  const PlaylistCard({
    super.key,
    required this.playlist,
    required this.covers,
    required this.menu,
    required this.onOpen,
    required this.onPlay,
  });

  final Playlist playlist;
  final List<String> covers;
  final ListMenu menu;
  final VoidCallback onOpen;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return _DesktopTile(
      accent: colors.accent,
      onTap: onOpen,
      onSecondaryTap: (position) => menu.showAt(context, position),
      onLongPress: () => menu.preview(context, onOpen: onOpen),
      flightTag: 'playlist:${playlist.id}',
      menu: menu.coverButton(context),
      cover: PlaylistCover(covers: covers, radius: Radii.medium),
      lines: [
        _line(playlist.name, FontSizes.name, FontWeight.w700, colors.textMain),
        _line(context.trf('TrackCount', [playlist.trackCount]), FontSizes.small, FontWeight.w500, colors.textMuted),
      ],
      play: TilePlayButton(
        color: colors.accent,
        onPressed: playlist.trackCount > 0 ? onPlay : null,
        tracks: menu.tracks,
      ),
    );
  }
}

Widget _line(String text, double size, FontWeight weight, Color color, {bool center = false}) => Text(
  text,
  maxLines: 1,
  overflow: TextOverflow.ellipsis,
  textAlign: center ? TextAlign.center : TextAlign.start,
  style: TextStyle(fontSize: size, fontWeight: weight, color: color, letterSpacing: size >= 14 ? -0.1 : 0),
);

/// A wide screen's tile: a square cover with a soft shadow and the caption lines under it. Under the mouse, or while
/// the remote's focus is on it or its play button, the tile lifts, its background lights up, the cover's shadow takes
/// the [accent] and the play button rises onto the cover, its ⋮ with it. On a touch screen both are always there.
class _DesktopTile extends StatefulWidget {
  const _DesktopTile({
    required this.accent,
    required this.onTap,
    this.onSecondaryTap,
    this.onLongPress,
    this.flightTag,
    required this.cover,
    required this.lines,
    required this.play,
    required this.menu,
    this.badge,
    this.circle = false,
  });

  /// The space around the cover, inside the tile.
  static const double padding = 10;

  /// The space between the cover and the caption.
  static const double captionGap = 12;

  final Color accent;
  final VoidCallback onTap;
  final void Function(Offset position)? onSecondaryTap;

  /// A long press (a touch screen's): the preview ([ListMenu.preview]).
  final VoidCallback? onLongPress;

  /// What the cover shows, for it to fly to the page the tile opens ([CoverFlightSource]).
  final String? flightTag;
  final Widget cover;
  final List<Widget> lines;
  final Widget play;

  /// The tile's ⋮, on the cover's top corner; it comes with the play button.
  final Widget menu;
  final Widget? badge;
  final bool circle;

  @override
  State<_DesktopTile> createState() => _DesktopTileState();
}

class _DesktopTileState extends State<_DesktopTile> {
  bool _hover = false;
  bool _focus = false;

  /// What the last press was made with: a mouse held down doesn't open the preview, a finger or a pen does.
  ui.PointerDeviceKind? _pressedWith;

  /// The play and menu buttons: a TV remote passes them by, so a tile is one step, and OK opens it.
  static Widget? _offTv(Widget? button) =>
      button != null && AppPlatform.current.isTv ? ExcludeFocus(child: button) : button;

  @override
  Widget build(BuildContext context) {
    final tag = widget.flightTag;
    return tag == null
        ? _build(context, widget.cover)
        : CoverFlightSource(
            tag: tag,
            radius: widget.circle ? null : Radii.medium,
            cover: widget.cover,
            builder: _build,
          );
  }

  Widget _build(BuildContext context, Widget coverImage) {
    final colors = context.colors;
    final active = _hover || _focus;
    final showPlay = active || AppPlatform.current.isMobile;
    const duration = Duration(milliseconds: 240);
    final shape = widget.circle
        ? const BoxDecoration(shape: BoxShape.circle)
        : BoxDecoration(borderRadius: BorderRadius.circular(Radii.medium));
    final cover = AspectRatio(
      aspectRatio: 1,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          AnimatedContainer(
            duration: duration,
            decoration: shape.copyWith(
              boxShadow: [
                BoxShadow(
                  color: active ? widget.accent.withValues(alpha: 0.38) : colors.palette.shadow,
                  blurRadius: active ? 26 : 16,
                  spreadRadius: -6,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: coverImage,
          ),
          if (widget.badge != null)
            // Beside the play button, while it is there, the tag shrinks rather than slide under it.
            Positioned(
              left: 8,
              right: showPlay ? 8 + 44 + 8 : 8,
              bottom: 8,
              child: Align(
                alignment: Alignment.bottomLeft,
                heightFactor: 1,
                child: FittedBox(fit: BoxFit.scaleDown, child: widget.badge!),
              ),
            ),
          Positioned(
            top: widget.circle ? 0 : 8,
            right: widget.circle ? 0 : 8,
            child: AnimatedOpacity(opacity: showPlay ? 1 : 0, duration: duration, child: _offTv(widget.menu)),
          ),
          Positioned(
            right: widget.circle ? 4 : 8,
            bottom: widget.circle ? 4 : 8,
            child: AnimatedSlide(
              offset: showPlay ? Offset.zero : const Offset(0, 0.35),
              duration: duration,
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(opacity: showPlay ? 1 : 0, duration: duration, child: _offTv(widget.play)),
            ),
          ),
        ],
      ),
    );
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) => setState(() => _focus = focused),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: Listener(
          onPointerDown: (event) => _pressedWith = event.kind,
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(0, active ? -4 : 0, 0),
            child: TvFocusOutline(
              radius: Radii.card,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  focusColor: TvFocusOutline.wash(context),
                  borderRadius: BorderRadius.circular(Radii.card),
                  hoverColor: Colors.transparent,
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  onTap: widget.onTap,
                  onLongPress: switch (widget.onLongPress) {
                    final onLongPress? => () {
                      if (_pressedWith == ui.PointerDeviceKind.touch || _pressedWith == ui.PointerDeviceKind.stylus) {
                        onLongPress();
                      }
                    },
                    null => null,
                  },
                  onSecondaryTapUp: widget.onSecondaryTap != null
                      ? (d) => widget.onSecondaryTap!(d.globalPosition)
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.all(_DesktopTile.padding),
                    child: Column(
                      crossAxisAlignment: widget.circle ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                      children: [
                        cover,
                        const SizedBox(height: _DesktopTile.captionGap),
                        for (var i = 0; i < widget.lines.length; i++) ...[
                          if (i > 0) const SizedBox(height: 2),
                          SizedBox(width: double.infinity, child: widget.lines[i]),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Which kind of tile a [TileGridSliver] holds; it decides the tile's height.
enum TileKind {
  /// Albums: three lines of caption.
  album,

  /// Artists and playlists: two lines.
  twoLines,
}

/// Tiles as a sliver, for a wide screen (a phone lists rows): as many columns as fit of at least the tile size (176
/// px, larger or smaller after a pinch: `MainViewModel.tileSize`), stretched to fill the row.
class TileGridSliver extends StatelessWidget {
  const TileGridSliver({super.key, required this.itemCount, required this.itemBuilder, this.kind = TileKind.album});

  static const double _gap = 14;

  /// The space at the grid's sides; a tile's cover is [tileInset] further in.
  static const double padding = 20;

  /// How far a tile's cover is in from the tile's edge.
  static const double tileInset = _DesktopTile.padding;

  final int itemCount;
  final Widget Function(BuildContext context, int index) itemBuilder;
  final TileKind kind;

  /// The height of one line of text at [size] in the font the app uses, at the user's font size.
  static double _lineHeight(BuildContext context, double size, FontWeight weight) {
    final painter = TextPainter(
      text: TextSpan(
        text: 'Ág',
        style: DefaultTextStyle.of(context).style.copyWith(fontSize: size, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }

  /// How the grid lays [kind]'s tiles out across [width] (the scroll view's), at the tile size the user set: how many
  /// to a row, how wide each, and how tall.
  static ({int columns, double tileWidth, double extent}) layoutIn(BuildContext context, double width, TileKind kind) =>
      _layout(width - 2 * padding, context.vm.tileSize.value, _captionHeight(context, kind));

  /// The height of a [kind]'s tile [tileWidth] wide.
  static double extentOf(BuildContext context, double tileWidth, TileKind kind) =>
      tileWidth + _DesktopTile.captionGap + _captionHeight(context, kind) + 2;

  /// The caption's lines under a [kind]'s cover, at the user's font size.
  static double _captionHeight(BuildContext context, TileKind kind) {
    final title = _lineHeight(context, FontSizes.name, FontWeight.w700);
    final second = _lineHeight(context, FontSizes.small, FontWeight.w500);
    return kind == TileKind.album
        ? title + second + _lineHeight(context, FontSizes.caption, FontWeight.w500) + 4
        : title + second + 2;
  }

  static ({int columns, double tileWidth, double extent}) _layout(double available, double minTileWidth, double lines) {
    final columns = ((available + _gap) / (minTileWidth + _gap)).floor().clamp(1, 1000);
    final tileWidth = (available - _gap * (columns - 1)) / columns;
    // The square cover, then the caption.
    return (
      columns: columns,
      tileWidth: tileWidth,
      extent: 2 * tileInset + (tileWidth - 2 * tileInset) + _DesktopTile.captionGap + lines + 2,
    );
  }

  @override
  Widget build(BuildContext context) {
    final lines = _captionHeight(context, kind);
    return ValueListenableBuilder<double>(
      valueListenable: context.vm.tileSize,
      builder: (context, minTileWidth, _) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(padding, 4, padding, 4),
        sliver: SliverGrid(
          gridDelegate: _TileGridDelegate(minTileWidth: minTileWidth, lines: lines),
          delegate: SliverChildBuilderDelegate(itemBuilder, childCount: itemCount),
        ),
      ),
    );
  }
}

/// [TileGridSliver]'s rows and columns, worked out when the grid is laid out, from the width it has then: a width that
/// changes by the frame (the sidebar sliding in, the window resized) lays the tiles out again, but doesn't build them.
class _TileGridDelegate extends SliverGridDelegate {
  const _TileGridDelegate({required this.minTileWidth, required this.lines});

  final double minTileWidth;
  final double lines;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final (:columns, :tileWidth, :extent) = TileGridSliver._layout(constraints.crossAxisExtent, minTileWidth, lines);
    return SliverGridRegularTileLayout(
      crossAxisCount: columns,
      mainAxisStride: extent + TileGridSliver._gap,
      crossAxisStride: tileWidth + TileGridSliver._gap,
      childMainAxisExtent: extent,
      childCrossAxisExtent: tileWidth,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(_TileGridDelegate oldDelegate) =>
      oldDelegate.minTileWidth != minTileWidth || oldDelegate.lines != lines;
}

/// One line of album or artist tiles under a [title], at the end of an album's or an artist's page (More by, Similar
/// albums, Related artists): on a wide screen as many as fit, the size of the grid's tiles; on a phone a line that
/// scrolls sideways, as Spotify's. Nothing when there are none.
class TileShelf extends StatelessWidget {
  const TileShelf({super.key, required this.title, required this.kind, required this.count, required this.tile});

  final String title;
  final TileKind kind;
  final int count;
  final Widget Function(BuildContext context, int index) tile;

  /// The width of a phone's tiles: two and a bit fit, so the line looks like it goes on.
  static const double phoneTileWidth = 150;

  @override
  Widget build(BuildContext context) {
    if (count == 0) return const SliverToBoxAdapter();
    final phone = PhoneChrome.isPhone(context);
    final edge = phone ? PhoneChrome.edge - TileGridSliver.tileInset : TileGridSliver.padding;
    final Widget line;
    if (phone) {
      final extent = TileGridSliver.extentOf(context, phoneTileWidth, kind);
      line = SizedBox(
        height: extent,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: edge),
          itemCount: count,
          separatorBuilder: (_, _) => const SizedBox(width: Gaps.tiny),
          itemBuilder: (context, index) => SizedBox(width: phoneTileWidth, child: tile(context, index)),
        ),
      );
    } else {
      line = LayoutBuilder(
        builder: (context, constraints) {
          final layout = TileGridSliver.layoutIn(context, constraints.maxWidth, kind);
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: edge),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TileRow(
                tileWidth: layout.tileWidth,
                extent: layout.extent,
                children: [for (var i = 0; i < count && i < layout.columns; i++) tile(context, i)],
              ),
            ),
          );
        },
      );
    }
    return SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: phone ? PhoneChrome.edge : 26),
            child: SectionLabel(title, padding: const EdgeInsets.fromLTRB(4, 24, 4, 6)),
          ),
          line,
        ],
      ),
    );
  }
}

/// A few tiles in a row, as [TileGridSliver] lays them out (the same size, gap and caption), where they go beside
/// something else rather than in a grid of their own: the search's artists or albums under its best match.
class TileRow extends StatelessWidget {
  const TileRow({super.key, required this.tileWidth, required this.extent, required this.children});

  final double tileWidth;
  final double extent;
  final List<Widget> children;

  /// How many tiles [tileWidth] wide fit in [width].
  static int fitting(double width, double tileWidth) =>
      ((width + TileGridSliver._gap) / (tileWidth + TileGridSliver._gap)).floor();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, child) in children.indexed) ...[
          if (i > 0) const SizedBox(width: TileGridSliver._gap),
          SizedBox(width: tileWidth, height: extent, child: child),
        ],
      ],
    ),
  );
}

/// The round play button of a tile: filled with a gradient of [color], over a glow of it. While the queue is [tracks]
/// (the tile's album, artist, playlist or track), it pauses and resumes it instead, as a list's Play does.
class TilePlayButton extends StatelessWidget {
  const TilePlayButton({
    super.key,
    required this.color,
    required this.onPressed,
    this.tracks = const [],
    this.size = 44,
  });

  final Color color;
  final VoidCallback? onPressed;
  final List<Track> tracks;
  final double size;

  @override
  Widget build(BuildContext context) {
    final player = context.vm.player;
    return ListenableBuilder(listenable: player.nowPlaying, builder: (context, _) => _build(context, player));
  }

  Widget _build(BuildContext context, PlayerViewModel player) {
    final colors = context.colors;
    final current = onPressed != null && player.isQueueOf(tracks);
    final playing = current && player.isPlaying;
    final onTap = current ? player.togglePlayPause : onPressed;
    final enabled = onTap != null;
    return Tooltip(
      message: context.tr(playing ? 'Pause' : 'Play'),
      child: PopEffect(
        enabled: enabled,
        press: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: enabled ? null : colors.palette.modal,
            gradient: enabled
                ? LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [colors.palette.hoverOf(color), color],
                  )
                : null,
            boxShadow: [
              BoxShadow(
                color: enabled ? color.withValues(alpha: 0.5) : colors.palette.shadow,
                blurRadius: 16,
                spreadRadius: -2,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox.square(
                dimension: size,
                child: Center(
                  child: PlayPauseIcon(
                    playing: playing,
                    size: size * 0.58,
                    color: enabled ? colors.onAccent : colors.textMuted,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
