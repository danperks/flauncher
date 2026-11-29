/*
 * FLauncher
 * Copyright (C) 2021  Oscar Rojas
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
import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../widgets/settings/back_button_actions.dart';
import 'apps_service.dart';

class LauncherState extends ChangeNotifier
{
  bool _isDefaultLauncher;
  bool _launcherVisible;
  bool _disposed = false;

  bool  get isDefaultLauncher => _isDefaultLauncher;
  bool  get launcherVisible => _launcherVisible;

  LauncherState() : _isDefaultLauncher = false, _launcherVisible = true;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void toggleLauncherVisibility() {
    _launcherVisible = !_launcherVisible;
    notifyListeners();
  }

  Future<void> refresh(AppsService appsService) async {
    _isDefaultLauncher = await appsService.isDefaultLauncher();
    if (!_disposed) {
      notifyListeners();
    }
  }

  void handleBackNavigation(BuildContext context) {
    AppsService appsService = context.read<AppsService>();
    SettingsService settingsService = context.read<SettingsService>();

    refresh(appsService);

    if (!_launcherVisible) {
      toggleLauncherVisibility();
      return;
    }

    String action = settingsService.backButtonAction;
    switch (action) {
      case BACK_BUTTON_ACTION_CLOCK:
        toggleLauncherVisibility();
        break;
      case BACK_BUTTON_ACTION_SCREENSAVER:
        appsService.startAmbientMode();
        break;
      case BACK_BUTTON_ACTION_NOTHING:
      default:
        break;
    }
  }
}