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

import 'dart:async';

import 'package:flauncher/widgets/settings/back_button_actions.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _appHighlightAnimationEnabledKey = "app_highlight_animation_enabled";
const _appKeyClickEnabledKey = "app_key_click_enabled";
const _autoHideAppBar = "auto_hide_app_bar";
const _gradientUuidKey = "gradient_uuid";
const _backButtonAction = "back_button_action";
const _dateFormat = "date_format";
const _showCategoryTitles = "show_category_titles";
const _showDateInStatusBar = "show_date_in_status_bar";
const _showTimeInStatusBar = "show_time_in_status_bar";
const _timeFormat = "time_format";
const _marqueeEnabled = "marquee_enabled";
const _marqueeDisabledSources = "marquee_disabled_sources";
const _marqueeEnabledSources = "marquee_enabled_sources";
const _cameraEnabled = "camera_enabled";
const _cameraUrl = "camera_url";
const _cameraLabel = "camera_label";
const _doorbellUrl = "doorbell_url";
const _doorbellLabel = "doorbell_label";

class SettingsService extends ChangeNotifier {
  static final defaultDateFormat = "EEEE d";
  static final defaultTimeFormat = "H:mm";
  static const defaultCameraLabel = "Front Door";
  static const defaultDoorbellLabel = "Doorbell";
  final SharedPreferences _sharedPreferences;


  bool get appHighlightAnimationEnabled => _sharedPreferences.getBool(_appHighlightAnimationEnabledKey) ?? true;

  bool get appKeyClickEnabled => _sharedPreferences.getBool(_appKeyClickEnabledKey) ?? true;

  bool get autoHideAppBarEnabled => _sharedPreferences.getBool(_autoHideAppBar) ?? false;

  bool get showCategoryTitles => _sharedPreferences.getBool(_showCategoryTitles) ?? true;

  bool get showDateInStatusBar => _sharedPreferences.getBool(_showDateInStatusBar) ?? true;

  bool get showTimeInStatusBar => _sharedPreferences.getBool(_showTimeInStatusBar) ?? true;

  String? get gradientUuid => _sharedPreferences.getString(_gradientUuidKey);

  String get backButtonAction => _sharedPreferences.getString(_backButtonAction) ?? BACK_BUTTON_ACTION_NOTHING;

  String get dateFormat => _sharedPreferences.getString(_dateFormat) ?? defaultDateFormat;

  String get timeFormat => _sharedPreferences.getString(_timeFormat) ?? defaultTimeFormat;

  bool get marqueeEnabled => _sharedPreferences.getBool(_marqueeEnabled) ?? true;

  bool get cameraEnabled => _sharedPreferences.getBool(_cameraEnabled) ?? true;

  String get cameraUrl => _sharedPreferences.getString(_cameraUrl) ?? "";

  String get cameraLabel {
    final String? value = _sharedPreferences.getString(_cameraLabel);
    if (value == null || value.trim().isEmpty) {
      return defaultCameraLabel;
    }
    return value.trim();
  }

  String get doorbellUrl => _sharedPreferences.getString(_doorbellUrl) ?? "";

  String get doorbellLabel {
    final String? value = _sharedPreferences.getString(_doorbellLabel);
    if (value == null || value.trim().isEmpty) {
      return defaultDoorbellLabel;
    }
    return value.trim();
  }

  bool get showCameraWidget => cameraEnabled && cameraUrl.trim().isNotEmpty;

  Set<String> get marqueeDisabledSources => _sharedPreferences.getStringList(_marqueeDisabledSources)?.toSet() ?? {};

  Set<String> get marqueeEnabledSources => _sharedPreferences.getStringList(_marqueeEnabledSources)?.toSet() ?? {};

  bool isMarqueeSourceEnabled(String sourceId, {bool enabledByDefault = true}) {
    if (marqueeDisabledSources.contains(sourceId)) {
      return false;
    }
    if (marqueeEnabledSources.contains(sourceId)) {
      return true;
    }
    return enabledByDefault;
  }

  SettingsService(
    this._sharedPreferences
  );

  Future<void> set(String key, bool value) async {
    await _sharedPreferences.setBool(key, value);
    notifyListeners();
  }

  Future<void> setAppHighlightAnimationEnabled(bool value) async {
    return set(_appHighlightAnimationEnabledKey, value);
  }

  Future<void> setAppKeyClickEnabled(bool value) async {
    return set(_appKeyClickEnabledKey, value);
  }

  Future<void> setAutoHideAppBarEnabled(bool value) async {
    return set(_autoHideAppBar, value);
  }

  Future<void> setGradientUuid(String value) async {
    await _sharedPreferences.setString(_gradientUuidKey, value);
    notifyListeners();
  }

  Future<void> setBackButtonAction(String value) async {
    await _sharedPreferences.setString(_backButtonAction, value);
    notifyListeners();
  }

  Future<void> setDateTimeFormat(String dateFormatString, String timeFormatString) async {
    await Future.wait([
      _sharedPreferences.setString(_dateFormat, dateFormatString),
      _sharedPreferences.setString(_timeFormat, timeFormatString)
    ]);
    notifyListeners();
  }

  Future<void> setShowCategoryTitles(bool show) async {
    return set(_showCategoryTitles, show);
  }

  Future<void> setShowDateInStatusBar(bool show) async {
    return set(_showDateInStatusBar, show);
  }

  Future<void> setShowTimeInStatusBar(bool show) async {
    return set(_showTimeInStatusBar, show);
  }

  Future<void> setMarqueeEnabled(bool enabled) async {
    return set(_marqueeEnabled, enabled);
  }

  Future<void> setCameraEnabled(bool enabled) async {
    return set(_cameraEnabled, enabled);
  }

  Future<void> setCameraUrl(String url) async {
    await _sharedPreferences.setString(_cameraUrl, url.trim());
    notifyListeners();
  }

  Future<void> setCameraLabel(String label) async {
    await _sharedPreferences.setString(_cameraLabel, label.trim());
    notifyListeners();
  }

  Future<void> setDoorbellUrl(String url) async {
    await _sharedPreferences.setString(_doorbellUrl, url.trim());
    notifyListeners();
  }

  Future<void> setDoorbellLabel(String label) async {
    await _sharedPreferences.setString(_doorbellLabel, label.trim());
    notifyListeners();
  }

  Future<void> reload() async {
    await _sharedPreferences.reload();
    notifyListeners();
  }

  Future<void> setMarqueeSourceEnabled(String sourceId, bool enabled) async {
    final Set<String> disabledSources = marqueeDisabledSources;
    final Set<String> enabledSources = marqueeEnabledSources;
    if (enabled) {
      disabledSources.remove(sourceId);
      enabledSources.add(sourceId);
    } else {
      disabledSources.add(sourceId);
      enabledSources.remove(sourceId);
    }
    await Future.wait([
      _sharedPreferences.setStringList(_marqueeDisabledSources, disabledSources.toList()..sort()),
      _sharedPreferences.setStringList(_marqueeEnabledSources, enabledSources.toList()..sort()),
    ]);
    notifyListeners();
  }
}
