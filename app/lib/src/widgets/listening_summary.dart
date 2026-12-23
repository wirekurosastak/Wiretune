// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../theme/app_theme.dart';
import 'buttons.dart';
import 'cover_image.dart';
import 'dialogs.dart';
import 'page_parts.dart';
import 'tv_focus.dart';

/// The card at the top of Playlists that opens the listening summary; and opens it again when Back returns from a page
/// opened in it ([MainViewModel.wantsListeningSummary]).
class ListeningSummaryCard extends StatelessWidget {
  const ListeningSummaryCard({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    if (vm.wantsListeningSummary) {
      vm.wantsListeningSummary = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) showListeningSummary(context);
      });
    }
    final colors = context.colors;
    final phone = PhoneChrome.isPhone(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(phone ? PhoneChrome.edge : 20, 4, phone ? PhoneChrome.edge : 20, 12),
      child: TvFocusOutline(
        radius: Radii.card,
        child: Material(
          color: colors.surface1,
          // The hairline edge the sort and filter pills have.
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Radii.card),
            side: BorderSide(color: colors.glassBorder),
          ),
          child: InkWell(
            focusColor: TvFocusOutline.wash(context),
            borderRadius: BorderRadius.circular(Radii.card),
            onTap: () => showListeningSummary(context),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.insights_rounded, color: colors.accent, size: 28),
                  const SizedBox(width: Gaps.medium),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('ListeningSummary'),
                          style: TextStyle(
                            fontSize: FontSizes.large,
                            fontWeight: FontWeight.w700,
                            color: colors.textMain,
                          ),
                        ),
                        Text(
                          context.tr('ListeningSummaryHint'),
                          style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: colors.textMuted),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the listening summary: a sheet on a phone, a dialog elsewhere.
Future<void> showListeningSummary(BuildContext context) async {
  if (PhoneChrome.isPhone(context)) {
    await showPhoneSheet<void>(
      context,
      builder: (sheet) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          // A route of its own, outside the phone layout: marked a phone's again, for its title and full-width choices.
          child: PhoneChrome(child: ListeningSummaryView(close: () => Navigator.pop(sheet))),
        ),
      ],
    );
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (dialog) => AppDialog(
      title: dialog.tr('ListeningSummary'),
      maxWidth: 560,
      content: DialogScroll(maxHeight: 560, child: ListeningSummaryView(close: () => Navigator.pop(dialog))),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.tr('Close')))],
    ),
  );
}

/// What the account (or this device, without one) listened to most: this month or this year, from the server's play
/// log (or from the play counts, when the account was made within that time), or all time, from the play counts.
/// Nothing hidden counts. A tap on an artist, an album or a track opens or plays it.
class ListeningSummaryView extends StatefulWidget {
  const ListeningSummaryView({super.key, required this.close});

  /// Closes the sheet or the dialog the view is in, before what it opens.
  final VoidCallback close;

  @override
  State<ListeningSummaryView> createState() => _ListeningSummaryViewState();
}

/// The time a listening summary covers: this month or this year (from the server's play log), or all time.
enum _Period { month, year, allTime }

class _ListeningSummaryViewState extends State<ListeningSummaryView> {
  /// A month or a year needs the server's play log; without a server, all time is what there is.
  late _Period _period = _lastPeriod ?? (context.vm.session.isLoggedIn ? _Period.year : _Period.allTime);

  /// The time chosen last, which the summary shows again while the app runs.
  static _Period? _lastPeriod;
  late Future<({ListeningSummary summary, DateTime? since})> _summary = _load();

  Future<({ListeningSummary summary, DateTime? since})> _load() async {
    final vm = context.vm;
    final library = vm.library;
    final now = DateTime.now();
    final start = switch (_period) {
      _Period.month => DateTime(now.year, now.month),
      _Period.year => DateTime(now.year),
      _Period.allTime => null,
    };
    // An account made within the time has played nothing before it: its counts are the time's, complete, also the plays
    // from before the log began (as for every account while Wiretune was younger than a year).
    final made = vm.session.currentUser?.createdAt;
    if (start == null || (made != null && !made.isBefore(start))) {
      return (
        // What the library shows: nothing hidden.
        summary: ListeningSummary.of({for (final track in library.tracks) track: library.playCount(track.id)}),
        since: null,
      );
    }
    final (:plays, :since) = await vm.session.getPlays(start, now.add(const Duration(minutes: 1)));
    final tracks = library.resolveTracks(plays.keys).where((track) => !library.isTrackHidden(track));
    return (
      summary: ListeningSummary.of({for (final track in tracks) track: plays[library.sharedId(track)] ?? 0}),
      // The log began within the time: what it counts is from then.
      since: since != null && since.isAfter(start) ? since.toLocal() : null,
    );
  }

