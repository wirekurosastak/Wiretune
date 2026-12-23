// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../platform.dart';
import '../../theme/app_theme.dart';
import '../../widgets/badges.dart';
import '../../widgets/buttons.dart';
import '../../widgets/cover_flight.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/devices.dart';
import '../../widgets/links.dart';
import '../../widgets/player_controls.dart';
import '../../widgets/spectrum_visualizer.dart';
import '../../widgets/track_info.dart';
import '../../widgets/track_list.dart';
import '../wide_layout.dart';

/// The floating player bar: the cover and the track on the left, the transport and the seek bar in the middle, the
/// spectrum, the quality and the volume on the right.
class WidePlayerBar extends StatelessWidget {
  const WidePlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final player = vm.player;
    final colors = context.colors;
    final platform = AppPlatform.current;
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < WideLayout.compactWidth;
    // A 540 px middle, narrower when the window is (its two sides keep at least 180 px each).
    final centerWidth = math.min(540.0, math.max(300.0, width - 64 - 2 * 280));
    return Container(
      // The controls and the times grow with the user's font size; the bar grows with them.
      height: 80 + MediaQuery.textScalerOf(context).scale(16),
      margin: const EdgeInsets.symmetric(horizontal: WideLayout.gap),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: colors.palette.modal,
        borderRadius: BorderRadius.circular(Radii.panel),
        border: Border.all(color: colors.palette.panelBorder),
        boxShadow: [
          BoxShadow(color: colors.palette.shadow, blurRadius: 30, spreadRadius: -8, offset: const Offset(0, 12)),
        ],
      ),
      child: ListenableBuilder(
        listenable: player,
        builder: (context, _) {
          final track = player.currentTrack;
          final format = player.playingFormat;
          Widget artist(Track track) => Tooltip(
            message: track.artist,
            child: ArtistLinks(
              track.artistNames,
              hoverColor: colors.accent,
              style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w500, color: colors.textMuted),
              onOpen: vm.openArtistByName,
            ),
          );
          return CustomMultiChildLayout(
            delegate: _PlayerBarLayout(),
            children: [
              LayoutId(
                id: _PlayerBarSlot.track,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _QueueCover(),
                    const SizedBox(width: Gaps.medium),
                    Flexible(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Tooltip(
                            message: track?.title ?? '',
                            child: Text(
                              player.nowPlayingTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: FontSizes.name,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.1,
                                color: colors.textMain,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          if (player.hasError)
                            Tooltip(
                              message: player.errorMessage!,
                              child: Text(
                                player.errorMessage!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: FontSizes.small, color: colors.danger),
                              ),
                            )
                          else if (track == null)
                            Text(
                              player.nowPlayingArtist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                            )
                          else if (track.album.trim().isEmpty)
                            artist(track)
                          else
                            _SharedLine(
                              first: artist(track),
                              separator: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: Text(
                                  '•',
                                  style: TextStyle(
                                    fontSize: FontSizes.caption,
                                    color: colors.textMuted.withValues(alpha: 0.6),
                                  ),
                                ),
                              ),
                              second: Tooltip(
                                message: track.album,
                                child: LinkText(
                                  track.album,
                                  hoverColor: colors.accent,
                                  style: TextStyle(
                                    fontSize: FontSizes.small,
                                    fontWeight: FontWeight.w500,
                                    color: colors.textMuted,
                                  ),
                                  onTap: () => vm.openAlbumOfTrack(track),
                                ),
                              ),
                            ),
                          if (player.isRemote) ...[
                            const SizedBox(height: 3),
                            const PlayingOnLabel(fontSize: FontSizes.caption),
                          ],
                        ],
                      ),
                    ),
                    // The heart and the track's menu with the rest, as on its row and in the phone's player.
                    if (track != null) ...[
                      const SizedBox(width: Gaps.small),
                      const FavoriteCurrentButton(size: 19, visualDensity: VisualDensity.compact),
                      TrackMenu(track: track, kind: TrackTableKind.tracks, width: 40, iconSize: 19),
                    ],
                  ],
                ),
              ),
              LayoutId(
                id: _PlayerBarSlot.middle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: centerWidth,
                    child: const Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [TransportControls(), SizedBox(height: 2), SeekBar()],
                    ),
                  ),
                ),
              ),
              LayoutId(
                id: _PlayerBarSlot.right,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Spectrum, quality and volume, as many as fit: the volume first, then the quality tag, then the
                    // spectrum in what is left, down to 160 px.
                    final scale = MediaQuery.textScalerOf(context).scale(1);
                    // The devices button (while there are other devices to reach) takes its place first.
                    final devices = player.canReachDevices || player.isRemote;
                    // A computer's volume is a button with its slider above it. A tablet's and a TV's own buttons set
                    // their own volume, but not another device's: a slider in the bar for that, where it fits.
                    final volumeButton = platform.isDesktop;
                    final volumeSlider = !volumeButton && player.isRemote && constraints.maxWidth >= 12 + 36 + 8 + 95;
                    final room =
                        constraints.maxWidth -
                        12 -
                        (volumeButton ? 40 : 0) -
                        (volumeSlider ? 36 + 8 + 95 : 0) -
                        (devices ? 40 : 0) -
                        40 -
                        8;
                    final showTag = !compact && track != null && room >= 125 * scale;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!compact && platform.isDesktop)
                            Flexible(
                              child: LayoutBuilder(
                                builder: (context, space) {
                                  final width = math.min(260.0, space.maxWidth - 14);
                                  if (width < 160) return const SizedBox.shrink();
                                  return Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SpectrumVisualizer(
                                        bands: player.spectrum,
                                        color: colors.accent,
                                        highlight: colors.hover,
                                        width: width,
                                      ),
                                      const SizedBox(width: Gaps.medium),
                                    ],
                                  );
                                },
                              ),
                            ),
                          // The quality's tag alone, to keep the bar calm; its tooltip tells the bitrate and the BPM.
                          if (showTag && format != null) ...[
                            ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: room),
                              // A click tells more: the file and the way it takes to the speakers.
                              child: GestureDetector(
                                onTap: () => showTrackInfo(context),
                                child: QualityTag(
                                  tier: format.tier,
                                  spec: format.tagSpec,
                                  details: [
                                    if (PlayerTags.bitrateShown(format))
                                      context.trf('BitrateKbps', [format.bitrateKbps]),
                                    if (track.bpm case final bpm? when bpm > 0) '$bpm BPM',
                                  ].join(' · '),
                                ),
                              ),
                            ),
                            const SizedBox(width: Gaps.small),
                          ],
                          if (volumeButton) const VolumeButton(iconSize: 19, dimension: 40),
                          const SleepTimerButton(iconSize: 19, dimension: 40),
                          if (devices) const DevicesButton(iconSize: 19, dimension: 40),
                          if (volumeSlider) const VolumeControl(sliderWidth: 95),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

