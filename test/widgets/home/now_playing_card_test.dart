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
import 'package:flauncher/models/now_playing_session.dart';
import 'package:flauncher/providers/network_service.dart';
import 'package:flauncher/providers/now_playing_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/widgets/home/app_dock.dart';
import 'package:flauncher/widgets/home/camera_card.dart';
import 'package:flauncher/widgets/home/glass_clock_card.dart';
import 'package:flauncher/widgets/home/now_playing_card.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:transparent_image/transparent_image.dart';

class _FakeMediaSessionChannel extends MediaSessionChannel {
  void Function(Map<dynamic, dynamic>)? _handler;
  Map<dynamic, dynamic>? initialState;
  final List<String> invokedControls = [];

  _FakeMediaSessionChannel({this.initialState});

  @override
  void setSessionChangedHandler(void Function(Map<dynamic, dynamic> payload) handler) {
    _handler = handler;
  }

  @override
  void clearHandler() {
    _handler = null;
  }

  void emit(Map<dynamic, dynamic> payload) {
    _handler?.call(payload);
  }

  @override
  Future<Map<dynamic, dynamic>?> getState() async => initialState;

  @override
  Future<bool> playPause() async {
    invokedControls.add("playPause");
    return true;
  }

  @override
  Future<bool> skipToNext() async {
    invokedControls.add("skipToNext");
    return true;
  }

  @override
  Future<bool> skipToPrevious() async {
    invokedControls.add("skipToPrevious");
    return true;
  }

