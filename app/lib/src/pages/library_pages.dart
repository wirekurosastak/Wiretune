// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../theme/app_theme.dart';
import '../view_models/app_section.dart';
import '../view_models/library_view_models.dart';
import '../widgets/badges.dart';
import '../widgets/buttons.dart';
import '../widgets/cards.dart';
import '../widgets/cover_image.dart';
import '../widgets/detail_header.dart';
import '../widgets/dialogs.dart';
import '../widgets/downloads.dart';
import '../widgets/fast_scroller.dart';
import '../widgets/links.dart';
import '../widgets/page_parts.dart';
import '../widgets/sort_buttons.dart';
import '../widgets/tab_page_list.dart';
import '../widgets/title_bars.dart';
import '../widgets/track_list.dart';

/// What an empty library says, with the two ways to fill it: a server, or a folder of this computer. While a scan or a
/// download from the server is filling it, it says that instead, and in offline mode that nothing is downloaded.
class EmptyLibrary extends StatelessWidget {
  const EmptyLibrary({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    return ListenableBuilder(
      listenable: vm,
      builder: (context, _) {
        if (vm.library.isScanning || vm.session.state == ServerConnectionState.connecting) {
          return EmptyState(
            icon: Icons.sync_rounded,
            title: vm.library.isScanning
                ? context.tr('FooterScanning')
                : vm.session.statusMessage ?? context.tr('SessionConnecting'),
          );
        }
        if (vm.session.isOfflineMode) {
          return EmptyState(
            icon: Icons.cloud_off_rounded,
            title: context.tr('OfflineModeEmptyTitle'),
            hint: context.tr('OfflineModeEmptyHint'),
            actions: [
              OutlinedButton.icon(
                onPressed: () => vm.navigateTo(AppSection.settings),
                icon: Icon(Icons.settings_outlined, size: 18, color: colors.accent),
                label: Text(context.tr('NavSettings')),
              ),
            ],
          );
        }
        return EmptyState(
          icon: Icons.library_music_outlined,
          title: context.tr('EmptyLibraryTitle'),
          hint: context.tr(vm.capabilities.supportsLocalFolder ? 'EmptyLibraryHint' : 'EmptyLibraryHintServer'),
          actions: [
            PressShrink(
              child: FilledButton.icon(
                onPressed: vm.showLoginScreen,
                icon: const Icon(Icons.dns_outlined, size: 18),
                label: Text(context.tr('ConnectToServer')),
              ),
            ),
            if (vm.capabilities.supportsLocalFolder)
              OutlinedButton.icon(
                onPressed: () => vm.navigateTo(AppSection.settings),
                icon: Icon(Icons.folder_open_outlined, size: 18, color: colors.accent),
                label: Text(context.tr('LocalFolder')),
              ),
          ],
        );
      },
    );
  }
}

class TracksPage extends StatelessWidget {
  const TracksPage({super.key});

