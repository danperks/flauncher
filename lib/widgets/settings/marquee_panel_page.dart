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

import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/widgets/home/hero_marquee.dart';
import 'package:flauncher/widgets/rounded_switch_list_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:provider/provider.dart';

class MarqueePanelPage extends StatelessWidget {
  static const String routeName = "marquee_panel";

  @override
  Widget build(BuildContext context) {
    final AppLocalizations localizations = AppLocalizations.of(context)!;
    final SettingsService settingsService = context.watch<SettingsService>();
    final MarqueeService marqueeService = context.watch<MarqueeService>();
    final Set<String> disabledSources = settingsService.marqueeDisabledSources;

    return Column(
      children: [
        Text(localizations.marquee, style: Theme.of(context).textTheme.titleLarge),
        const Divider(),
        RoundedSwitchListTile(
          autofocus: true,
          value: settingsService.marqueeEnabled,
          onChanged: (value) => settingsService.setMarqueeEnabled(value),
          title: Text(localizations.showMarquee, style: Theme.of(context).textTheme.bodyMedium),
          secondary: const Icon(Icons.view_carousel_outlined),
        ),
        const Divider(),
        Text(localizations.marqueeSources, textAlign: TextAlign.start),
        const SizedBox(height: 8),
        Expanded(
          child: marqueeService.sources.isEmpty
              ? Text(
                  marqueeService.hasPermission ? localizations.marqueeEmptyMessage : localizations.marqueePermissionMessage,
                  style: Theme.of(context).textTheme.bodySmall,
                )
              : ListView(
                  children: marqueeService.sources.map((source) => RoundedSwitchListTile(
                    value: !disabledSources.contains(source.id),
                    onChanged: (value) => settingsService.setMarqueeSourceEnabled(source.id, value),
                    title: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_sourceTitle(context, source), style: Theme.of(context).textTheme.bodyMedium),
                        Text(localizations.marqueeSourceItems(source.programCount),
                          style: Theme.of(context).textTheme.bodySmall),
                      ],
                    ),
                    secondary: Icon(source.kind == TvProgramKind.watchNext ? Icons.history : Icons.live_tv),
                  )).toList(),
                ),
        ),
      ],
    );
  }

  String _sourceTitle(BuildContext context, MarqueeSource source) {
    final String appName = appNameFor(context, source.packageName, fallback: source.channelName);
    if (source.kind == TvProgramKind.watchNext) {
      return "$appName · ${AppLocalizations.of(context)!.watchNext}";
    }
    final String? channelName = source.channelName;
    return channelName == null || channelName.isEmpty || channelName == appName ? appName : "$appName · $channelName";
  }
}
