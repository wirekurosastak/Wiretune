// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../app_scope.dart';
import '../localization.dart';
import '../theme/app_theme.dart';
import 'buttons.dart';

/// Asks before an action that can't easily be taken back. True when the user confirmed it. Cancel has the focus, so a
/// stray press of a remote's OK button doesn't confirm a [destructive] action, which is red.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool destructive = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AppDialog(
      title: title,
      content: Text(message),
      actions: [
        TextButton(
          autofocus: destructive,
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(ctx.tr('Cancel')),
        ),
        PressShrink(
          child: FilledButton(
            autofocus: !destructive,
            style: destructive ? FilledButton.styleFrom(backgroundColor: ctx.colors.danger) : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ),
      ],
    ),
  );
  return confirmed == true;
}

/// Signs out of the server, asked first: signing in again takes the address and the password (on a TV with a remote),
/// and the downloads on this device are deleted.
Future<void> confirmAndSignOut(BuildContext context) async {
  final vm = context.vm;
  final downloads = vm.downloads;
  final confirmed = await confirmAction(
    context,
    title: context.tr('SignOutConfirm'),
    message: downloads.copyCount > 0
        ? context.trf('SignOutConfirmDownloads', [downloads.copyCount, downloads.sizeLabel])
        : context.tr('SignOutConfirmHint'),
    confirmLabel: context.tr('SignOut'),
    destructive: true,
  );
  if (confirmed) await vm.logout();
}

/// Asks for a name and makes a playlist, starting with [tracks] (called [adding] in the dialog) when there are any, and
/// opens it.
Future<void> showNewPlaylistDialog(
  BuildContext context, {
  List<Track> tracks = const [],
  String name = '',
  String adding = '',
}) => showDialog<void>(
  context: context,
  builder: (_) => _NewPlaylistDialog(tracks: tracks, name: name, adding: adding),
);

/// Puts [tracks] (called [label] in the dialog) into the playlist the user picks, or into a new one that starts as
/// [suggestedName].
Future<void> showAddToPlaylistDialog(
  BuildContext context,
  List<Track> tracks, {
  required String label,
  required String suggestedName,
}) async {
  if (tracks.isEmpty) return;
  final playlists = context.vm.playlists;
  final createNew = await showDialog<bool>(
    context: context,
    builder: (dialog) => AppDialog(
      title: dialog.tr('AddToPlaylist'),
      subtitle: label,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 320),
        child: ListView(
          shrinkWrap: true,
          children: [
            // Their own: the automatic ones can't be added to, and are not listed here.
            if (playlists.playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(dialog.tr('NoPlaylistsCreateOne'), style: TextStyle(color: dialog.colors.textMuted)),
              ),
            for (final playlist in playlists.playlists)
              ListTile(
                leading: const Icon(Icons.queue_music),
                title: Text(playlist.name),
                subtitle: Text(dialog.trf('TrackCount', [playlist.trackCount])),
                // Ticked when everything is in it already: seen before it is chosen, not told after.
                trailing: tracks.every((t) => playlist.trackIds.contains(t.id))
                    ? Icon(Icons.check_rounded, color: dialog.colors.accent)
                    : null,
                onTap: () {
                  final vm = context.vm;
                  // Offline, an account's playlist can't change, and the library says why itself.
                  final made = !playlist.isServer || vm.library.serverConnected;
                  final undo = playlists.addTracks(playlist, tracks);
                  final notice = dialog.trf(undo != null ? 'AddedToPlaylist' : 'AlreadyInPlaylist', [playlist.name]);
                  Navigator.pop(dialog);
                  if (made) vm.showNotice(notice, undo: undo);
                },
              ),
            ListTile(
              leading: Icon(Icons.add_rounded, color: dialog.colors.accent),
              title: Text(dialog.tr('PlaylistNew'), style: TextStyle(color: dialog.colors.accent)),
              onTap: () => Navigator.pop(dialog, true),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(dialog.tr('Cancel')))],
    ),
  );
  if (createNew == true && context.mounted) {
    await showNewPlaylistDialog(context, tracks: tracks, name: suggestedName, adding: label);
  }
}

/// The "add to playlist" dialog for one track.
Future<void> showAddTrackToPlaylistDialog(BuildContext context, Track track) =>
    showAddToPlaylistDialog(context, [track], label: '${track.title} • ${track.artist}', suggestedName: track.album);

/// Asks before [playlist] is deleted.
Future<void> confirmDeletePlaylist(BuildContext context, Playlist playlist) async {
  final confirmed = await confirmAction(
    context,
    title: context.trf('PlaylistDeleteConfirm', [playlist.name]),
    message: context.tr('TracksStayInLibrary'),
    confirmLabel: context.tr('Delete'),
    destructive: true,
  );
  if (confirmed && context.mounted) context.vm.playlists.deletePlaylist(playlist);
}

