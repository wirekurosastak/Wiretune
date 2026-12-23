// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import 'fast_scroller.dart';
import 'page_parts.dart';
import 'title_bars.dart';
import 'top_fade.dart';

/// A tab page (Albums, Artists, Tracks, Favorites, Playlists): its [header] over its list. On a phone the header scrolls
/// with the list and the top bar takes its title over ([PinnedTitleBar]); elsewhere it stays put above the list, as do
/// [columnHeaders] (a table's, [TrackColumnHeaders]) under it, and only the list scrolls. A short page (a TV's) leaves
/// the list the room: there they scroll with it.
class TabPageList extends StatelessWidget {
  const TabPageList({
    super.key,
    required this.title,
    required this.storageKey,
    required this.header,
    this.columnHeaders,
    required this.slivers,
    this.scrollLabel,
  });

  final String title;

  /// On a phone, a long list gets a thumb to drag it by ([FastScroller]); this names where it is (the first letter of
  /// the row there), at a part of the way down. Null for none.
  final String? Function(double fraction)? scrollLabel;

  /// Keeps the list's place while another tab is on show.
  final String storageKey;
  final Widget header;
  final Widget? columnHeaders;
  final List<Widget> slivers;

  /// The page's height from which the header stays put.
  static const double _headerStaysFrom = 520;

  @override
  Widget build(BuildContext context) {
    final phone = PhoneChrome.isPhone(context);
    // Built again only when the header comes apart or back: a width that changes lays the page out again.
    return KeyedLayoutBuilder<bool>(
      keyOf: (constraints) => !phone && constraints.maxHeight >= _headerStaysFrom,
      builder: (context, apart) {
        final columnHeaders = phone ? null : this.columnHeaders;
        final list = CustomScrollView(
          key: PageStorageKey(storageKey),
          slivers: [
            if (!apart) ...[
              SliverToBoxAdapter(child: header),
              if (columnHeaders != null) SliverToBoxAdapter(child: columnHeaders),
            ],
            ...slivers,
          ],
        );
        // Elsewhere the bar is the page alone, but still brings it back to its top.
        final label = scrollLabel;
        return PinnedTitleBar(
          title: title,
          child: phone && label != null
              ? FastScroller(label: label, child: list)
              : phone || !apart
              ? list
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    ?columnHeaders,
                    Expanded(child: TopFade(child: list)),
                  ],
                ),
        );
      },
    );
  }
}
