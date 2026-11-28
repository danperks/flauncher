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
import 'package:flauncher/widgets/home/search_modal.dart';
import 'package:flauncher/widgets/network_widget.dart';
import 'package:flauncher/widgets/settings/settings_panel.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Compact top-right card with the clock, date, search button, and vertically
/// stacked network indicator and settings button.
class GlassClockCard extends StatelessWidget {
  static const String _dateFormat = "EEE, MMMM d";

  final FocusNode settingsFocusNode;
  final FocusNode? searchFocusNode;
  final VoidCallback? onSearch;

  const GlassClockCard({
    super.key,
    required this.settingsFocusNode,
    this.searchFocusNode,
    this.onSearch,
  });

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: GlassPanel(
      borderRadius: 16,
      padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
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
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (settings.showTime)
                  DateTimeWidget(
                    settings.timeFormat,
                    key: ValueKey(settings.timeFormat),
                    textStyle: const TextStyle(
                      fontSize: 30,
                      height: 1.05,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.4,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                if (settings.showDate)
                  DateTimeWidget(
                    _dateFormat,
                    updateInterval: const Duration(minutes: 1),
                    textStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withOpacity(0.82),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(width: 1, height: 38, color: Colors.white.withOpacity(0.14)),
          const SizedBox(width: 8),
          FocusGlow(
            key: const Key("clock-search-button"),
            focusNode: searchFocusNode,
            focusedScale: 1.15,
            onActivate: onSearch ?? () => showSearchModal(context),
            builder: (context, focused) => AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: focused ? Colors.white : Colors.white.withOpacity(0.08),
              ),
              child: Icon(
                Icons.search_rounded,
                size: 18,
                color: focused ? Colors.black : Colors.white.withOpacity(0.88),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(2),
                child: IconTheme(
                  data: IconThemeData(size: 16, color: Colors.white.withOpacity(0.85)),
                  child: const NetworkWidget(),
                ),
              ),
              const SizedBox(height: 2),
              FocusGlow(
                focusNode: settingsFocusNode,
                focusedScale: 1.15,
                onActivate: () => showDialog(context: context, builder: (_) => const SettingsPanel()),
                builder: (context, focused) => AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: focused ? Colors.white : Colors.transparent,
                  ),
                  child: Icon(
                    Icons.settings_outlined,
                    size: 17,
                    color: focused ? Colors.black : Colors.white.withOpacity(0.85),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