/// Asks before the Blend [playlist] shows is left: it ends for the friend too.
Future<void> confirmLeaveBlend(BuildContext context, Playlist playlist) async {
  final confirmed = await confirmAction(
    context,
    title: context.trf('BlendLeaveConfirm', [playlist.name]),
    message: context.tr('BlendLeaveHint'),
    confirmLabel: context.tr('BlendLeave'),
    destructive: true,
  );
  if (confirmed && context.mounted) context.vm.playlists.leaveBlend(playlist);
}

/// Asks before the playlist another account shares is left: it stays theirs.
Future<void> confirmLeavePlaylist(BuildContext context, Playlist playlist) async {
  final confirmed = await confirmAction(
    context,
    title: context.trf('PlaylistLeaveConfirm', [playlist.name]),
    message: context.trf('PlaylistLeaveHint', [playlist.sharing.owner?.username ?? '']),
    confirmLabel: context.tr('PlaylistLeave'),
    destructive: true,
  );
  if (confirmed && context.mounted) context.vm.playlists.deletePlaylist(playlist);
}

/// Adds [track] to the favorites, or takes it out of them after asking, as TIDAL asks.
Future<void> toggleFavoriteAsked(BuildContext context, Track track) async {
  final library = context.vm.library;
  if (library.isFavorite(track.id)) {
    final confirmed = await confirmAction(
      context,
      title: context.trf('UnfavoriteConfirm', [track.title]),
      message: context.tr('TrackStaysInLibrary'),
      confirmLabel: context.tr('Remove'),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
  }
  library.toggleFavorite(track.id);
}

/// Asks before the queue is cleared.
/// Asked once, the first time the phone is on mobile data with music from a server: which quality to stream there.
/// [MainViewModel.mobileStreamingQuality] takes the answer; closed without one, it asks again at the next start.
Future<void> askMobileStreamingQuality(BuildContext context) async {
  final vm = context.vm;
  final answer = await showDialog<StreamingQuality>(
    context: context,
    builder: (dialog) => AppDialog(
      title: dialog.tr('MobileDataQualityTitle'),
      content: Text(dialog.tr('MobileDataQualityQuestion')),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(StreamingQuality.original),
          child: Text(dialog.tr('MobileDataKeepOriginal')),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(StreamingQuality.dataSaver),
          child: Text(dialog.tr('StreamingDataSaver')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialog).pop(StreamingQuality.normal),
          child: Text(dialog.tr('StreamingNormal')),
        ),
      ],
    ),
  );
  if (answer == null) {
    vm.skipMobileQuality();
  } else {
    vm.mobileStreamingQuality = answer;
  }
}

Future<void> confirmClearQueue(BuildContext context) async {
  final confirmed = await confirmAction(
    context,
    title: context.tr('ClearQueueConfirm'),
    message: context.tr('TracksStayInLibrary'),
    confirmLabel: context.tr('Clear'),
    destructive: true,
  );
  if (confirmed && context.mounted) context.vm.player.clearQueue();
}

/// Downloads the list called [name] with [toggle], or, when it is [downloaded], lets it go: that deletes its copies on
/// this device, so it is asked first.
Future<void> toggleListDownload(
  BuildContext context,
  String name, {
  required bool downloaded,
  required VoidCallback toggle,
}) async {
  if (downloaded) {
    final confirmed = await confirmAction(
      context,
      title: context.trf('DownloadRemoveConfirm', [name]),
      message: context.tr('TracksStayInLibrary'),
      confirmLabel: context.tr('Delete'),
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
  }
  toggle();
}

class _NewPlaylistDialog extends StatefulWidget {
  const _NewPlaylistDialog({required this.tracks, required this.name, required this.adding});

  final List<Track> tracks;
  final String name;
  final String adding;

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  late final TextEditingController _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _create() {
    if (_name.text.trim().isEmpty) return;
    context.vm.playlists.createPlaylist(_name.text, widget.tracks);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => AppDialog(
    title: context.tr('PlaylistNew'),
    subtitle: widget.tracks.isEmpty ? null : context.trf('PlaylistAlsoAddsTrack', [widget.adding]),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: UserDataRules.maxPlaylistNameLength,
      decoration: InputDecoration(hintText: context.tr('PlaylistNamePlaceholder'), counterText: ''),
      onSubmitted: (_) => _create(),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('Cancel'))),
      PressShrink(
        child: FilledButton(onPressed: _create, child: Text(context.tr('Create'))),
      ),
    ],
  );
}