  @override
  Widget build(BuildContext context) {
    final page = context.vm.tracks;
    return ListenableBuilder(
      listenable: page,
      builder: (context, _) {
        if (page.isEmpty) return const EmptyLibrary();
        return TabPageList(
          title: context.tr('NavTracks'),
          storageKey: 'tracks',
          scrollLabel: (fraction) => _trackScrollLabel(page.tracks, page.sortField, fraction),
          header: PageHeader(
            title: context.tr('NavTracks'),
            subtitle: '${context.trf('TrackCount', [page.tracks.length])}  •  ${page.totalDuration}',
            actions: [
              // A wide table sorts by its headers; a phone's pill holds the genre too.
              if (PhoneChrome.isPhone(context))
                TrackSortButtons(page, genre: (genres: page.genres, selected: page.genre, onSelected: page.setGenre))
              else if (page.genres.isNotEmpty)
                GenreFilter(genres: page.genres, selected: page.genre, onSelected: page.setGenre),
              PlayShuffleButtons(tracks: page.tracks, onPlay: page.playAll),
            ],
          ),
          columnHeaders: TrackColumnHeaders(sorting: page),
          slivers: [
            TrackSliver(
              tracks: page.tracks,
              sorting: page,
              columnHeaders: false,
              playingFrom: page.playingFrom,
              playingSource: page.section,
            ),
            const PageEndSpace(),
          ],
        );
      },
    );
  }
}

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final favorites = context.vm.favorites;
    final phone = PhoneChrome.isPhone(context);
    return ListenableBuilder(
      listenable: favorites,
      builder: (context, _) {
        if (favorites.isEmpty) {
          return EmptyState(
            icon: Icons.favorite_border,
            title: context.tr('EmptyFavoritesTitle'),
            hint: context.tr('EmptyFavoritesHint'),
          );
        }
        final menu = ListMenu.favorites(favorites.tracks, name: context.tr('NavFavorites'), onPlay: favorites.playAll);
        return TabPageList(
          title: context.tr('NavFavorites'),
          storageKey: 'favorites',
          scrollLabel: (fraction) => _trackScrollLabel(favorites.tracks, favorites.sortField, fraction),
          header: PageHeader(
            title: context.tr('NavFavorites'),
            subtitle: '${context.trf('TrackCount', [favorites.tracks.length])}  •  ${favorites.totalDuration}',
            actions: [
              // A wide table sorts by its headers; a phone's pill holds the genre too.
              if (phone)
                TrackSortButtons(
                  favorites,
                  genre: (genres: favorites.genres, selected: favorites.genre, onSelected: favorites.setGenre),
                )
              else if (favorites.genres.isNotEmpty)
                GenreFilter(genres: favorites.genres, selected: favorites.genre, onSelected: favorites.setGenre),
              PlayShuffleButtons(
                tracks: favorites.tracks,
                onPlay: favorites.playAll,
                // A list's buttons, on a wide screen; a phone's line has no room for them beside the sort. No Add to
                // playlist on either: the favourites are a list of their own already.
                playNext: phone ? null : menu.playNextButton(),
                addToQueue: phone ? null : menu.addToQueueButton(),
                // A phone's ⋮ in the download's place: Play next, Add to queue and the download, beside the sort.
                download: phone
                    ? menu.queueAndDownloadButton()
                    : DownloadListButton.forTracks(
                        favorites.tracks,
                        name: context.tr('NavFavorites'),
                        isDownloaded: () => context.vm.downloads.areFavoritesDownloaded,
                        onPressed: context.vm.downloads.toggleFavorites,
                      ),
              ),
            ],
          ),
          columnHeaders: TrackColumnHeaders(sorting: favorites),
          slivers: [
            TrackSliver(
              tracks: favorites.tracks,
              sorting: favorites,
              columnHeaders: false,
              playingFrom: favorites.playingFrom,
              playingSource: favorites.section,
            ),
            const PageEndSpace(),
          ],
        );
      },
    );
  }
}

// ── Albums ──────────────────────────────────────────────────────────────────────────────────────────

class AlbumsPage extends StatelessWidget {
  const AlbumsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final albums = context.vm.albums;
    return ListenableBuilder(
      listenable: albums,
      builder: (context, _) {
        final selected = albums.selectedAlbum;
        if (selected != null) return AlbumDetail(album: selected);
        if (albums.displayedAlbums.isEmpty) {
          return const EmptyLibrary(); // nothing to list means nothing in the library
        }
        return TabPageList(
          title: context.tr('NavAlbums'),
          storageKey: 'albums',
          scrollLabel: (fraction) => _scrollLabel(albums.displayedAlbums, fraction, switch (albums.sortField) {
            AlbumSortField.title => (Album album) => scrollLetter(album.title),
            AlbumSortField.artist => (Album album) => scrollLetter(album.artist),
            AlbumSortField.released => (Album album) => album.releaseYear?.toString(),
            _ => null,
          }),
          header: PageHeader(
            title: context.tr('NavAlbums'),
            subtitle: context.trf('AlbumCount', [albums.displayedAlbums.length]),
            actions: [
              SortButtons(
                genre: (genres: albums.genres, selected: albums.genre, onSelected: albums.setGenre),
                buttons: [
                  for (final field in AlbumSortField.values)
                    (albums.sortLabel(field), albums.sortField == field, () => albums.setSortField(field)),
                ],
              ),
              // A phone's sort pill holds the genre.
              if (albums.genres.isNotEmpty && !PhoneChrome.isPhone(context))
                GenreFilter(genres: albums.genres, selected: albums.genre, onSelected: albums.setGenre),
            ],
          ),
          slivers: [
            AlbumsSliver(albums: albums.displayedAlbums, onOpen: albums.openAlbum, onPlay: albums.playAlbum),
            const PageEndSpace(),
          ],
        );
      },
    );
  }
}