  void _choose(_Period period) {
    if (period == _period) return;
    setState(() {
      _period = period;
      _lastPeriod = period;
      _summary = _load();
    });
  }

  Widget _periodButton(BuildContext context, _Period period, String key) {
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(0, 32)),
      padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    );
    final label = Text(context.tr(key), maxLines: 1, overflow: TextOverflow.ellipsis);
    return period == _period
        ? PressShrink(
            child: FilledButton(style: style, onPressed: () => _choose(period), child: label),
          )
        : OutlinedButton(style: style, onPressed: () => _choose(period), child: label);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final server = context.vm.session.isLoggedIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (PhoneChrome.isPhone(context))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              context.tr('ListeningSummary'),
              style: TextStyle(fontSize: FontSizes.title, fontWeight: FontWeight.w800, color: colors.textMain),
            ),
          ),
        // The period, as Settings' choices are: the chosen one filled. A phone's span the sheet in equal parts, so the
        // three fit in any language.
        if (server)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (final (i, (period, key)) in const [
                (_Period.month, 'SummaryThisMonth'),
                (_Period.year, 'SummaryThisYear'),
                (_Period.allTime, 'SummaryAllTime'),
              ].indexed) ...[
                if (i > 0) const SizedBox(width: Gaps.small),
                if (PhoneChrome.isPhone(context))
                  Expanded(child: _periodButton(context, period, key))
                else
                  _periodButton(context, period, key),
              ],
            ],
          ),
        const SizedBox(height: Gaps.large),
        FutureBuilder(
          future: _summary,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text(
                context.trf('SummaryLoadError', ['${snapshot.error}']),
                style: TextStyle(fontSize: FontSizes.body, color: colors.danger),
              );
            }
            final data = snapshot.data;
            if (data == null) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))),
              );
            }
            return _summaryOf(context, data.summary, data.since);
          },
        ),
      ],
    );
  }

  Widget _summaryOf(BuildContext context, ListeningSummary summary, DateTime? since) {
    final vm = context.vm;
    final colors = context.colors;
    if (summary.isEmpty) {
      return Text(
        context.tr('SummaryNone'),
        style: TextStyle(fontSize: FontSizes.body, color: colors.textMuted),
      );
    }
    final phone = PhoneChrome.isPhone(context);
    Widget section(String label) => SectionLabel(label, padding: const EdgeInsets.fromLTRB(0, 22, 0, 6));
    void open(VoidCallback action) {
      widget.close();
      action();
    }

    // Back from a page opened here returns to the summary.
    void back() => vm.wantsListeningSummary = true;
    final top = summary.artists.first;
    final topTracks = [for (final entry in summary.tracks) entry.track];
    final albums = [
      for (final (:albumId, :plays) in summary.albums)
        if (vm.library.getAlbum(albumId) case final album?) (album: album, plays: plays),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: _Figure(summary.listened.inMinutes, 'SummaryMinutesLabel')),
            const SizedBox(width: Gaps.small),
            Expanded(child: _Figure(summary.plays, 'SummaryPlaysLabel')),
            const SizedBox(width: Gaps.small),
            Expanded(child: _Figure(summary.artistCount, 'SummaryArtistsLabel')),
          ],
        ),
        if (since != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.trf('SummarySince', [since]),
              style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
            ),
          ),
        section(context.tr('SummaryTopArtists')),
        for (final (i, (:name, :plays)) in summary.artists.indexed)
          _RankedRow(
            rank: i + 1,
            picture: CoverImage(
              path: vm.library.getArtistByName(name)?.picturePath,
              size: 40,
              circle: true,
              placeholderIcon: Icons.person,
            ),
            title: name,
            plays: plays,
            share: plays / top.plays,
            onTap: () => open(() => vm.openArtistByName(name, reopen: back)),
          ),
        if (albums.isNotEmpty) ...[
          section(context.tr('SummaryTopAlbums')),
          _AlbumShelf(
            albums: albums,
            perRow: phone ? 3 : 5,
            onOpen: (album) => open(() => vm.openAlbum(album, reopen: back)),
          ),
        ],
        section(context.tr('SummaryTopTracks')),
        for (final (i, (:track, :plays)) in summary.tracks.indexed)
          _RankedRow(
            rank: i + 1,
            picture: CoverImage(path: track.coverArtPath, size: 40, placeholderIcon: Icons.music_note),
            title: track.title,
            subtitle: track.artist,
            plays: plays,
            // The top tracks from this one on, as a playlist of them would.
            onTap: () => open(() => vm.player.playQueue(topTracks, track, () => Localizer.get('ListeningSummary'))),
          ),
        if (summary.genres.isNotEmpty) ...[
          section(context.tr('SummaryTopGenres')),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (:name, :plays) in summary.genres)
                Chip(label: Text('$name  ·  ${context.trf('SummaryPlays', [plays])}')),
            ],
          ),
        ],
      ],
    );
  }
}

