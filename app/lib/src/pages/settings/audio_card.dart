// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../platform.dart';
import '../../theme/app_theme.dart';
import '../../theme/palette.dart';
import '../../view_models/main_view_model.dart';
import 'settings_parts.dart';

/// The streaming qualities, best first, with their names.
const _qualities = [
  (StreamingQuality.original, 'StreamingOriginal'),
  (StreamingQuality.high, 'StreamingHigh'),
  (StreamingQuality.normal, 'StreamingNormal'),
  (StreamingQuality.dataSaver, 'StreamingDataSaver'),
];

/// The audio settings: the output device, its switches, the qualities and the equalizer.
class AudioCard extends StatelessWidget {
  const AudioCard({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final audio = vm.audioSettings;
    final colors = context.colors;
    final palette = colors.palette;

    return ListenableBuilder(
      listenable: Listenable.merge([vm, audio]),
      builder: (context, _) {
        final devices = audio.availableDevices;
        final tizen = AppPlatform.current.isTizen;
        final qualities = [for (final (quality, key) in _qualities) (quality, context.tr(key))];
        Widget label(String text) => Text(
          text,
          style: TextStyle(fontSize: FontSizes.small, fontWeight: FontWeight.w600, color: colors.textMuted),
        );

        Widget mode(
          String badgeText,
          QualityTier tier,
          String description,
          bool value,
          bool available,
          ValueChanged<bool> onChanged,
        ) {
          final fg = MedalColors.fg(tier);
          final border = value ? fg.withValues(alpha: 0.6) : colors.glassBorder;
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: BorderRadius.circular(Radii.small),
              border: Border.all(color: border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    // In a narrow card with a large font the tag shrinks to the room beside the switch.
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: MedalColors.bg(tier),
                              border: Border.all(color: MedalColors.border(tier)),
                              borderRadius: BorderRadius.circular(Radii.tag),
                            ),
                            child: Text(
                              badgeText,
                              style: TextStyle(
                                color: fg,
                                fontSize: FontSizes.tag,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Switch(value: value, activeTrackColor: fg, onChanged: available ? onChanged : null),
                  ],
                ),
                const SizedBox(height: Gaps.small),
                Text(
                  description,
                  style: TextStyle(fontSize: FontSizes.small, height: 1.35, color: colors.textMuted),
                ),
                if (!available) ...[
                  const SizedBox(height: 6),
                  Text(
                    context.tr('ExclusiveUnavailable'),
                    style: TextStyle(fontSize: FontSizes.tag, color: palette.warning),
                  ),
                ],
              ],
            ),
          );
        }

        return SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          title: CardTitle(
            icon: Icons.volume_up_rounded,
            title: context.tr('SettingsAudioSection'),
            trailing: audio.hasDeviceChoice
                ? IconButton(
                    tooltip: context.tr('Refresh'),
                    onPressed: audio.refreshDevices,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                  )
                : null,
          ),
          children: [
            // The Tizen TV's player starts each track on its own and reads no ReplayGain tags.
            if (!tizen) ...[
              SwitchRow(
                title: context.tr('SettingsGapless'),
                hint: context.tr('SettingsGaplessHint'),
                value: vm.isGaplessEnabled,
                onChanged: (v) => vm.isGaplessEnabled = v,
              ),
              const SizedBox(height: Gaps.large),
              SwitchRow(
                title: context.tr('SettingsAutoplay'),
                hint: context.tr('SettingsAutoplayHint'),
                value: vm.isAutoplayEnabled,
                onChanged: (v) => vm.isAutoplayEnabled = v,
              ),
              const SizedBox(height: Gaps.large),
              SettingText(
                title: context.tr('SettingsNormalization'),
                hint: context.tr('SettingsNormalizationHint'),
                enabled: !audio.isBitPerfect,
              ),
              Choices<VolumeNormalization>(
                [
                  (VolumeNormalization.off, context.tr('NormalizationOff')),
                  (VolumeNormalization.track, context.tr('NormalizationTrack')),
                  (VolumeNormalization.album, context.tr('NormalizationAlbum')),
                ],
                selected: vm.normalization,
                // Bit-perfect output is never normalized.
                onChanged: audio.isBitPerfect ? null : (mode) => vm.normalization = mode,
              ),
              const SizedBox(height: Gaps.large),
              SwitchRow(
                title: context.tr('SettingsEqualizer'),
                hint: context.tr('SettingsEqualizerHint'),
                value: vm.isEqualizerOn,
                // Bit-perfect output never filters.
                onChanged: audio.isBitPerfect ? null : (v) => vm.isEqualizerOn = v,
              ),
              if (vm.isEqualizerOn && !audio.isBitPerfect) ...[
                const SizedBox(height: Gaps.medium),
                _EqualizerSliders(vm: vm),
                Choices(
                  [
                    for (final (preset, key) in const [
                      ('flat', 'EqualizerFlat'),
                      ('bass', 'EqualizerBass'),
                      ('treble', 'EqualizerTreble'),
                      ('vocal', 'EqualizerVocal'),
                    ])
                      (preset, context.tr(key)),
                  ],
                  selected: Equalizer.presets.entries
                      .where((preset) => vm.equalizer == Equalizer.fromGains(preset.value))
                      .firstOrNull
                      ?.key,
                  onChanged: vm.setEqualizerPreset,
                ),
              ],
              const SizedBox(height: Gaps.large),
              SettingText(
                title: context.tr('SettingsStreamingQuality'),
                hint: context.tr('SettingsStreamingQualityHint'),
              ),
              if (!vm.session.serverConverts)
                Text(
                  context.tr('StreamingNoConversion'),
                  style: TextStyle(fontSize: FontSizes.small, color: palette.warning),
                ),
              // A phone has one quality for Wi-Fi and one for mobile data.
              if (vm.hasMobileData) ...[const SizedBox(height: Gaps.medium), label(context.tr('StreamingOnWifi'))],
              Choices<StreamingQuality>(
                qualities,
                selected: vm.streamingQuality,
                // Bit-perfect output plays the file.
                onChanged: audio.isBitPerfect ? null : (quality) => vm.streamingQuality = quality,
              ),
              if (vm.hasMobileData) ...[
                const SizedBox(height: Gaps.medium),
                label(context.tr('StreamingOnMobileData')),
                Choices(
                  qualities,
                  selected: vm.mobileStreamingQuality,
                  onChanged: (quality) => vm.mobileStreamingQuality = quality,
                ),
              ],
            ],
            if (audio.hasDeviceChoice) ...[
              if (!tizen) const CardDivider(),
              label(context.tr('OutputDevice')),
              const SizedBox(height: Gaps.small),
              DropdownButtonFormField<String>(
                initialValue: devices.any((d) => d.id == audio.selectedDevice?.id) ? audio.selectedDevice?.id : null,
                isExpanded: true,
                items: [
                  for (final d in devices)
                    DropdownMenuItem(
                      value: d.id,
                      child: Row(
                        children: [
                          Icon(Icons.speaker_outlined, size: 16, color: colors.textMain),
                          const SizedBox(width: Gaps.medium),
                          Flexible(
                            child: Text(
                              d.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: FontSizes.large, fontWeight: FontWeight.w500),
                            ),
                          ),
                          if (d.driverType.isNotEmpty) ...[
                            const SizedBox(width: Gaps.medium),
                            Flexible(
                              child: Text(
                                '[${d.driverType}]',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: FontSizes.caption, color: colors.textMuted),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                onChanged: (id) => audio.selectDevice(devices.where((d) => d.id == id).firstOrNull),
              ),
              const SizedBox(height: Gaps.small),
              Text(
                audio.hardwareStatusText,
                style: TextStyle(fontSize: FontSizes.small, color: colors.textMuted),
              ),

              const CardDivider(),

              LayoutBuilder(
                builder: (context, constraints) {
                  final exclusive = mode(
                    'EXCLUSIVE',
                    QualityTier.silver,
                    context.tr('ExclusiveDescription'),
                    audio.isExclusiveMode,
                    audio.isExclusiveAvailable,
                    audio.setExclusiveMode,
                  );
                  final bitPerfect = mode(
                    'BIT-PERFECT',
                    QualityTier.gold,
                    context.tr('BitPerfectDescription'),
                    audio.isBitPerfect,
                    audio.isBitPerfectAvailable,
                    audio.setBitPerfect,
                  );
                  if (constraints.maxWidth < 420) {
                    return Column(
                      children: [
                        exclusive,
                        const SizedBox(height: Gaps.medium),
                        bitPerfect,
                      ],
                    );
                  }
                  // As tall as each other, whatever they say.
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: exclusive),
                        const SizedBox(width: Gaps.medium),
                        Expanded(child: bitPerfect),
                      ],
                    ),
                  );
                },
              ),
            ],

            const CardDivider(),

            label(context.tr('SignalPath')),
            const SizedBox(height: Gaps.small),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: colors.surface1, borderRadius: BorderRadius.circular(Radii.small)),
              child: Text(
                audio.signalPath,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['JetBrains Mono', 'Consolas', 'DejaVu Sans Mono', 'Courier New'],
                  fontSize: FontSizes.small,
                  height: 18 / 11.5,
                  color: palette.success,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The ten bands of the equalizer, a slider each, low frequencies on the left.
class _EqualizerSliders extends StatelessWidget {
  const _EqualizerSliders({required this.vm});

  final MainViewModel vm;

  static String _label(int hertz) => hertz >= 1000 ? '${hertz ~/ 1000}k' : '$hertz';

  static String _gain(double db) =>
      db.abs() < 0.05 ? '0' : '${db > 0 ? '+' : ''}${db.toStringAsFixed(db % 1 == 0 ? 0 : 1)}';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final gains = vm.equalizer.gains;
    const small = 10.0;
    return Row(
      children: [
        for (var i = 0; i < Equalizer.frequencies.length; i++)
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _gain(gains[i]),
                  style: TextStyle(fontSize: small, color: colors.textMuted),
                ),
                SizedBox(
                  height: 130,
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: Slider(
                      min: -Equalizer.maxGainDb,
                      max: Equalizer.maxGainDb,
                      divisions: (Equalizer.maxGainDb * 4).round(),
                      value: gains[i].clamp(-Equalizer.maxGainDb, Equalizer.maxGainDb),
                      semanticFormatterCallback: (v) => '${_label(Equalizer.frequencies[i])} Hz ${_gain(v)} dB',
                      onChanged: (v) => vm.setEqualizerBand(i, v, save: false),
                      onChangeEnd: (v) => vm.setEqualizerBand(i, v),
                    ),
                  ),
                ),
                Text(
                  _label(Equalizer.frequencies[i]),
                  style: TextStyle(fontSize: small, color: colors.textMuted),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