class AlbumDetail extends StatelessWidget {
  const AlbumDetail({super.key, required this.album});

  final Album album;

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final albums = vm.albums;
    final colors = context.colors;
    final menu = ListMenu.album(album, onPlay: albums.playAlbum);
    return PinnedTitleBar(
      title: album.title,
      onBack: albums.closeAlbumDetail,
      backText: albums.backText,
      menu: menu.topBarButton(),
      child: CustomScrollView(
        key: PageStorageKey('album-${album.id}-${albums.pageVisit}'),
        slivers: [
          PinnedTitleBar.room,
          SliverToBoxAdapter(
            child: DetailHeader(
              back: BackLink(text: albums.backText, onPressed: albums.closeAlbumDetail),
              artwork: CoverImage(
                path: album.coverArtPath,
                radius: Radii.card,
                decodeWidth: 640,
                placeholderIcon: Icons.album,
              ),
              artworkFlight: 'album:${album.id}',
              artworkBadge: QualityTag(tier: album.quality.tier, spec: album.quality.spec, fontSize: FontSizes.caption),
              tags: [TagBadge(context.tr('ColAlbum'), color: colors.accent)],
              title: album.title,
              details: [
                ArtistLinks(
                  album.artistNames,
                  onOpen: vm.openArtistByName,
                  style: TextStyle(fontSize: FontSizes.name, fontWeight: FontWeight.w800, color: colors.accent),
                ),
              ],
              secondaryDetails: [
                if (album.releaseYear != null) DetailText('${album.releaseYear}'),
                DetailText(context.trf('TrackCount', [album.trackCount])),
                DetailText(album.formattedTotalDuration),
              ],
              actions: [
                PlayShuffleButtons(
                  tracks: album.tracks,
                  onPlay: () => albums.playAlbum(),
                  playNext: menu.playNextButton(),
                  addToQueue: menu.addToQueueButton(),
                  addToPlaylist: menu.addToPlaylistButton(),
                  download: DownloadListButton.forTracks(
                    album.tracks,
                    name: album.title,
                    isDownloaded: () => vm.downloads.isAlbumDownloaded(album),
                    onPressed: () => vm.downloads.toggleAlbum(album),
                  ),
                  remove: menu.removeButton(),
                ),
              ],
            ),
          ),
          TrackSliver(
            tracks: album.tracks,
            kind: TrackTableKind.album,
            playingFrom: () => album.title,
            playingSource: album,
          ),
          _AlbumFooter(album: album),
          _albumShelf(context, context.trf('LabelMoreBy', [album.artist]), vm.library.related.moreBy(album)),
          _albumShelf(context, context.tr('LabelSimilarAlbums'), vm.library.related.albumsLike(album)),
          const PageEndSpace(),
        ],
      ),
    );
  }
}

/// A line of [albums] at the end of an album's page, each opening its own page.
Widget _albumShelf(BuildContext context, String title, List<Album> albums) {
  final vm = context.vm;
  return TileShelf(
    title: title,
    kind: TileKind.album,
    count: albums.length,
    tile: (context, index) => AlbumCard(
      album: albums[index],
      onOpen: () => vm.openAlbum(albums[index]),
      onPlay: () => vm.albums.playAlbum(albums[index]),
    ),
  );
}

/// The end of an album's page, as in TIDAL: its label and its ℗ line, in small type, as its tracks give them (a label
/// the server looked up counts; [TrackDetails.releaseLines]); nothing when they give neither. A tap on them lists the
/// label's albums in the library.
class _AlbumFooter extends StatelessWidget {
  const _AlbumFooter({required this.album});

  final Album album;

