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
import 'package:flauncher/widgets/date_time_widget.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flauncher/widgets/network_widget.dart';
import 'package:flauncher/widgets/settings/settings_panel.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Top-right card with the clock, date, network status and the settings button.
/// The status bar settings decide whether the time and date are shown.
class GlassClockCard extends StatelessWidget {
  static const String _dateFormat = "EEE, MMMM d";

  final FocusNode settingsFocusNode;

  const GlassClockCard({super.key, required this.settingsFocusNode});

  @override
  Widget build(BuildContext context) => GlassPanel(
    padding: const EdgeInsets.fromLTRB(24, 12, 12, 12),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Selector<SettingsService, ({bool showTime, bool showDate, String timeFormat})>(
          selector: (_, settings) => (
            showTime: settings.showTimeInStatusBar,
            showDate: settings.showDateInStatusBar,
            timeFormat: settings.timeFormat,
          ),
          builder: (_, settings, __) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (settings.showTime)
                DateTimeWidget(
                  settings.timeFormat,
                  key: ValueKey(settings.timeFormat),
                  textStyle: const TextStyle(
                    fontSize: 44,
                    height: 1.05,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.5,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              if (settings.showDate)
                DateTimeWidget(
                  _dateFormat,
                  updateInterval: const Duration(minutes: 1),
                  textStyle: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: Colors.white.withOpacity(0.85)),
                ),
            ],
          ),
        ),
        const SizedBox(width: 18),
        Container(width: 1, height: 52, color: Colors.white.withOpacity(0.14)),
        const SizedBox(width: 12),
        IconTheme(
          data: IconThemeData(size: 18, color: Colors.white.withOpacity(0.85)),
          child: const NetworkWidget(),
        ),
        const SizedBox(width: 6),
        FocusGlow(
          focusNode: settingsFocusNode,
          focusedScale: 1.12,
          onActivate: () => showDialog(context: context, builder: (_) => const SettingsPanel()),
          builder: (context, focused) => AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: focused ? Colors.white : Colors.transparent,
            ),
            child: Icon(Icons.settings_outlined, size: 20, color: focused ? Colors.black : Colors.white.withOpacity(0.85)),
          ),
        ),
      ],
    ),
  );
}
