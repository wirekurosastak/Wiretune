// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../platform.dart';
import '../../theme/app_theme.dart';
import '../wide_layout.dart';

/// The small dot of the status line, slowly fading in and out while music plays, as the logo breathes; a steady one
/// otherwise and off a computer ([AppPlatform.movesWithMusic]), so that an idle window draws nothing.
class _PulsingDot extends StatefulWidget {
  const _PulsingDot({required this.color, required this.size, required this.pulsing});

  final Color color;
  final double size;
  final bool pulsing;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    _animate();
  }

  @override
  void didUpdateWidget(_PulsingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    _animate();
  }

  void _animate() {
    final pulse = widget.pulsing && AppPlatform.current.movesWithMusic;
    if (pulse && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!pulse && _controller.isAnimating) {
      // Back to full, then still.
      _controller.animateTo(1, duration: const Duration(milliseconds: 300));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.3, end: 1.0).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
    child: Container(
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.color,
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: widget.color.withValues(alpha: 0.7), blurRadius: widget.size)],
      ),
    ),
  );
}

class WideStatusLine extends StatelessWidget {
  const WideStatusLine({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final colors = context.colors;
    final compact = MediaQuery.sizeOf(context).width < WideLayout.compactWidth;
    return SizedBox(
      height: 30,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: ListenableBuilder(
          listenable: vm.player,
          builder: (context, _) => Row(
            children: [
              if (vm.player.hasError) ...[
                Icon(Icons.error_outline_rounded, size: 14, color: colors.danger),
                const SizedBox(width: Gaps.small),
                Expanded(
                  child: Text(
                    vm.player.errorMessage!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: FontSizes.caption, fontWeight: FontWeight.w600, color: colors.danger),
                  ),
                ),
                Tooltip(
                  message: context.tr('TipDismissError'),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: vm.player.dismissError,
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: Icon(Icons.close_rounded, size: 12, color: colors.textMuted),
                    ),
                  ),
                ),
              ] else ...[
                _PulsingDot(color: colors.palette.success, size: 6, pulsing: vm.player.isPlaying),
                const SizedBox(width: Gaps.small),
                Expanded(
                  child: Text(
                    vm.statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: FontSizes.caption, fontWeight: FontWeight.w600, color: colors.textMuted),
                  ),
                ),
              ],
              if (!compact) ...[
                const SizedBox(width: Gaps.large),
                Text(
                  vm.rightFooterStatusText,
                  style: TextStyle(fontSize: FontSizes.caption, color: colors.textMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
