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

import 'package:flauncher/actions.dart';
import 'package:flauncher/custom_traversal_policy.dart';
import 'package:flauncher/flauncher.dart';
import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/gradients.dart';
import 'package:flauncher/models/app.dart';
import 'package:flauncher/models/category.dart';
import 'package:flauncher/models/now_playing_session.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/launcher_state.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/providers/network_service.dart';
import 'package:flauncher/providers/now_playing_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/providers/wallpaper_service.dart';
import 'package:flauncher/widgets/home/apps_up_next_page.dart';
import 'package:flauncher/widgets/home/camera_card.dart';
import 'package:flauncher/widgets/home/glass.dart';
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

    test("extracts normalized exclusion keys for episode suffixes, years, and subtitles without over-stripping", () {
      expect(mediaTitleKeys("Severance - S01E02"), containsAll(["severance - s01e02", "severance"]));
      expect(mediaTitleKeys("Severance · S1E2"), containsAll(["severance · s1e2", "severance"]));
      expect(mediaTitleKeys("Severance: S01E02"), containsAll(["severance: s01e02", "severance"]));
      expect(mediaTitleKeys("Severance (2022) - S02E03"), containsAll(["severance (2022) - s02e03", "severance"]));
      expect(mediaTitleKeys("Dune: Part Two (2024)"), containsAll(["dune: part two (2024)", "dune: part two"]));
      expect(mediaTitleKeys("Dune: Part Two"), isNot(contains("dune")));
      expect(mediaTitleKeys("Spider-Man: No Way Home"), isNot(contains("spider")));

      final session = NowPlayingSession(
        packageName: TvProgram.stremioPackage,
        appName: "Stremio",
        title: "Half Loop - S01E02",
        artist: "Severance",
        album: "Season 1",
      );
      expect(session.exclusionKeys, containsAll(["half loop - s01e02", "half loop", "severance"]));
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
      final progressBox = tester.widget<FractionallySizedBox>(
        find.descendant(
          of: find.byKey(const Key("now-playing-progress")),
          matching: find.byType(FractionallySizedBox),
        ),
      );
      expect(progressBox.widthFactor, closeTo(0.30, 0.01));
      expect(find.byType(AnimatedFractionallySizedBox), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);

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

    testWidgets("aligns Now Playing and compact Camera at 164dp height in Bento row on 1920x1080 @2x", (tester) async {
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
                    top: 16,
                    right: 28,
                    child: GlassClockCard(settingsFocusNode: settingsFocus),
                  ),
                  Positioned(
                    left: 28,
                    right: 28,
                    bottom: 106,
                    height: NowPlayingCard.cardHeight,
                    child: Row(
                      children: [
                        const NowPlayingCard(),
                        const SizedBox(width: 10),
                        CameraCard(focusNode: cameraFocus, paused: false, compact: true),
                      ],
                    ),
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

      expect(nowPlayingRect.top, greaterThan(clockRect.bottom));
      expect(nowPlayingRect.height, closeTo(164, 0.5));
      expect(nowPlayingRect.width, closeTo(242, 0.5));
      expect(cameraRect.height, closeTo(164, 0.5));
      expect(cameraRect.width, closeTo(204, 0.5));
      expect(cameraRect.left, greaterThanOrEqualTo(nowPlayingRect.right + 10));
    });
  });

  group("Page 1 D-pad traversal (RowByRowTraversalPolicy)", () {
    test("safeNodeRect returns null for detached FocusNode without throwing", () {
      final detached = FocusNode();
      addTearDown(detached.dispose);
      expect(safeNodeRect(detached), isNull);
    });

    testWidgets("navigates off Settings icon (Down and Left), across Now Playing controls, Camera, Hero, and Dock without exceptions", (tester) async {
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

      final heroFocus = FocusNode(debugLabel: "hero");
      final settingsFocus = FocusNode(debugLabel: "settings");
      final cameraFocus = FocusNode(debugLabel: "camera");
      final dockLeftFocus = FocusNode(debugLabel: "dock-left");
      final dockRightFocus = FocusNode(debugLabel: "dock-right");
      addTearDown(heroFocus.dispose);
      addTearDown(settingsFocus.dispose);
      addTearDown(cameraFocus.dispose);
      addTearDown(dockLeftFocus.dispose);
      addTearDown(dockRightFocus.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            ChangeNotifierProvider<NetworkService>.value(value: networkService),
            ChangeNotifierProvider<NowPlayingService>.value(value: nowPlayingService),
          ],
          child: Builder(
            builder: (appContext) => MaterialApp(
              actions: {
                ...WidgetsApp.defaultActions,
                DirectionalFocusIntent: SoundFeedbackDirectionalFocusAction(appContext),
              },
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: FocusTraversalGroup(
                  policy: RowByRowTraversalPolicy(),
                  child: Stack(
                    children: [
                      // Zero-size / collapsed focusable descendant to ensure traversal never throws
                      const Positioned(
                        left: 0,
                        top: 0,
                        child: SizedBox.shrink(child: Focus(child: SizedBox.shrink())),
                      ),
                      Positioned(
                        left: 48,
                        top: 220,
                        child: FocusGlow(
                          focusNode: heroFocus,
                          onActivate: () {},
                          builder: (_, __) => const SizedBox(width: 170, height: 40),
                        ),
                      ),
                      Positioned(
                        top: 20,
                        right: 28,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            GlassClockCard(
                              settingsFocusNode: settingsFocus,
                            ),
                            const Padding(
                              padding: EdgeInsets.only(top: 10),
                              child: NowPlayingCard(),
                            ),
                            const SizedBox(height: 10),
                            CameraCard(focusNode: cameraFocus, paused: false, compact: true),
                          ],
                        ),
                      ),
                      Positioned(
                        left: 48,
                        bottom: 40,
                        child: FocusGlow(
                          focusNode: dockLeftFocus,
                          onActivate: () {},
                          builder: (_, __) => const SizedBox(width: 96, height: 54),
                        ),
                      ),
                      Positioned(
                        right: 48,
                        bottom: 40,
                        child: FocusGlow(
                          focusNode: dockRightFocus,
                          onActivate: () {},
                          builder: (_, __) => const SizedBox(width: 96, height: 54),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      FocusNode controlFocus(String keyName) => Focus.of(
            tester.element(find.descendant(of: find.byKey(Key(keyName)), matching: find.byType(Icon))),
          );

      // Start on top-right Settings icon
      settingsFocus.requestFocus();
      await tester.pump();
      expect(settingsFocus.hasFocus, isTrue);

      // Pressing Up/Right at top-right edge must not throw or crash
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(settingsFocus.hasFocus, isTrue);

      // Left from Settings -> Hero
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(heroFocus.hasFocus, isTrue);

      // Right from Hero -> Now Playing Previous button
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controlFocus("now-playing-prev").hasFocus, isTrue);

      // Right across all 4 Now Playing controls
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controlFocus("now-playing-play-pause").hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controlFocus("now-playing-next").hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(controlFocus("now-playing-open").hasFocus, isTrue);

      // Up from Now Playing -> back to Settings icon
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(settingsFocus.hasFocus, isTrue);

      // Down from Settings -> Now Playing Open button
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(controlFocus("now-playing-open").hasFocus, isTrue);

      // Down from Now Playing -> Camera card
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(cameraFocus.hasFocus, isTrue);

      // Left from Camera card -> Hero button
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(heroFocus.hasFocus, isTrue);

      // Down from Hero -> left Dock item
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(dockLeftFocus.hasFocus, isTrue);

      // Right to right Dock item, Up -> Camera card
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(dockRightFocus.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(cameraFocus.hasFocus, isTrue);

      expect(tester.takeException(), isNull);
    });

    testWidgets("D-pad Down from AppDock transitions to Page 2 and Back returns to Page 1", (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2.0;
      tester.platformDispatcher.textScaleFactorTestValue = 0.25;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      final settingsService = SettingsService(prefs);
      await settingsService.setAppHighlightAnimationEnabled(false);

      final dockApp = App(packageName: "com.dock.app", name: "Dock App", version: "1.0", hidden: false);
      final page2App = App(packageName: "com.page2.app", name: "Page Two App", version: "1.0", hidden: false);
      final dockCategory = Category.withApplications(
        id: 1,
        name: "Favorites",
        order: 0,
        applications: [dockApp],
      );
      final otherCategory = Category.withApplications(
        id: 2,
        name: "Applications",
        order: 1,
        applications: [page2App],
      );

      final appsService = _FakeAppsService(
        dockCategory: dockCategory,
        sections: [dockCategory, otherCategory],
        apps: [dockApp, page2App],
      );
      final wallpaperService = _FakeWallpaperService();
      final marqueeService = _FakeMarqueeService();
      final networkService = NetworkService(_FakeFLauncherChannel());
      final nowPlayingService = NowPlayingService(
        channel: _FakeMediaSessionChannel(initialState: {"permitted": true, "session": null}),
      );
      addTearDown(nowPlayingService.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<WallpaperService>.value(value: wallpaperService),
            ChangeNotifierProvider<AppsService>.value(value: appsService),
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            ChangeNotifierProvider<MarqueeService>.value(value: marqueeService),
            ChangeNotifierProvider<NetworkService>.value(value: networkService),
            ChangeNotifierProvider<NowPlayingService>.value(value: nowPlayingService),
            ChangeNotifierProvider(create: (_) => LauncherState()),
          ],
          child: Builder(
            builder: (appContext) => MaterialApp(
              actions: {
                ...WidgetsApp.defaultActions,
                DirectionalFocusIntent: SoundFeedbackDirectionalFocusAction(appContext),
              },
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: const FLauncher(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Below-the-fold Page 2 content is not mounted while peeking on Page 1, and zero BackdropFilters exist
      expect(find.byType(BackdropFilter), findsNothing);
      expect(
        find.descendant(of: find.byType(AppsUpNextPage), matching: find.byType(Opacity)),
        findsNothing,
      );

      // Search bar has autofocus on Page 1
      final searchPillFinder = find.byKey(const Key("hero-search-pill"));
      expect(Focus.of(tester.element(find.descendant(of: searchPillFinder, matching: find.byType(GestureDetector)).first)).hasFocus, isTrue);

      // Pressing D-pad Down from Search -> Continue Watching, then Down -> peeking Apps row slides Page 2 up
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final belowFoldOpacityAfter = tester.widget<Opacity>(
        find.descendant(of: find.byType(AppsUpNextPage), matching: find.byType(Opacity)).first,
      );
      expect(belowFoldOpacityAfter.opacity, 1.0);
      final page2FocusElement = tester.element(
        find.descendant(of: find.byKey(const Key("peeking-apps-shelf")), matching: find.byType(InkWell)).first,
      );
      expect(Focus.of(page2FocusElement).hasFocus, isTrue);

      // Pressing Escape/Back returns to Page 1 Search bar and unmounts below-the-fold Page 2 content
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(
        find.descendant(of: find.byType(AppsUpNextPage), matching: find.byType(Opacity)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakeAppsService extends ChangeNotifier implements AppsService {
  final Category? _dockCategory;
  final List<LauncherSection> _sections;
  final List<App> _apps;

  _FakeAppsService({
    required Category? dockCategory,
    required List<LauncherSection> sections,
    required List<App> apps,
  })  : _dockCategory = dockCategory,
        _sections = sections,
        _apps = apps;

  @override
  bool get initialized => true;

  @override
  Category? get dockCategory => _dockCategory;

  @override
  List<LauncherSection> get launcherSections => _sections;

  @override
  List<App> get applications => _apps;

  @override
  Future<Uint8List> getAppBanner(String packageName) async => Uint8List.fromList(kTransparentImage);

  @override
  Future<Uint8List> getAppIcon(String packageName) async => Uint8List.fromList(kTransparentImage);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWallpaperService extends ChangeNotifier implements WallpaperService {
  @override
  ImageProvider? get wallpaper => null;

  @override
  FLauncherGradient get gradient => FLauncherGradients.greatWhale;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMarqueeService extends ChangeNotifier implements MarqueeService {
  @override
  bool get enabled => true;

  @override
  bool get hasPermission => true;

  @override
  TvProgram? get current => null;

  @override
  List<TvProgram> get items => const [];

  @override
  int get currentIndex => 0;

  @override
  Map<String, List<TvProgram>> get appFeeds => const {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