  @override
  Future<bool> openApp() async {
    invokedControls.add("openApp");
    return true;
  }
}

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
  group("NowPlayingSession", () {
    test("formats artist and album subtitle cleanly", () {
      expect(
        NowPlayingSession(
          packageName: "com.spotify.tv.android",
          appName: "Spotify",
          title: "Is This Love",
          artist: "Whitesnake",
          album: "Whitesnake (30th Anniversary)",
        ).subtitle,
        "Whitesnake · Whitesnake (30th Anniversary)",
      );
      expect(
        NowPlayingSession(
          packageName: "com.spotify.tv.android",
          appName: "Spotify",
          title: "Track",
          artist: "Artist",
          album: "Artist",
        ).subtitle,
        "Artist",
      );
      expect(
        NowPlayingSession(
          packageName: "com.spotify.tv.android",
          appName: "Spotify",
          title: "Track",
          album: "Album Only",
        ).subtitle,
        "Album Only",
      );
    });

    test("extrapolates playing position with native lag, speed, and duration clamp", () {
      final t0 = DateTime(2026, 11, 28, 15, 0, 0);
      final session = NowPlayingSession(
        packageName: "com.spotify.tv.android",
        appName: "Spotify",
        title: "Innocent Smile",
        durationMs: 200000,
        positionMs: 50000,
        speed: 1.0,
        lastUpdateElapsedMs: 10000,
        capturedElapsedMs: 12000,
        receivedAt: t0,
        isPlaying: true,
      );

      expect(session.positionAt(t0), 52000);
      expect(session.positionAt(t0.add(const Duration(seconds: 8))), 60000);
      expect(session.progressAt(t0.add(const Duration(seconds: 8))), closeTo(0.30, 0.0001));
      expect(session.positionAt(t0.add(const Duration(minutes: 10))), 200000);
      expect(session.progressAt(t0.add(const Duration(minutes: 10))), 1.0);
    });

    test("does not extrapolate position while paused", () {
      final t0 = DateTime(2026, 11, 28, 15, 0, 0);
      final session = NowPlayingSession(
        packageName: "com.spotify.tv.android",
        appName: "Spotify",
        title: "Paused Track",
        durationMs: 100000,
        positionMs: 40000,
        speed: 0.0,
        receivedAt: t0,
        isPlaying: false,
      );

      expect(session.positionAt(t0.add(const Duration(seconds: 30))), 40000);
      expect(session.progressAt(t0.add(const Duration(seconds: 30))), closeTo(0.40, 0.0001));
    });
  });

  group("NowPlayingService", () {
    test("loads initial state, handles live updates, and forwards transport controls", () async {
      final channel = _FakeMediaSessionChannel(initialState: {
        "permitted": true,
        "session": {
          "packageName": "com.spotify.tv.android",
          "appName": "Spotify",
          "title": "Innocent Smile",
          "artist": "Skepta",
          "album": "The Fork and Knife",
          "durationMs": 240000,
          "positionMs": 60000,
          "speed": 1.0,
          "lastUpdateElapsedMs": 5000,
          "capturedElapsedMs": 5000,
          "isPlaying": true,
        },
      });
      final service = NowPlayingService(channel: channel);
      addTearDown(service.dispose);

      await Future<void>.delayed(Duration.zero);
      expect(service.permitted, isTrue);
      expect(service.hasSession, isTrue);
      expect(service.session!.title, "Innocent Smile");
      expect(service.session!.subtitle, "Skepta · The Fork and Knife");

      await service.skipToPrevious();
      await service.playPause();
      await service.skipToNext();
      await service.openApp();
      expect(channel.invokedControls, ["skipToPrevious", "playPause", "skipToNext", "openApp"]);

      channel.emit({"permitted": false, "session": null});
      expect(service.permitted, isFalse);
      expect(service.hasSession, isFalse);
      expect(service.session, isNull);
    });
  });

  group("NowPlayingCard", () {
    testWidgets("hides when inactive and shows live metadata, bytes art, progress, and controls when active", (tester) async {
      DateTime now = DateTime(2026, 11, 28, 15, 0, 0);
      final channel = _FakeMediaSessionChannel(initialState: {
        "permitted": true,
        "session": null,
      });
      final service = NowPlayingService(channel: channel, clock: () => now);
      addTearDown(service.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<NowPlayingService>.value(
          value: service,
          child: MaterialApp(
            home: Scaffold(
              body: Center(child: NowPlayingCard(clock: () => now)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key("now-playing-play-pause")), findsNothing);

      channel.emit({
        "permitted": true,
        "session": {
          "packageName": "com.spotify.tv.android",
          "appName": "Spotify",
          "title": "Is This Love (2017 Remaster)",
          "artist": "Whitesnake",
          "album": "Whitesnake (30th Anniversary)",
          "durationMs": 200000,
          "positionMs": 40000,
          "speed": 1.0,
          "lastUpdateElapsedMs": 1000,
          "capturedElapsedMs": 1000,
          "isPlaying": true,
          "artBytes": Uint8List.fromList(kTransparentImage),
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text("Spotify"), findsOneWidget);
      expect(find.text("Is This Love (2017 Remaster)"), findsOneWidget);
      expect(find.text("Whitesnake · Whitesnake (30th Anniversary)"), findsOneWidget);
      expect(find.byType(ServiceBadgeIcon), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      expect(find.byIcon(Icons.pause_rounded), findsOneWidget);

      // Advance clock by 20s and let periodic timer tick once
      now = now.add(const Duration(seconds: 20));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 400));
      final animatedBox = tester.widget<AnimatedFractionallySizedBox>(
        find.descendant(
          of: find.byKey(const Key("now-playing-progress")),
          matching: find.byType(AnimatedFractionallySizedBox),
        ),
      );
      expect(animatedBox.widthFactor, closeTo(0.30, 0.01));

      // Trigger each D-pad focusable button (tap + keyboard Select activation)
      for (final keyName in [
        "now-playing-prev",
        "now-playing-play-pause",
        "now-playing-next",
        "now-playing-open",
      ]) {
        await tester.tap(find.byKey(Key(keyName)));
        await tester.pump();
      }
      final playFocusNode = Focus.of(
        tester.element(find.descendant(of: find.byKey(const Key("now-playing-play-pause")), matching: find.byType(Icon))),
      );
      playFocusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(channel.invokedControls, ["skipToPrevious", "playPause", "skipToNext", "openApp", "playPause"]);

      // Clear session so the periodic timer stops cleanly
      channel.emit({"permitted": true, "session": null});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key("now-playing-play-pause")), findsNothing);
    });

    testWidgets("stacks Clock + Now Playing + compact Camera cleanly above AppDock on 1920x1080 @2x", (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      final settingsService = SettingsService(prefs);
      await settingsService.setCameraUrl("rtsp://example.local:8554/stream");

      final networkService = NetworkService(_FakeFLauncherChannel());
      final mediaChannel = _FakeMediaSessionChannel(initialState: {
        "permitted": true,
        "session": {
          "packageName": "com.spotify.tv.android",
          "appName": "Spotify",
          "title": "Innocent Smile",
          "artist": "Skepta",
          "album": "The Fork and Knife",
          "durationMs": 200000,
          "positionMs": 50000,
          "speed": 1.0,
          "isPlaying": false,
        },
      });
      final nowPlayingService = NowPlayingService(channel: mediaChannel);
      addTearDown(nowPlayingService.dispose);

      final settingsFocus = FocusNode();
      final cameraFocus = FocusNode();
      addTearDown(settingsFocus.dispose);
      addTearDown(cameraFocus.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            ChangeNotifierProvider<NetworkService>.value(value: networkService),
            ChangeNotifierProvider<NowPlayingService>.value(value: nowPlayingService),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Stack(
                children: [
                  Positioned(
                    top: 20,
                    right: 28,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GlassClockCard(settingsFocusNode: settingsFocus),
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: NowPlayingCard(),
                        ),
                        const SizedBox(height: 10),
                        CameraCard(focusNode: cameraFocus, paused: false, compact: true),
                      ],
                    ),
                  ),
                  const Positioned(
                    left: 28,
                    right: 28,
                    bottom: 22,
                    child: AppDock(category: null),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final clockRect = tester.getRect(find.byType(GlassClockCard));
      final nowPlayingRect = tester.getRect(find.byType(NowPlayingCard));
      final cameraRect = tester.getRect(find.byType(CameraCard));
      final dockRect = tester.getRect(find.byType(AppDock));

      expect(nowPlayingRect.top, greaterThanOrEqualTo(clockRect.bottom));
      expect(cameraRect.top, greaterThanOrEqualTo(nowPlayingRect.bottom));
      expect(dockRect.top, greaterThan(cameraRect.bottom + 12));
    });
  });
}