  @override
  Widget build(BuildContext context) {
    final label = labelOf(album);
    final lines = TrackDetails.releaseLines(
      label: label,
      copyright: album.tracks.map((track) => track.details.copyright).nonNulls.firstOrNull,
      year: album.releaseYear,
    );
    if (lines.isEmpty) return const SliverToBoxAdapter();
    final edge = PhoneChrome.isPhone(context) ? PhoneChrome.edge : 30.0;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final line in lines)
          Text(
            line,
            style: TextStyle(fontSize: FontSizes.small, height: 1.5, color: context.colors.textMuted),
          ),
      ],
    );
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(edge - 6, 14, edge - 6, 0),
      sliver: SliverToBoxAdapter(
        child: Align(
          alignment: Alignment.centerLeft,
          child: label == null
              ? Padding(padding: const EdgeInsets.all(6), child: text)
              : InkWell(
                  borderRadius: BorderRadius.circular(Radii.small),
                  onTap: () => showLabelAlbums(context, label),
                  child: Padding(padding: const EdgeInsets.all(6), child: text),
                ),
        ),
      ),
    );
  }

  /// The label [album]'s tracks name (or the server looked up); null when none does.
  static String? labelOf(Album album) =>
      album.tracks.map((track) => track.details.label?.trim()).where((l) => l != null && l.isNotEmpty).firstOrNull;
}

/// The library's albums on the record label [label], newest first, each leading to its page: a sheet on a phone, a
/// dialog elsewhere.
Future<void> showLabelAlbums(BuildContext context, String label) async {
  final vm = context.vm;
  final albums = vm.library.albums.where((album) => equalsIgnoreCase(_AlbumFooter.labelOf(album), label)).toList()
    ..sort((a, b) => (b.releaseYear ?? 0).compareTo(a.releaseYear ?? 0));
  Widget list(BuildContext context, VoidCallback close) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final album in albums)
        InkWell(
          borderRadius: BorderRadius.circular(Radii.medium),
          onTap: () {
            close();
            vm.openAlbum(album);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                CoverImage(path: album.coverArtPath, size: 48, placeholderIcon: Icons.album),
                const SizedBox(width: Gaps.medium),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        album.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: FontSizes.name,
                          fontWeight: FontWeight.w600,
                          color: context.colors.textMain,
                        ),
                      ),
                      Text(
                        [album.artist, if (album.releaseYear case final year?) '$year'].join(' • '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: FontSizes.small, color: context.colors.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
  final count = context.trf('AlbumCount', [albums.length]);
  if (PhoneChrome.isPhone(context)) {
    await showPhoneSheet<void>(
      context,
      builder: (sheet) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 2),
          child: Text(
            label,
            style: TextStyle(fontSize: FontSizes.title, fontWeight: FontWeight.w800, color: sheet.colors.textMain),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Text(
            count,
            style: TextStyle(fontSize: FontSizes.body, color: sheet.colors.textMuted),
          ),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: list(sheet, () => Navigator.pop(sheet))),
      ],
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialog) => AppDialog(
      title: label,
      subtitle: count,
      content: DialogScroll(maxHeight: 460, child: list(dialog, () => Navigator.pop(dialog))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.tr('Close')))],
    ),
  );
}

// ── Artists ─────────────────────────────────────────────────────────────────────────────────────────

class ArtistsPage extends StatelessWidget {
  const ArtistsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final artists = context.vm.artists;
    return ListenableBuilder(
      listenable: artists,
      builder: (context, _) {
        final selected = artists.selectedArtist;
        if (selected != null) return ArtistDetail(artist: selected);
        if (artists.displayedArtists.isEmpty) {
          return const EmptyLibrary(); // nothing to list means nothing in the library
        }
        return TabPageList(
          title: context.tr('NavArtists'),
          storageKey: 'artists',
          scrollLabel: (fraction) => _scrollLabel(
            artists.displayedArtists,
            fraction,
            artists.sortField == ArtistSortField.name ? (Artist artist) => scrollLetter(artist.name) : null,
          ),
          header: PageHeader(
            title: context.tr('NavArtists'),
            subtitle: context.trf('ArtistCount', [artists.displayedArtists.length]),
            actions: [
              SortButtons(
                genre: (genres: artists.genres, selected: artists.genre, onSelected: artists.setGenre),
                buttons: [
                  for (final field in ArtistSortField.values)
                    (artists.sortLabel(field), artists.sortField == field, () => artists.setSortField(field)),
                ],
              ),
              // A phone's sort pill holds the genre.
              if (artists.genres.isNotEmpty && !PhoneChrome.isPhone(context))
                GenreFilter(genres: artists.genres, selected: artists.genre, onSelected: artists.setGenre),
            ],
          ),
          slivers: [
            ArtistsSliver(artists: artists.displayedArtists, onOpen: artists.openArtist, onPlay: artists.playArtist),
            const PageEndSpace(),
          ],
        );
      },
    );
  }
}

