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

import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/providers/network_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/widgets/home/camera_card.dart';
import 'package:flauncher/widgets/home/glass_clock_card.dart';
import 'package:flauncher/widgets/network_widget.dart';
import 'package:flauncher/widgets/settings/camera_panel_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FakeFLauncherChannel extends FLauncherChannel {
  @override
  Future<Map<String, dynamic>> getActiveNetworkInformation() async => {
    "networkType": 1,
    "wirelessSignalLevel": 4,
    "internetAccess": true,
  };

  @override
  void addNetworkChangedListener(void Function(Map<String, dynamic>) listener) {}
}

void main() {
  late SharedPreferences sharedPreferences;
  late SettingsService settingsService;

  setUp(() async {
    SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
    sharedPreferences = await SharedPreferences.getInstance();
    await sharedPreferences.clear();
    settingsService = SettingsService(sharedPreferences);
  });

  testWidgets("GlassClockCard stacks Wi-Fi icon above Settings icon", (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    final networkService = NetworkService(_FakeFLauncherChannel());

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<SettingsService>.value(value: settingsService),
          ChangeNotifierProvider<NetworkService>.value(value: networkService),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: GlassClockCard(settingsFocusNode: focusNode),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final wifiCenter = tester.getCenter(find.byType(NetworkWidget));
    final settingsCenter = tester.getCenter(find.byIcon(Icons.settings_outlined));
    expect(settingsCenter.dy, greaterThan(wifiCenter.dy));
    expect((settingsCenter.dx - wifiCenter.dx).abs(), lessThan(8));
    expect(find.byKey(const Key("clock-search-button")), findsNothing);
  });

  testWidgets("CameraCard hides when unconfigured or disabled", (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsService>.value(
        value: settingsService,
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CameraCard(focusNode: focusNode, paused: false),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(RtspVideoView), findsNothing);

    await settingsService.setCameraUrl("rtsp://example.local:8554/stream");
    await tester.pump();
    expect(find.byType(RtspVideoView), findsOneWidget);
    expect(find.text("Front Door"), findsOneWidget);

    await settingsService.setCameraEnabled(false);
    await tester.pump();
    expect(find.byType(RtspVideoView), findsNothing);
  });

  testWidgets("CameraCard opens fullscreen modal on Select and closes on Back", (tester) async {
    final focusNode = FocusNode();
    addTearDown(focusNode.dispose);

    await settingsService.setCameraUrl("rtsp://example.local:8554/stream");

    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsService>.value(
        value: settingsService,
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CameraCard(focusNode: focusNode, paused: false),
          ),
        ),
      ),
    );
    await tester.pump();

    focusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Press Back or Select to close"), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text("Press Back or Select to close"), findsNothing);
  });

  test("maskCameraUrl hides embedded credentials", () {
    expect(maskCameraUrl(""), "");
    expect(maskCameraUrl("rtsp://example.local:8554/ch1"), "rtsp://example.local:8554/ch1");
    expect(maskCameraUrl("rtsp://user:secret@example.local:8554/ch1"), "rtsp://••••@example.local:8554/ch1");
  });
}
