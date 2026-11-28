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

import 'package:flauncher/models/category.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/widgets/app_card.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:provider/provider.dart';

/// Translucent dock showing the apps of the dock category, reusing [AppCard] so
/// long-press menus and reordering keep working.
class AppDock extends StatelessWidget {
  static const double cardHeight = 54;

  final Category? category;

  const AppDock({super.key, required this.category});

  @override
  Widget build(BuildContext context) {
    final Category? category = this.category;

    return RepaintBoundary(
      child: GlassPanel(
        borderRadius: 22,
        child: SizedBox(
          height: cardHeight + 36,
          child: category == null || category.applications.isEmpty
              ? Center(
                  child: Text(AppLocalizations.of(context)!.dockEmpty,
                    style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 13)),
                )
              : ListView.builder(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
                  itemCount: category.applications.length,
                  itemBuilder: (context, index) => Padding(
                    key: Key(category.applications[index].packageName),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: RepaintBoundary(
                      child: AppCard(
                        category: category,
                        application: category.applications[index],
                        autofocus: index == 0,
                        onMove: (direction) => _onMove(context, category, direction, index),
                        onMoveEnd: () => context.read<AppsService>().saveApplicationOrderInCategory(category),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  void _onMove(BuildContext context, Category category, AxisDirection direction, int index) {
    int newIndex;
    if (direction == AxisDirection.right && index < category.applications.length - 1) {
      newIndex = index + 1;
    } else if (direction == AxisDirection.left && index > 0) {
      newIndex = index - 1;
    } else {
      return;
    }
    context.read<AppsService>().reorderApplication(category, index, newIndex);
  }
}