/// Every dialog of the app, one look: the title (and a line about what it is for), the content, and the buttons at the
/// bottom right, Cancel first. No close button: Cancel, Back or a tap beside it closes it. A TV remote's focus starts in
/// it.
class AppDialog extends StatelessWidget {
  const AppDialog({
    super.key,
    required this.title,
    this.subtitle,
    required this.content,
    required this.actions,
    this.maxWidth = 440,
  });

  final String title;
  final String? subtitle;
  final Widget content;
  final List<Widget> actions;

  /// How wide it may be: wider for one that shows pictures side by side (the listening summary's albums).
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Dialog(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
          child: FocusScope(
            autofocus: true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontSize: FontSizes.title, fontWeight: FontWeight.w800, color: colors.textMain),
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      subtitle!,
                      style: TextStyle(fontSize: FontSizes.body, color: colors.textMuted),
                    ),
                  ),
                const SizedBox(height: Gaps.medium),
                DefaultTextStyle.merge(
                  style: TextStyle(fontSize: FontSizes.name, height: 1.4, color: colors.textMain),
                  child: content,
                ),
                const SizedBox(height: Gaps.large),
                Align(
                  alignment: Alignment.centerRight,
                  child: OverflowBar(
                    spacing: 8,
                    overflowSpacing: 8,
                    overflowAlignment: OverflowBarAlignment.end,
                    children: actions,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What an [AppDialog] holds when it may be too tall: at most [maxHeight], then scrolling. As wide as the dialog, so
/// its scrollbar stands at the dialog's edge, not where the longest line ends, with room before it for the text.
class DialogScroll extends StatelessWidget {
  const DialogScroll({super.key, required this.maxHeight, required this.child});

  final double maxHeight;
  final Widget child;

  /// The room between the text and the scrollbar.
  static const double barRoom = 14;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: maxHeight),
    child: SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(right: barRoom),
          child: child,
        ),
      ),
    ),
  );
}

/// A sheet over the bottom of a phone's screen, the handle on top, then what [builder] gives: as tall as that (a sheet
/// keeps to 9/16 of the screen otherwise, which cut the last entries off), and scrolling when even the screen is too
/// short for it. Returns what the sheet is closed with.
Future<T?> showPhoneSheet<T>(BuildContext context, {required List<Widget> Function(BuildContext sheet) builder}) {
  final colors = context.colors;
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: colors.palette.modal,
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.panel)),
      side: BorderSide(color: colors.palette.glassBorder),
    ),
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: colors.textMuted.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            ...builder(sheet),
          ],
        ),
      ),
    ),
  );
}

/// One entry of a [showChoiceSheet]: what choosing it gives back, its [label], and an [icon] and a [subtitle] if it has
/// them.
class SheetChoice<T extends Object> {
  const SheetChoice(this.value, this.label, {this.selected = false, this.icon, this.picture, this.subtitle});

  final T value;
  final String label;
  final bool selected;
  final IconData? icon;

  /// A picture in place of the [icon] (an artist's).
  final Widget? picture;
  final String? subtitle;
}

/// A phone's menu of [choices] as a sheet ([showPhoneSheet]), under [title], with [note] under them if given: the
/// chosen one in the accent, ticked. What a popup does on a wide screen (the sort, the genre, the device, the sleep
/// timer), within the thumb's reach. Returns the value of the one tapped; null when the sheet was closed without.
Future<T?> showChoiceSheet<T extends Object>(
  BuildContext context, {
  required String title,
  required List<SheetChoice<T>> choices,
  String? note,
}) => showChoiceSections(context, sections: [(title: title, choices: choices)], note: note);

/// [showChoiceSheet] with several [sections] of choices, each under its own title: the value of the one tapped,
/// whichever section it is in.
Future<T?> showChoiceSections<T extends Object>(
  BuildContext context, {
  required List<ChoiceSection<T>> sections,
  String? note,
}) => showPhoneSheet<T>(
  context,
  builder: (sheet) => _choices(sheet, sections, note, (value) => Navigator.pop(sheet, value)),
);

/// Choices under a title in a [showChoiceSections].
typedef ChoiceSection<T extends Object> = ({String title, List<SheetChoice<T>> choices});

/// [showChoiceSections] that stays open while choices are made (a list's sort and its genre): each tap goes to
/// [onChoose] at once, and the sheet shows [sections] as they are now, the list under it following. It closes as any
/// sheet does: a tap beside it, a swipe down, Back.
Future<void> showLiveChoiceSections<T extends Object>(
  BuildContext context, {
  required ValueListenable<List<ChoiceSection<T>>> sections,
  required ValueChanged<T> onChoose,
}) => showPhoneSheet<void>(
  context,
  builder: (sheet) => [
    ValueListenableBuilder(
      valueListenable: sections,
      builder: (context, sections, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: _choices(sheet, sections, null, onChoose),
      ),
    ),
  ],
);

