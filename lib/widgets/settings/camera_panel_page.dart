/*
 * FLauncher
 * Copyright (C) 2021  Étienne Fesser
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/widgets/rounded_switch_list_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class CameraPanelPage extends StatelessWidget {
  static const String routeName = "camera_panel";

  const CameraPanelPage({super.key});

  @override
  Widget build(BuildContext context) {
    final AppLocalizations localizations = AppLocalizations.of(context)!;
    final SettingsService settingsService = context.watch<SettingsService>();
    final String maskedUrl = maskCameraUrl(settingsService.cameraUrl);
    final String maskedDoorbellUrl = maskCameraUrl(settingsService.doorbellUrl);

    return Column(
      children: [
        Text(localizations.camera, style: Theme.of(context).textTheme.titleLarge),
        const Divider(),
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RoundedSwitchListTile(
                  autofocus: true,
                  value: settingsService.cameraEnabled,
                  onChanged: (value) => settingsService.setCameraEnabled(value),
                  title: Text(localizations.showCameraWidget, style: Theme.of(context).textTheme.bodyMedium),
                  secondary: const Icon(Icons.videocam_outlined),
                ),
                const Divider(),
                TextButton(
                  onPressed: () => _editLabel(context, settingsService),
                  child: Row(
                    children: [
                      const Icon(Icons.label_outline),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(localizations.cameraLabel, style: Theme.of(context).textTheme.bodyMedium),
                            Text(
                              settingsService.cameraLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _editUrl(context, settingsService),
                  child: Row(
                    children: [
                      const Icon(Icons.link),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(localizations.cameraStreamUrl, style: Theme.of(context).textTheme.bodyMedium),
                            Text(
                              maskedUrl.isEmpty ? localizations.cameraNotConfigured : maskedUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
                TextButton(
                  onPressed: () => _editDoorbellLabel(context, settingsService),
                  child: Row(
                    children: [
                      const Icon(Icons.doorbell_outlined),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(localizations.doorbellLabel, style: Theme.of(context).textTheme.bodyMedium),
                            Text(
                              settingsService.doorbellLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _editDoorbellUrl(context, settingsService),
                  child: Row(
                    children: [
                      const Icon(Icons.link),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(localizations.doorbellStreamUrl, style: Theme.of(context).textTheme.bodyMedium),
                            Text(
                              maskedDoorbellUrl.isEmpty ? localizations.cameraNotConfigured : maskedDoorbellUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _editLabel(BuildContext context, SettingsService settingsService) async {
    final AppLocalizations localizations = AppLocalizations.of(context)!;
    final String? updated = await showDialog<String>(
      context: context,
      builder: (_) => _TextValueDialog(
        title: localizations.cameraLabel,
        initialValue: settingsService.cameraLabel,
        hintText: SettingsService.defaultCameraLabel,
      ),
    );
    if (updated != null) {
      await settingsService.setCameraLabel(updated);
    }
  }

  Future<void> _editUrl(BuildContext context, SettingsService settingsService) async {
    final AppLocalizations localizations = AppLocalizations.of(context)!;
    final String? updated = await showDialog<String>(
      context: context,
      builder: (_) => _TextValueDialog(
        title: localizations.cameraStreamUrl,
        initialValue: settingsService.cameraUrl,
        hintText: localizations.cameraUrlPlaceholder,
        allowClear: true,
      ),
    );
    if (updated != null) {
      await settingsService.setCameraUrl(updated);
    }
  }

  Future<void> _editDoorbellLabel(BuildContext context, SettingsService settingsService) async {
    final AppLocalizations localizations = AppLocalizations.of(context)!;
    final String? updated = await showDialog<String>(
      context: context,
      builder: (_) => _TextValueDialog(
        title: localizations.doorbellLabel,
        initialValue: settingsService.doorbellLabel,
        hintText: SettingsService.defaultDoorbellLabel,
      ),
    );
    if (updated != null) {
      await settingsService.setDoorbellLabel(updated);
    }
  }

  Future<void> _editDoorbellUrl(BuildContext context, SettingsService settingsService) async {
    final AppLocalizations localizations = AppLocalizations.of(context)!;
    final String? updated = await showDialog<String>(
      context: context,
      builder: (_) => _TextValueDialog(
        title: localizations.doorbellStreamUrl,
        initialValue: settingsService.doorbellUrl,
        hintText: localizations.cameraUrlPlaceholder,
        allowClear: true,
      ),
    );
    if (updated != null) {
      await settingsService.setDoorbellUrl(updated);
    }
  }
}

/// Masks any embedded credentials (`user:pass@`) when displaying an RTSP URL in Settings.
String maskCameraUrl(String url) {
  final String trimmed = url.trim();
  if (trimmed.isEmpty) {
    return "";
  }
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri != null && uri.userInfo.isNotEmpty) {
    final String port = uri.hasPort ? ":${uri.port}" : "";
    final String query = uri.hasQuery ? "?${uri.query}" : "";
    return "${uri.scheme}://••••@${uri.host}$port${uri.path}$query";
  }
  return trimmed;
}

class _TextValueDialog extends StatefulWidget {
  final String title;
  final String initialValue;
  final String hintText;
  final bool allowClear;

  const _TextValueDialog({
    required this.title,
    required this.initialValue,
    required this.hintText,
    this.allowClear = false,
  });

  @override
  State<_TextValueDialog> createState() => _TextValueDialogState();
}

class _TextValueDialogState extends State<_TextValueDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations localizations = AppLocalizations.of(context)!;

    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(hintText: widget.hintText),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        if (widget.allowClear)
          TextButton(
            onPressed: () => Navigator.of(context).pop(""),
            child: Text(localizations.clear),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(localizations.save),
        ),
      ],
    );
  }
}
