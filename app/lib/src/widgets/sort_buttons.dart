// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../localization.dart';
import '../theme/app_theme.dart';
import '../view_models/library_view_models.dart';
import 'buttons.dart';
import 'dialogs.dart';
import 'page_parts.dart';

/// A list page's genre filter: the genres there are, the one chosen (null for all of them), and what choosing does.
typedef GenreChoice = ({List<String> genres, String? selected, ValueChanged<String?> onSelected});

/// The sort buttons of a list page ("Sort by: ABC ↑ | Released") as one segmented pill; the active segment is filled with
/// the accent. On a phone one pill holds the sort and the [genre] filter together ("ABC ↑ · Jazz"), opening one sheet
/// with both, so the line keeps room for Play and the rest; a wider screen has the genre's own button beside these.
class SortButtons extends StatefulWidget {
  const SortButtons({super.key, required this.buttons, this.genre});

  final List<(String label, bool selected, VoidCallback onTap)> buttons;

  /// The genre filter a phone's pill holds too; null, or no genres, for none.
  final GenreChoice? genre;

  @override
  State<SortButtons> createState() => _SortButtonsState();
}

class _SortButtonsState extends State<SortButtons> {
  /// What a phone's open sheet shows: the sorts and the genres as the page has them now.
  late final ValueNotifier<List<ChoiceSection<Object>>> _sheet = ValueNotifier(const []);

  List<(String label, bool selected, VoidCallback onTap)> get buttons => widget.buttons;
  GenreChoice? get genre => widget.genre;

  @override
  void didUpdateWidget(SortButtons oldWidget) {
    super.didUpdateWidget(oldWidget);
    // After the frame: the sheet is another route, not to be rebuilt while this one builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sheet.value = _sections(context);
    });
  }

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }

  /// A sort's number or a genre's name ('' for all of them), under their titles.
  List<ChoiceSection<Object>> _sections(BuildContext context) {
    final genres = genre?.genres ?? const <String>[];
    final chosenGenre = genre?.selected;
    return [
      (
        title: context.tr('SortBy'),
        choices: [
          for (final (i, (label, selected, _)) in buttons.indexed) SheetChoice<Object>(i, label, selected: selected),
        ],
      ),
      if (genres.isNotEmpty)
        (
          title: context.tr('Genre'),
          choices: [
            SheetChoice<Object>('', context.tr('AllGenres'), selected: chosenGenre == null),
            for (final g in genres) SheetChoice<Object>(g, g, selected: equalsIgnoreCase(g, chosenGenre)),
          ],
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (PhoneChrome.isPhone(context)) {
      // The active field with its direction, as on every other sort control; then the chosen genre.
      final active = buttons.firstWhere((b) => b.$2, orElse: () => buttons.first);
      final genre = this.genre;
      final genres = genre?.genres ?? const <String>[];
      final chosenGenre = genre?.selected;
      final style = TextStyle(fontSize: FontSizes.body, fontWeight: FontWeight.w700, color: colors.accent);
      return SizedBox(
        width: double.infinity,
        height: PhoneChrome.controlHeight,
        // The label is the order alone ("ABC ↑"): the tooltip, and a screen reader, say what the button is.
        child: Tooltip(
          message: context.tr(genres.isEmpty ? 'TipSortBy' : 'TipSortAndGenre'),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              backgroundColor: colors.surface1,
              side: BorderSide(color: colors.glassBorder),
              shape: const StadiumBorder(),
            ),
            // The sheet stays open while a sort and a genre are chosen, the list behind following each choice.
            onPressed: () {
              _sheet.value = _sections(context);
              showLiveChoiceSections<Object>(
                context,
                sections: _sheet,
                onChoose: (chosen) {
                  switch (chosen) {
                    case final int sort:
                      buttons[sort].$3();
                    case final String name:
                      genre?.onSelected(name.isEmpty ? null : name);
                  }
                },
              );
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(child: SortLabel(active.$1, style: style)),
                if (chosenGenre != null) ...[
                  Text('  ·  ', style: style.copyWith(color: colors.textMuted)),
                  Flexible(
                    child: Text(chosenGenre, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          context.tr('SortBy'),
          style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w600, color: colors.textMuted),
        ),
        const SizedBox(width: Gaps.small),
        Flexible(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.surface1,
                borderRadius: BorderRadius.circular(Radii.pill),
                border: Border.all(color: colors.glassBorder),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (label, selected, onTap) in buttons)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        color: selected ? colors.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(Radii.pill),
                        boxShadow: selected ? colors.accentGlow(0.5) : const [],
                      ),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: onTap,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            child: SortLabel(
                              label,
                              style: TextStyle(
                                fontSize: FontSizes.small,
                                fontWeight: FontWeight.w700,
                                color: selected ? colors.onAccent : colors.textMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The sort buttons of a list of tracks on a phone (a wide table sorts by its headers).
class TrackSortButtons extends StatelessWidget {
  const TrackSortButtons(this.sorting, {super.key, this.genre});

  final TrackSorting sorting;

  /// The genre filter the phone's pill holds too ([SortButtons.genre]).
  final GenreChoice? genre;

  @override
  Widget build(BuildContext context) {
    context.tr('SortBy'); // the labels follow the language
    return SortButtons(
      genre: genre,
      buttons: [
        for (final field in TrackSortField.values)
          (sorting.sortLabel(field), sorting.sortField == field, () => sorting.setSortField(field)),
      ],
    );
  }
}

/// The genre filter of a computer's list page: a pill naming the chosen genre (or "All genres"), opening a menu of the
/// page's genres, the chosen one in the accent. A phone's sort pill holds it instead ([SortButtons.genre]).
class GenreFilter extends StatelessWidget {
  const GenreFilter({super.key, required this.genres, required this.selected, required this.onSelected});

  final List<String> genres;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final active = selected != null;
    final color = active ? colors.accent : colors.textMuted;
    final pill = Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: active ? colors.accent.withValues(alpha: 0.16) : colors.surface1,
        borderRadius: BorderRadius.circular(Radii.pill),
        border: Border.all(color: active ? colors.accent.withValues(alpha: 0.6) : colors.glassBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.filter_list_rounded, size: 16, color: color),
          const SizedBox(width: 6),
          // A long genre is cut short.
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              selected ?? context.tr('AllGenres'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: FontSizes.small,
                fontWeight: FontWeight.w700,
                color: active ? colors.accent : colors.textMain,
              ),
            ),
          ),
          const SizedBox(width: 2),
          Icon(Icons.expand_more_rounded, size: 18, color: color),
        ],
      ),
    );
    return PopupMenuButton<String>(
      tooltip: context.tr('TipGenreFilter'),
      position: PopupMenuPosition.under,
      // The menu's "all" entry has the empty string as its value: a null reads as "closed without a choice".
      onSelected: (value) => onSelected(value.isEmpty ? null : value),
      // The chosen one in the accent, with its tick, as the phone's sheet shows it.
      itemBuilder: (context) {
        PopupMenuItem<String> item(String value, String label, bool chosen) => PopupMenuItem(
          value: value,
          child: Row(
            children: [
              SizedBox(width: 28, child: chosen ? Icon(Icons.check_rounded, size: 18, color: colors.accent) : null),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(color: chosen ? colors.accent : null, fontWeight: chosen ? FontWeight.w700 : null),
                ),
              ),
            ],
          ),
        );
        return [
          item('', context.tr('AllGenres'), !active),
          const PopupMenuDivider(),
          for (final genre in genres) item(genre, genre, equalsIgnoreCase(genre, selected)),
        ];
      },
      child: pill,
    );
  }
}