List<Widget> _choices<T extends Object>(
  BuildContext sheet,
  List<ChoiceSection<T>> sections,
  String? note,
  ValueChanged<T> onTap,
) {
  final colors = sheet.colors;
  return [
    for (final (i, (:title, :choices)) in sections.indexed) ...[
      Padding(
        // A section after the first stands an empty line apart from the one above.
        padding: EdgeInsets.fromLTRB(24, i == 0 ? 8 : 36, 24, 8),
        child: Text(
          title,
          style: TextStyle(fontSize: FontSizes.title, fontWeight: FontWeight.w800, color: colors.textMain),
        ),
      ),
      for (final choice in choices)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24),
          leading:
              choice.picture ??
              (choice.icon == null
                  ? null
                  : Icon(choice.icon, color: choice.selected ? colors.accent : colors.textMuted)),
          title: Text(
            choice.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: FontSizes.large,
              fontWeight: choice.selected ? FontWeight.w700 : FontWeight.w500,
              color: choice.selected ? colors.accent : colors.textMain,
            ),
          ),
          subtitle: choice.subtitle == null
              ? null
              : Text(
                  choice.subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                ),
          trailing: choice.selected ? Icon(Icons.check_rounded, color: colors.accent) : null,
          onTap: () => onTap(choice.value),
        ),
    ],
    if (note != null)
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
        child: Text(
          note,
          style: TextStyle(fontSize: FontSizes.small, height: 1.4, color: colors.textMuted),
        ),
      ),
  ];
}

/// An entry of a menu: its [icon] (or [glyph] in its place) before its [text], both in [color] when it has one.
PopupMenuItem<T> menuItem<T>(
  BuildContext context,
  T value,
  IconData? icon,
  String text, {
  Color? color,
  Color? iconColor,
  Widget? glyph,
  bool enabled = true,
}) => PopupMenuItem(
  value: value,
  enabled: enabled,
  child: Row(
    children: [
      IconTheme.merge(
        data: IconThemeData(size: 20, color: iconColor ?? color ?? context.colors.textMuted),
        child: glyph ?? Icon(icon),
      ),
      const SizedBox(width: Gaps.medium),
      Flexible(
        child: Text(text, style: TextStyle(color: color)),
      ),
    ],
  ),
);

/// What a menu of choices is for, over them.
PopupMenuItem<T> menuTitle<T>(BuildContext context, String text) => PopupMenuItem(
  enabled: false,
  height: 32,
  child: Text(
    text.toUpperCase(),
    style: TextStyle(
      fontSize: FontSizes.caption,
      letterSpacing: 1.2,
      fontWeight: FontWeight.w800,
      color: context.colors.textMuted,
    ),
  ),
);

/// A ⋮ menu on a phone, as a sheet ([showPhoneSheet]): what it is for on top, [cover] ([round]: an artist's picture),
/// [title] and [subtitle], then its [items]. Returns the chosen one's value.
Future<T?> showMenuSheet<T>(
  BuildContext context, {
  required Widget cover,
  bool round = false,
  required String title,
  String? subtitle,
  required List<PopupMenuEntry<T>> items,
  VoidCallback? onOpen,
}) {
  final colors = context.colors;
  return showPhoneSheet<T>(
    context,
    builder: (sheet) => [
      // A tap on the top opens what the menu is for ([onOpen]): its page, as a tap on its row does.
      InkWell(
        onTap: onOpen == null
            ? null
            : () {
                Navigator.pop(sheet);
                onOpen();
              },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Row(
            children: [
              SizedBox.square(dimension: menuSheetCoverSize, child: cover),
              const SizedBox(width: Gaps.medium),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: FontSizes.title, fontWeight: FontWeight.w800, color: colors.textMain),
                    ),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: FontSizes.body, color: colors.textMuted),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      Divider(height: 16, color: colors.glassBorder),
      // The menu's entries, in line with the names above; one chosen closes the sheet with its value. A menu, as a
      // screen reader tells it, as the ⋮'s is.
      Semantics(
        role: ui.SemanticsRole.menu,
        explicitChildNodes: true,
        label: title,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final entry in items)
              if (entry case PopupMenuItem<T>(:final value, :final enabled, :final child))
                PopupMenuItem<T>(
                  value: value,
                  enabled: enabled,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: child,
                )
              else
                entry,
          ],
        ),
      ),
    ],
  );
}

/// The size of the cover on top of a [showMenuSheet].
const double menuSheetCoverSize = 56;