/// One of the summary's figures: the number, large, and what it counts under it.
class _Figure extends StatelessWidget {
  const _Figure(this.value, this.label);

  final int value;

  /// The key of the word under it, which has a singular form.
  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(Radii.medium),
        border: Border.all(color: colors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // A large number shrinks to fit rather than break.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Localizer.formatCount(value),
              maxLines: 1,
              style: TextStyle(fontSize: FontSizes.display, fontWeight: FontWeight.w800, color: colors.textMain),
            ),
          ),
          Text(
            context.trf(label, [value]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
          ),
        ],
      ),
    );
  }
}

/// A row of a top list: its place, its picture, its name (and whose it is), its plays; an artist's also a bar of its
/// plays against the top artist's.
class _RankedRow extends StatelessWidget {
  const _RankedRow({
    required this.rank,
    required this.picture,
    required this.title,
    this.subtitle,
    required this.plays,
    this.share,
    required this.onTap,
  });

  final int rank;
  final Widget picture;
  final String title;
  final String? subtitle;
  final int plays;

  /// The plays against the top artist's, 0 to 1; null for no bar.
  final double? share;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return InkWell(
      borderRadius: BorderRadius.circular(Radii.medium),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text(
                '$rank',
                style: TextStyle(
                  fontSize: FontSizes.name,
                  fontWeight: FontWeight.w800,
                  color: rank == 1 ? colors.accent : colors.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            picture,
            const SizedBox(width: Gaps.medium),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: FontSizes.name, fontWeight: FontWeight.w600, color: colors.textMain),
                  ),
                  if (subtitle case final subtitle?)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                    ),
                  if (share case final share?)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: FractionallySizedBox(
                        widthFactor: share.clamp(0.02, 1.0),
                        alignment: Alignment.centerLeft,
                        child: Container(
                          height: 4,
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: Gaps.medium),
            Text(
              context.trf('SummaryPlays', [plays]),
              style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}

/// The top albums as covers side by side, [perRow] to a row, each with its title and plays under it.
class _AlbumShelf extends StatelessWidget {
  const _AlbumShelf({required this.albums, required this.perRow, required this.onOpen});

  final List<({Album album, int plays})> albums;
  final int perRow;
  final void Function(Album album) onOpen;

  static const double _gap = 10;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    Widget tile(Album album, int plays) => InkWell(
      borderRadius: BorderRadius.circular(Radii.small),
      onTap: () => onOpen(album),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: CoverImage(path: album.coverArtPath, decodeWidth: 256, placeholderIcon: Icons.album),
          ),
          const SizedBox(height: 6),
          Text(
            album.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w600, color: colors.textMain),
          ),
          Text(
            context.trf('SummaryPlays', [plays]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
          ),
        ],
      ),
    );
    return Column(
      children: [
        for (var start = 0; start < albums.length; start += perRow)
          Padding(
            padding: EdgeInsets.only(top: start == 0 ? 0 : 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = start; i < start + perRow; i++) ...[
                  if (i > start) const SizedBox(width: _gap),
                  // An empty place keeps the covers of a short last row as large as the others.
                  Expanded(child: i < albums.length ? tile(albums[i].album, albums[i].plays) : const SizedBox()),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