enum _PlayerBarSlot { track, middle, right }

/// The player bar's layout: the transport and the seek bar in the middle of the bar, the spectrum, the quality and the
/// volume against its end, and the track from its start, as near the middle as the spectrum comes on the other side.
/// Never nearer than that, but always with the room of a 320 px title, and never past the middle.
class _PlayerBarLayout extends MultiChildLayoutDelegate {
  /// The cover, a 320 px title, the heart and the menu.
  static const double _trackWidth = 58 + 14 + 320 + 8 + 40 + 40;

  @override
  void performLayout(Size size) {
    final middle = layoutChild(_PlayerBarSlot.middle, BoxConstraints.loose(size));
    final side = math.max(0.0, (size.width - middle.width) / 2);
    final right = layoutChild(_PlayerBarSlot.right, BoxConstraints(maxWidth: side, maxHeight: size.height));
    final room = math.min(side, math.max(right.width, _trackWidth));
    final track = layoutChild(_PlayerBarSlot.track, BoxConstraints(maxWidth: room, maxHeight: size.height));
    positionChild(_PlayerBarSlot.track, Offset(0, (size.height - track.height) / 2));
    positionChild(_PlayerBarSlot.middle, Offset(side, (size.height - middle.height) / 2));
    positionChild(_PlayerBarSlot.right, Offset(size.width - right.width, (size.height - right.height) / 2));
  }