class ArtistDetail extends StatelessWidget {
  const ArtistDetail({super.key, required this.artist});

  final Artist artist;

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final artists = vm.artists;
    final albums = artist.albums; // the newest first, as the library orders them
    final colors = context.colors;
    final narrow = DetailHeader.isNarrow(context);
    final albumTracks = [for (final album in albums) ...album.tracks];
    final menu = ListMenu.artist(artist, onPlay: artists.playArtist);
    return PinnedTitleBar(
      title: artist.name,
      onBack: artists.closeArtistDetail,
      backText: artists.backText,
      menu: menu.topBarButton(),
      child: CustomScrollView(
        key: PageStorageKey('artist-${artist.id}-${artists.pageVisit}'),
        slivers: [
          PinnedTitleBar.room,
          SliverToBoxAdapter(
            child: DetailHeader(
              back: BackLink(text: artists.backText, onPressed: artists.closeArtistDetail),
              artwork: CoverImage(path: artist.picturePath, circle: true, placeholderIcon: Icons.person),
              artworkFlight: 'artist:${artist.id}',
              roundArtwork: true,
              tags: [TagBadge(context.tr('ColArtist'), color: colors.accent)],
              title: artist.name,
              details: [
                DetailText(context.trf('AlbumCount', [artist.albumCount])),
                DetailText(context.trf('TrackCount', [artist.trackCount])),
              ],
              actions: [
                PlayShuffleButtons(
                  tracks: artist.tracks,
                  onPlay: () => artists.playArtist(),
                  playNext: menu.playNextButton(),
                  addToQueue: menu.addToQueueButton(),
                  addToPlaylist: menu.addToPlaylistButton(),
                  // The artist's albums, also the ones that arrive later.
                  download: DownloadListButton.forTracks(
                    albumTracks,
                    name: artist.name,
                    isDownloaded: () => vm.downloads.isArtistDownloaded(artist),
                    onPressed: () => vm.downloads.toggleArtist(artist),
                  ),
                  remove: menu.removeButton(),
                ),
              ],
            ),
          ),
          if (albums.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 26),
                child: SectionLabel(context.tr('LabelAlbums'), padding: const EdgeInsets.fromLTRB(4, 4, 4, 10)),
              ),
            ),
            AlbumsSliver(albums: albums, onOpen: vm.openAlbum, onPlay: vm.albums.playAlbum, withArtist: false),
          ],
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: narrow ? 12 : 26),
              child: SectionLabel(context.tr('LabelAllTracks'), padding: const EdgeInsets.fromLTRB(4, 24, 4, 8)),
            ),
          ),
          TrackSliver(
            tracks: artist.tracks,
            kind: TrackTableKind.artist,
            playingFrom: () => artist.name,
            playingSource: artist,
          ),
          Builder(
            builder: (context) {
              final related = vm.library.related.artistsLike(artist);
              return TileShelf(
                title: context.tr('LabelRelatedArtists'),
                kind: TileKind.twoLines,
                count: related.length,
                tile: (context, index) => ArtistCard(
                  artist: related[index],
                  onOpen: () => vm.openArtist(related[index]),
                  onPlay: () => vm.artists.playArtist(related[index]),
                ),
              );
            },
          ),
          const PageEndSpace(),
        ],
      ),
    );
  }
}

/// What a list's thumb says at [fraction] of the way down [items] ([FastScroller]): [labelOf] the item there; nothing
/// for an order without one.
String? _scrollLabel<T>(List<T> items, double fraction, String? Function(T item)? labelOf) {
  if (items.isEmpty || labelOf == null) return null;
  return labelOf(items[(fraction * (items.length - 1)).round()]);
}

/// [_scrollLabel] for tracks in the order of [field]: a name's first letter, or the year.
String? _trackScrollLabel(List<Track> tracks, TrackSortField field, double fraction) =>
    _scrollLabel(tracks, fraction, switch (field) {
      TrackSortField.title => (Track track) => scrollLetter(track.title),
      TrackSortField.artist => (Track track) => scrollLetter(track.artist),
      TrackSortField.album => (Track track) => scrollLetter(track.album),
      TrackSortField.released => (Track track) => track.releaseYear?.toString(),
      _ => null,
    });
