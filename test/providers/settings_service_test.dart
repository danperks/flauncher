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

//import 'dart:html';

import 'package:flauncher/providers/settings_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

//import '../mocks.mocks.dart';

void main() async {
  SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
  final sharedPreferences = await SharedPreferences.getInstance();
  final settingsService = SettingsService(sharedPreferences);

  setUp(() async {
    await sharedPreferences.clear();
  });


  test("setUse24HourTimeFormat", () async {
    final sharedPreferences = await SharedPreferences.getInstance();
    final settingsService = SettingsService(sharedPreferences);
    final expected = "XYZ";

    await settingsService.setDateTimeFormat("", expected);

    expect(settingsService.timeFormat, expected);
  });

  test("setMarqueeSourceEnabled", () async {
    final settingsService = SettingsService(sharedPreferences);
    expect(settingsService.marqueeEnabled, true);
    expect(settingsService.marqueeDisabledSources, isEmpty);

    await settingsService.setMarqueeSourceEnabled("watch_next:air.ITVMobilePlayer", false);
    await settingsService.setMarqueeSourceEnabled("channel:com.stremio.one/Library - Movies", false);
    await settingsService.setMarqueeSourceEnabled("channel:com.stremio.one/Library - Movies", true);
    await settingsService.setMarqueeEnabled(false);

    expect(settingsService.marqueeDisabledSources, {"watch_next:air.ITVMobilePlayer"});
    expect(settingsService.marqueeEnabled, false);
  });

  test("camera settings defaults and toggles", () async {
    final settingsService = SettingsService(sharedPreferences);
    expect(settingsService.cameraEnabled, true);
    expect(settingsService.cameraUrl, "");
    expect(settingsService.cameraLabel, SettingsService.defaultCameraLabel);
    expect(settingsService.showCameraWidget, false);

    await settingsService.setCameraUrl("rtsp://example.local:8554/ch1");
    expect(settingsService.showCameraWidget, true);

    await settingsService.setCameraLabel("Garden");
    expect(settingsService.cameraLabel, "Garden");

    await settingsService.setCameraEnabled(false);
    expect(settingsService.showCameraWidget, false);

    await settingsService.setCameraEnabled(true);
    await settingsService.setCameraUrl("   ");
    expect(settingsService.showCameraWidget, false);
  });

  test("doorbell settings defaults and updates", () async {
    final settingsService = SettingsService(sharedPreferences);
    expect(settingsService.doorbellUrl, "");
    expect(settingsService.doorbellLabel, SettingsService.defaultDoorbellLabel);

    await settingsService.setDoorbellUrl("  rtsp://example.local:8554/doorbell  ");
    expect(settingsService.doorbellUrl, "rtsp://example.local:8554/doorbell");
    expect(sharedPreferences.getString("doorbell_url"), "rtsp://example.local:8554/doorbell");

    await settingsService.setDoorbellLabel("  Porch Bell  ");
    expect(settingsService.doorbellLabel, "Porch Bell");
    expect(sharedPreferences.getString("doorbell_label"), "Porch Bell");

    await settingsService.setDoorbellLabel("   ");
    expect(settingsService.doorbellLabel, SettingsService.defaultDoorbellLabel);

    // Camera settings remain unaffected by doorbell updates.
    expect(settingsService.cameraUrl, "");
    expect(settingsService.cameraLabel, SettingsService.defaultCameraLabel);
  });

  test("setGradientUuid", () async {
    final sharedPreferences = await SharedPreferences.getInstance();
    final settingsService = SettingsService(sharedPreferences);

    await settingsService.setGradientUuid("4730aa2d-1a90-49a6-9942-ffe82f470e26");

    expect(sharedPreferences.getString("gradient_uuid"), "4730aa2d-1a90-49a6-9942-ffe82f470e26");
  });


  group("getGradientUuid", () {
    test("without uuid from shared preferences", () async {
      final sharedPreferences = await SharedPreferences.getInstance();
      await sharedPreferences.clear();
      final settingsService = SettingsService(sharedPreferences);

      final gradientUuid = settingsService.gradientUuid;

      expect(gradientUuid, null);
    });

    test("with uuid from shared preferences", () async {
      final sharedPreferences = await SharedPreferences.getInstance();
      await sharedPreferences.clear();
      sharedPreferences.setString("gradient_uuid", "4730aa2d-1a90-49a6-9942-ffe82f470e26");
      final settingsService = SettingsService(sharedPreferences);

      final gradientUuid = settingsService.gradientUuid;

      expect(gradientUuid, "4730aa2d-1a90-49a6-9942-ffe82f470e26");
    });
  });

  group("getDateFormat", ()  {
    test("with default", () async {
      expect(settingsService.dateFormat, SettingsService.defaultDateFormat);
    });

    test("with value set", () async {
      final expected = "XYZ";

      settingsService.setDateTimeFormat(expected, "");

      expect(settingsService.dateFormat, expected);
    });
  });
}