  @override
  bool shouldRelayout(_PlayerBarLayout oldDelegate) => false;
}

/// Two texts on a line with [separator] between them, as the artist and the album under the player bar's title: each
/// whole while both fit; else the shorter one whole when it needs less than half the line, the other cut to the rest;
/// else half each.
class _SharedLine extends MultiChildRenderObjectWidget {
  _SharedLine({required Widget first, required Widget separator, required Widget second})
    : super(children: [first, separator, second]);

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSharedLine();
}

class _SharedLineParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderSharedLine extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SharedLineParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SharedLineParentData> {
  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SharedLineParentData) child.parentData = _SharedLineParentData();
  }

  @override
  void performLayout() {
    final first = firstChild!, separator = childAfter(first)!, second = childAfter(separator)!;
    double width(RenderBox child) => child.getDryLayout(const BoxConstraints()).width;
    separator.layout(BoxConstraints(maxWidth: constraints.maxWidth), parentUsesSize: true);
    final room = math.max(0.0, constraints.maxWidth - separator.size.width);
    final (wanted, other) = (width(first), width(second));
    final half = room / 2;
    final firstWidth = wanted + other <= room || wanted <= half ? wanted : (other <= half ? room - other : half);
    first.layout(BoxConstraints(maxWidth: math.min(firstWidth, room)), parentUsesSize: true);
    second.layout(BoxConstraints(maxWidth: room - first.size.width), parentUsesSize: true);
    final children = [first, separator, second];
    final height = children.map((child) => child.size.height).reduce(math.max);
    var x = 0.0;
    for (final child in children) {
      (child.parentData! as _SharedLineParentData).offset = Offset(x, (height - child.size.height) / 2);
      x += child.size.width;
    }
    size = constraints.constrain(Size(x, height));
  }

  @override
  void paint(PaintingContext context, Offset offset) => defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// The cover of the current track, which opens and closes the queue: a dark veil with a chevron under the mouse or the
/// keyboard's focus (and while the queue is open), a small chevron at its foot on a touch screen, and a glow of the
/// accent while a track plays. It holds still.
class _QueueCover extends StatelessWidget {
  const _QueueCover();

  // It follows the player itself: as a const child it isn't rebuilt with the bar around it.
  @override
  Widget build(BuildContext context) =>
      ListenableBuilder(listenable: context.vm.player, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final player = context.vm.player;
    final colors = context.colors;
    final open = player.isQueueOpen;
    return Tooltip(
      message: context.tr('TipQueueToggle'),
      // A remote's arrows and the keyboard reach it too: the queue opens nowhere else on a wide screen. Queued music lands
      // on it.
      child: CoverFlightLanding(
        radius: Radii.medium,
        child: Pressable(
          onPressed: player.toggleQueue,
          builder: (context, lit) => AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(Radii.medium),
              boxShadow: [
                BoxShadow(
                  color: player.isPlaying ? colors.accent.withValues(alpha: 0.4) : colors.palette.shadow,
                  blurRadius: 18,
                  spreadRadius: -4,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(path: player.currentTrack?.coverArtPath, radius: 0),
                // At rest a shade at the cover's foot, under the arrow there; under the mouse, and while the queue is
                // open, a veil over all of it.
                AnimatedOpacity(
                  opacity: lit || open ? 0 : 1,
                  duration: const Duration(milliseconds: 180),
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x00000000), Color(0x8C000000)],
                        stops: [0.45, 1],
                      ),
                    ),
                  ),
                ),
                AnimatedOpacity(
                  opacity: lit ? 1 : (open ? 0.85 : 0),
                  duration: const Duration(milliseconds: 180),
                  child: const ColoredBox(color: Color(0x8C000000)),
                ),
                // One arrow, so the queue and the lyrics are found without the mouse: small at the foot, it slides up to
                // the middle and grows under the mouse, and turns down while they are open.
                AnimatedAlign(
                  alignment: lit || open ? Alignment.center : Alignment.bottomCenter,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: lit || open ? 26 : 18),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    builder: (context, size, _) => AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 250),
                      curve: Curves.easeOutCubic,
                      child: Icon(Icons.keyboard_arrow_up_rounded, size: size, color: Colors.white),
                    ),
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
