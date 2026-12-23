// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:flutter/material.dart';
import 'package:wiretune_core/wiretune_core.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../theme/app_theme.dart';
import '../../widgets/devices.dart';
import 'settings_parts.dart';

/// Remote control: whether the account's other players see this one, and the name they show it by.
class RemoteCard extends StatefulWidget {
  const RemoteCard({super.key});

  @override
  State<RemoteCard> createState() => _RemoteCardState();
}

class _RemoteCardState extends State<RemoteCard> {
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: context.vm.deviceName);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.vm;
    final player = vm.player;
    return ListenableBuilder(
      listenable: Listenable.merge([player, vm]),
      // The status follows the session (the view model) and the devices in reach (the player).
      builder: (context, _) {
        return SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.start,
          title: CardTitle(
            icon: Icons.cast_rounded,
            title: context.tr('RemoteControl'),
            subtitle: context.tr('RemoteControlHint'),
            trailing: Switch(value: vm.isRemoteEnabled, onChanged: (value) => vm.isRemoteEnabled = value),
          ),
          children: [
            TextField(
              controller: _name,
              enabled: vm.isRemoteEnabled,
              maxLength: RemoteRules.maxDeviceNameLength,
              decoration: InputDecoration(
                counterText: '',
                labelText: context.tr('DeviceNameLabel'),
                hintText: deviceLabel(context, '', vm.capabilities.kind),
                prefixIcon: Icon(deviceIcon(vm.capabilities.kind), size: 18),
              ),
              onChanged: (value) => vm.deviceName = value,
            ),
            StatusLine(vm.remoteStatus, isError: vm.hasRemoteProblem),
            const SizedBox(height: Gaps.large),
            SettingText(
              title: context.tr('DeviceSharing'),
              hint: context.tr('DeviceSharingHint'),
              enabled: vm.isRemoteEnabled,
            ),
            Choices<DeviceSharing>(
              [
                (DeviceSharing.off, context.tr('DeviceSharingOff')),
                (DeviceSharing.unhidden, context.tr('DeviceSharingUnhidden')),
                (DeviceSharing.any, context.tr('DeviceSharingAny')),
              ],
              selected: vm.deviceSharing,
              onChanged: vm.isRemoteEnabled ? (sharing) => vm.deviceSharing = sharing : null,
            ),
          ],
        );
      },
    );
  }
}
