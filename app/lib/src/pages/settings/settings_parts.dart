// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/page_parts.dart';
import '../../widgets/buttons.dart';

/// A card of Settings: its [title] and what it holds ([children]). On a phone each folds, its title alone (with a
/// chevron) until it is tapped, so that the page is a short list of them; all start folded. A card stays as it was
/// left while the app runs. On a wider screen every card is open.
class SettingsCard extends StatefulWidget {
  const SettingsCard({
    super.key,
    required this.title,
    required this.children,
    this.crossAxisAlignment = CrossAxisAlignment.stretch,
  });

  final CardTitle title;
  final List<Widget> children;
  final CrossAxisAlignment crossAxisAlignment;

  /// The cards open on a phone, by their icon (each card has its own).
  static final Set<IconData> _open = {};

  @override
  State<SettingsCard> createState() => _SettingsCardState();
}

class _SettingsCardState extends State<SettingsCard> {
  /// Whether a finger is on the title: its chevron lights, rather than the whole row.
  bool _pressed = false;

  // Painted on its own: a focus or a switch moving in one card doesn't draw the others again.
  @override
  Widget build(BuildContext context) => RepaintBoundary(child: _card(context));

  Widget _card(BuildContext context) {
    final title = widget.title;
    if (!PhoneChrome.isPhone(context)) {
      return GlassCard(
        opaque: true,
        child: Column(crossAxisAlignment: widget.crossAxisAlignment, children: [title, ...widget.children]),
      );
    }
    final open = SettingsCard._open.contains(title.icon);
    final colors = context.colors;
    return GlassCard(
      opaque: true,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: widget.crossAxisAlignment,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(Radii.medium),
              splashFactory: NoSplash.splashFactory,
              highlightColor: Colors.transparent,
              onHighlightChanged: (pressed) => setState(() => _pressed = pressed),
              onTap: () => setState(() {
                if (!SettingsCard._open.remove(title.icon)) SettingsCard._open.add(title.icon);
              }),
              child: CardTitle(
                icon: title.icon,
                title: title.title,
                subtitle: title.subtitle,
                bottom: open ? 12 : 0,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Cut short (a status badge) rather than pushed off a narrow screen with a large font.
                    if (title.trailing case final trailing?) Flexible(child: trailing),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _pressed ? colors.surface2 : Colors.transparent,
                      ),
                      child: AnimatedRotation(
                        turns: open ? 0.5 : 0,
                        duration: const Duration(milliseconds: 220),
                        child: Icon(Icons.expand_more_rounded, color: colors.textMuted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (open) ...widget.children,
          ],
        ),
      ),
    );
  }
}

class CardTitle extends StatelessWidget {
  const CardTitle({super.key, required this.icon, required this.title, this.subtitle, this.trailing, this.bottom = 12});

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// The room under it, before what the card holds.
  final double bottom;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(Radii.medium),
                border: Border.all(color: colors.accent.withValues(alpha: 0.25)),
              ),
              child: Icon(icon, color: colors.accent, size: 20),
            ),
            const SizedBox(width: Gaps.medium),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      // A phone's is a row of a list, beside its badge and its chevron.
                      fontSize: PhoneChrome.isPhone(context) ? FontSizes.large : FontSizes.title,
                      letterSpacing: -0.2,
                      fontWeight: FontWeight.w800,
                      color: colors.textMain,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
                    ),
                ],
              ),
            ),
            // At its own width at the right end, but never more than its share: a long status badge is cut short there
            // rather than pushed off a narrow screen with a large font, or into the title's words.
            if (trailing case final trailing?)
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: math.min(180, constraints.maxWidth * 0.42)),
                child: trailing,
              ),
          ],
        ),
      ),
    );
  }
}

class StatusLine extends StatelessWidget {
  const StatusLine(this.text, {super.key, this.isError = false});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        text,
        style: TextStyle(fontSize: FontSizes.small, color: isError ? colors.danger : colors.textMuted),
      ),
    );
  }
}

/// A setting's name with what it does under it; dimmed while it can't be changed.
class SettingText extends StatelessWidget {
  const SettingText({super.key, required this.title, required this.hint, this.enabled = true});

  final String title;
  final String hint;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: FontSizes.name,
            fontWeight: FontWeight.w600,
            color: enabled ? colors.textMain : colors.textMuted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          hint,
          style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
        ),
      ],
    );
  }
}

/// A setting that is on or off, its switch at the right end. Without [onChanged] it can't be changed now.
class SwitchRow extends StatelessWidget {
  const SwitchRow({super.key, required this.title, required this.hint, required this.value, required this.onChanged});

  final String title;
  final String hint;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: SettingText(title: title, hint: hint, enabled: onChanged != null),
      ),
      const SizedBox(width: Gaps.large),
      Switch(value: value, onChanged: onChanged),
    ],
  );
}

/// One of a few options, side by side as pills: the one that is [selected] filled. Without [onChanged] they can't be
/// changed now.
class Choices<T> extends StatelessWidget {
  const Choices(this.options, {super.key, required this.selected, required this.onChanged});

  /// Each with its text.
  final List<(T, String)> options;
  final T? selected;
  final ValueChanged<T>? onChanged;

  static const ButtonStyle _style = ButtonStyle(
    minimumSize: WidgetStatePropertyAll(Size(0, 32)),
    padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Gaps.small),
    child: Wrap(
      spacing: Gaps.small,
      runSpacing: Gaps.small,
      children: [
        for (final (option, label) in options)
          if (option == selected)
            PressShrink(
              child: FilledButton(style: _style, onPressed: _choose(option), child: Text(label)),
            )
          else
            OutlinedButton(style: _style, onPressed: _choose(option), child: Text(label)),
      ],
    ),
  );

  VoidCallback? _choose(T option) => switch (onChanged) {
    final onChanged? => () => onChanged(option),
    null => null,
  };
}

/// Between a card's settings.
const Widget settingGap = SizedBox(height: Gaps.large);

/// Between a card's parts.
class CardDivider extends StatelessWidget {
  const CardDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: Gaps.large),
    child: Divider(color: context.colors.glassBorder, height: 1),
  );
}

/// A text field with its buttons, which take the field's height: side by side while the field keeps room for a path
/// next to them, otherwise under the field, at its right end.
class FieldRow extends StatelessWidget {
  const FieldRow({super.key, required this.field, required this.actions});

  final Widget field;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      // About 140 px per button, and at least 280 for the field.
      if (constraints.maxWidth < 280 + 140 * actions.length) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field,
            const SizedBox(height: Gaps.medium),
            Wrap(alignment: WrapAlignment.end, spacing: 10, runSpacing: 8, children: actions),
          ],
        );
      }
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: field),
            for (final action in actions) ...[const SizedBox(width: Gaps.medium), action],
          ],
        ),
      );
    },
  );
}
