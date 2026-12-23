// Copyright (C) 2026 wirekurosastak. Licensed under the GNU AGPL v3 with the additional terms in NOTICE.md.
// SPDX-License-Identifier: AGPL-3.0-only

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app_scope.dart';
import '../../localization.dart';
import '../../theme/app_theme.dart';
import '../../view_models/settings_view_models.dart';
import '../../widgets/dialogs.dart';
import '../../widgets/page_parts.dart';
import '../../widgets/buttons.dart';
import 'settings_parts.dart';

/// A music folder: the server's ([onServer], for its administrator) or this device's.
class LibraryCard extends StatefulWidget {
  const LibraryCard({super.key, required this.onServer});

  final bool onServer;

  @override
  State<LibraryCard> createState() => _LibraryCardState();
}

class _LibraryCardState extends State<LibraryCard> {
  late final TextEditingController _serverFolder;
  late final TextEditingController _localPath;
  String _lastLoadedServerFolder = '';

  @override
  void initState() {
    super.initState();
    final server = context.vm.serverSettings;
    _serverFolder = TextEditingController(text: server.serverFolder);
    _localPath = TextEditingController(text: server.localFolder);
    _lastLoadedServerFolder = server.serverFolder;
    // The folder, and what is wrong with it, as they are now (a drive may have gone since the sign-in); after the
    // frame, as loading tells the listeners at once. It does nothing for anyone but an administrator.
    if (widget.onServer) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.vm.serverSettings.loadServerFolder();
      });
    }
  }

  @override
  void dispose() {
    _serverFolder.dispose();
    _localPath.dispose();
    super.dispose();
  }

  /// Saves the server's music folder; first asks, since every account's library changes with it.
  Future<void> _saveServerFolder(ServerSettingsViewModel server) async {
    server.serverFolder = _serverFolder.text;
    if (server.serverFolderChanged && server.serverFolder.trim().isNotEmpty) {
      final confirmed = await confirmAction(
        context,
        title: context.tr('ServerFolderConfirm'),
        message: context.trf('ServerFolderConfirmHint', [server.serverFolder.trim()]),
        confirmLabel: context.tr('SaveFolder'),
      );
      if (!confirmed) return;
    }
    await server.saveServerFolder();
  }

  Future<void> _browseLocal(ServerSettingsViewModel server) async {
    final chosen = await FilePicker.getDirectoryPath(initialDirectory: server.localFolder);
    if (chosen == null) return;
    _localPath.text = chosen;
    server.localFolder = chosen;
  }

  @override
  Widget build(BuildContext context) {
    final server = context.vm.serverSettings;

    return ListenableBuilder(
      listenable: server,
      builder: (context, _) {
        if (server.serverFolder != _lastLoadedServerFolder) {
          _lastLoadedServerFolder = server.serverFolder;
          _serverFolder.text = server.serverFolder;
        }
        if (server.localFolder != _localPath.text) {
          _localPath.text = server.localFolder;
        }

        return SettingsCard(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          title: widget.onServer
              ? CardTitle(icon: Icons.library_music_outlined, title: context.tr('SettingsLibrarySection'))
              : CardTitle(icon: Icons.folder_outlined, title: context.tr('LocalFolder')),
          children: [
            if (widget.onServer) ...[
              SectionLabel(context.tr('ServerFolderLabel'), padding: const EdgeInsets.fromLTRB(0, 4, 0, 10)),
              FieldRow(
                field: TextField(
                  controller: _serverFolder,
                  decoration: InputDecoration(
                    hintText: context.tr('ServerFolderPlaceholder'),
                    prefixIcon: const Icon(Icons.folder_outlined, size: 18),
                  ),
                  onChanged: (v) => server.serverFolder = v,
                  onSubmitted: (_) => _saveServerFolder(server),
                ),

                actions: [
                  Tooltip(
                    message: context.tr('TipReindex'),
                    child: OutlinedButton.icon(
                      onPressed: server.canReindexServer ? server.reindexServer : null,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(context.tr('Reindex')),
                    ),
                  ),
                  PressShrink(
                    child: FilledButton.icon(
                      onPressed: server.isUpdatingServerConfig ? null : () => _saveServerFolder(server),
                      icon: const Icon(Icons.save_rounded, size: 18),
                      label: Text(context.tr('SaveFolder')),
                    ),
                  ),
                ],
              ),
              // Under the row, not in the field: the buttons beside it are as tall as the field alone.
              StatusLine(context.tr('ServerFolderHelper')),
              StatusLine(server.serverFolderProblem, isError: true),
              StatusLine(server.serverFolderMessage, isError: server.serverFolderIsError),
              const SizedBox(height: Gaps.medium),
              SwitchRow(
                title: context.tr('LookUpOnline'),
                hint: context.tr('LookUpOnlineHint'),
                value: server.lookUpOnline,
                onChanged: server.setLookUpOnline,
              ),
            ],

            if (!widget.onServer) ...[
              FieldRow(
                field: TextField(
                  controller: _localPath,
                  decoration: InputDecoration(
                    hintText: context.tr('LocalFolderPlaceholder'),
                    prefixIcon: const Icon(Icons.folder_outlined, size: 18),
                  ),
                  onChanged: (v) => server.localFolder = v,
                  onSubmitted: (_) => server.scanLocalFolder(),
                ),
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => _browseLocal(server),
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(context.tr('Browse')),
                  ),
                  PressShrink(
                    child: FilledButton.icon(
                      onPressed: server.isScanning ? null : server.scanLocalFolder,
                      icon: const Icon(Icons.manage_search_rounded, size: 18),
                      label: Text(context.tr('Scan')),
                    ),
                  ),
                ],
              ),
              if (server.isScanning) ...[
                const SizedBox(height: Gaps.medium),
                LinearProgressIndicator(value: server.scanProgress > 0 ? server.scanProgress / 100 : null),
              ],
              StatusLine(server.localFolderMessage, isError: server.localFolderIsError),
            ],
          ],
        );
      },
    );
  }
}
