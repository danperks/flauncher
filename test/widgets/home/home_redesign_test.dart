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
import 'package:flauncher/flauncher.dart';
import 'package:flauncher/flauncher_app.dart';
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
import 'package:flauncher/widgets/home/continue_watching_card.dart';
import 'package:flauncher/widgets/home/discovery_card.dart';
import 'package:flauncher/widgets/home/glass_clock_card.dart';
import 'package:flauncher/widgets/home/hero_marquee.dart';
import 'package:flauncher/widgets/home/hero_search_bar.dart';
import 'package:flauncher/widgets/home/now_playing_card.dart';
import 'package:flauncher/widgets/home/search_modal.dart';
import 'package:flauncher/widgets/launcher_alternative_view.dart';
import 'package:flauncher/widgets/settings/back_button_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:transparent_image/transparent_image.dart';

class _FakeFLauncherChannel extends FLauncherChannel {
  String? voiceResult;
  int voiceCalls = 0;

  _FakeFLauncherChannel({this.voiceResult});

  @override
  Future<Map<String, dynamic>> getActiveNetworkInformation() async => {
        "networkType": 1,
        "wirelessSignalLevel": 4,
        "internetAccess": true,
      };

  @override
  void addNetworkChangedListener(void Function(Map<String, dynamic>) listener) {}

  @override
  Future<String?> startVoiceSearch() async {
    voiceCalls++;
    return voiceResult;
  }
}

class _FakeMediaSessionChannel extends MediaSessionChannel {
  void Function(Map<dynamic, dynamic>)? _handler;
  Map<dynamic, dynamic>? initialState;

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
  Future<Map<dynamic, dynamic>?> getState() async => initialState ?? {"permitted": true, "session": null};
}

class _FakeAppsService extends ChangeNotifier implements AppsService {
  final Category? _dockCategory;
  final List<LauncherSection> _sections;
  final List<App> _apps;
  bool defaultLauncher = false;
  int startAmbientModeCalls = 0;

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
  Future<bool> isDefaultLauncher() async => defaultLauncher;

  @override
  Future<void> startAmbientMode() async {
    startAmbientModeCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingLauncherState extends LauncherState {
  int handleBackNavigationCalls = 0;

  @override
  void handleBackNavigation(BuildContext context) {
    handleBackNavigationCalls++;
    super.handleBackNavigation(context);
  }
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
  final List<TvProgram> _items;
  final Map<String, List<TvProgram>> _feeds;
  final List<TvProgram> launched = [];

  _FakeMarqueeService({
    List<TvProgram> items = const [],
    Map<String, List<TvProgram>> feeds = const {},
  })  : _items = items,
        _feeds = feeds;

  @override
  bool get enabled => true;

  @override
  bool get hasPermission => true;

  @override
  TvProgram? get current => _items.isEmpty ? null : _items.first;

  @override
  List<TvProgram> get items => _items;

  @override
  int get currentIndex => 0;

  @override
  Map<String, List<TvProgram>> get appFeeds => _feeds;

  @override
  Future<void> launch(TvProgram program) async {
    launched.add(program);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

TvProgram _program({
  required int id,
  required String title,
  String packageName = TvProgram.stremioPackage,
  TvProgramKind kind = TvProgramKind.preview,
  String? channelName,
  String? channelKey,
  String? sourceId,
  int? playbackPositionMillis,
  int? durationMillis,
}) => TvProgram(
  id: id,
  sourceId: sourceId ?? "channel:$packageName/${channelName ?? 'default'}",
  packageName: packageName,
  kind: kind,
  channelName: channelName,
  channelKey: channelKey,
  title: title,
  backdropUri: null,
  playbackPositionMillis: playbackPositionMillis,
  durationMillis: durationMillis,
  intentUri: "stremio:///detail/movie/tt000000$id",
);

Future<({
  SettingsService settings,
  _FakeAppsService apps,
  _FakeMarqueeService marquee,
  _FakeFLauncherChannel channel,
  _FakeMediaSessionChannel mediaChannel,
  NowPlayingService nowPlaying,
  _CountingLauncherState launcherState,
})> _pumpHomepage(
  WidgetTester tester, {
  required bool withNowPlaying,
  required bool withCamera,
  String? voiceResult,
  Map<dynamic, dynamic>? nowPlayingSession,
  String backButtonAction = BACK_BUTTON_ACTION_NOTHING,
  bool useFLauncherApp = false,
}) async {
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
  await settingsService.setBackButtonAction(backButtonAction);
  if (withCamera) {
    await settingsService.setCameraUrl("rtsp://example.local:8554/stream");
  }

  final stremioApp = App(packageName: TvProgram.stremioPackage, name: "Stremio", version: "1.0", hidden: false);
  final netflixApp = App(packageName: TvProgram.netflixPackage, name: "Netflix", version: "1.0", hidden: false);
  final plexApp = App(packageName: "com.plexapp.android", name: "Plex", version: "1.0", hidden: false);

  final dockCategory = Category.withApplications(
    id: 1,
    name: "Favorites",
    order: 0,
    applications: [stremioApp, netflixApp],
  );
  final allAppsCategory = Category.withApplications(
    id: 2,
    name: "TV Applications",
    order: 1,
    applications: [plexApp],
  );

  final appsService = _FakeAppsService(
    dockCategory: dockCategory,
    sections: [dockCategory, allAppsCategory],
    apps: [stremioApp, netflixApp, plexApp],
  );

  final cw1 = _program(
    id: 1,
    title: "Severance",
    packageName: TvProgram.stremioPackage,
    channelName: "Continue Watching",
    channelKey: "continue_watching_channel",
    playbackPositionMillis: 1200000,
    durationMillis: 3000000,
  );
  final cw2 = _program(
    id: 2,
    title: "The Bear",
    packageName: TvProgram.netflixPackage,
    kind: TvProgramKind.watchNext,
    playbackPositionMillis: 600000,
    durationMillis: 1800000,
  );
  final discover1 = _program(
    id: 3,
    title: "Dune: Part Two",
    packageName: TvProgram.netflixPackage,
    sourceId: "catalog:com.netflix.ninja/nfx",
  );
  final discover2 = _program(
    id: 4,
    title: "Andor",
    packageName: TvProgram.disneyPlusPackage,
    sourceId: "catalog:com.disney.disneyplus/dnp",
  );

  final marqueeService = _FakeMarqueeService(
    items: [cw1, cw2, discover1, discover2],
    feeds: {
      TvProgram.stremioPackage: [cw1],
      TvProgram.netflixPackage: [cw2, discover1],
      TvProgram.disneyPlusPackage: [discover2],
    },
  );

  final channel = _FakeFLauncherChannel(voiceResult: voiceResult);
  final networkService = NetworkService(channel);
  final mediaChannel = _FakeMediaSessionChannel(
    initialState: withNowPlaying
        ? {
            "permitted": true,
            "session": nowPlayingSession ??
                {
                  "packageName": TvProgram.spotifyPackage,
                  "appName": "Spotify",
                  "title": "Innocent Smile",
                  "artist": "Skepta",
                  "album": "The Fork and Knife",
                  "durationMs": 200000,
                  "positionMs": 50000,
                  "speed": 1.0,
                  "isPlaying": false,
                },
          }
        : {"permitted": true, "session": null},
  );
  final nowPlayingService = NowPlayingService(channel: mediaChannel);
  addTearDown(nowPlayingService.dispose);
  final launcherState = _CountingLauncherState();

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        Provider<FLauncherChannel>.value(value: channel),
        ChangeNotifierProvider<WallpaperService>.value(value: _FakeWallpaperService()),
        ChangeNotifierProvider<AppsService>.value(value: appsService),
        ChangeNotifierProvider<SettingsService>.value(value: settingsService),
        ChangeNotifierProvider<MarqueeService>.value(value: marqueeService),
        ChangeNotifierProvider<NetworkService>.value(value: networkService),
        ChangeNotifierProvider<NowPlayingService>.value(value: nowPlayingService),
        ChangeNotifierProvider<LauncherState>.value(value: launcherState),
      ],
      child: useFLauncherApp
          ? const FLauncherApp()
          : Builder(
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
  await tester.pump(const Duration(milliseconds: 350));

  return (
    settings: settingsService,
    apps: appsService,
    marquee: marqueeService,
    channel: channel,
    mediaChannel: mediaChannel,
    nowPlaying: nowPlayingService,
    launcherState: launcherState,
  );
}

void main() {
  group("Homepage redesign (Search-first + Widgets Bento + Peeking Apps)", () {
    test("selectContinueWatchingPrograms prioritizes Stremio Continue Watching + Watch Next and deduplicates", () {
      final stremioCw = _program(
        id: 1,
        title: "Severance",
        packageName: TvProgram.stremioPackage,
        channelName: "Continue Watching",
      );
      final stremioDup = _program(
        id: 2,
        title: "severance",
        packageName: TvProgram.netflixPackage,
        kind: TvProgramKind.watchNext,
      );
      final watchNext = _program(
        id: 3,
        title: "The Bear",
        packageName: TvProgram.netflixPackage,
        kind: TvProgramKind.watchNext,
      );
      final other = _program(id: 4, title: "Other Show", packageName: TvProgram.youtubePackage);

      final picked = selectContinueWatchingPrograms(
        appFeeds: {
          TvProgram.stremioPackage: [stremioCw],
          TvProgram.netflixPackage: [stremioDup, watchNext],
        },
        items: [other, watchNext, stremioCw],
        maxItems: 2,
      );

      expect(picked.map((p) => p.title).toList(), ["Severance", "The Bear"]);
    });

    test("selectContinueWatchingPrograms skips active NowPlayingSession across episode/year/subtitle formats", () {
      final severance = _program(
        id: 1,
        title: "Severance",
        packageName: TvProgram.stremioPackage,
        channelName: "Continue Watching",
        channelKey: "continue_watching_channel",
      );
      final sinners = _program(
        id: 2,
        title: "Sinners",
        packageName: TvProgram.stremioPackage,
        channelName: "Continue Watching",
        channelKey: "continue_watching_channel",
      );
      final theBear = _program(
        id: 3,
        title: "The Bear",
        packageName: TvProgram.netflixPackage,
        kind: TvProgramKind.watchNext,
      );
      final feeds = {
        TvProgram.stremioPackage: [severance, sinners],
        TvProgram.netflixPackage: [theBear],
      };
      final items = [severance, sinners, theBear];

      for (final NowPlayingSession session in [
        NowPlayingSession(packageName: TvProgram.stremioPackage, appName: "Stremio", title: "Severance"),
        NowPlayingSession(packageName: TvProgram.stremioPackage, appName: "Stremio", title: "Severance - S01E02"),
        NowPlayingSession(packageName: TvProgram.stremioPackage, appName: "Stremio", title: "Severance · S1E2"),
        NowPlayingSession(packageName: TvProgram.stremioPackage, appName: "Stremio", title: "Severance: S1E2"),
        NowPlayingSession(packageName: TvProgram.stremioPackage, appName: "Stremio", title: "Severance (2022)"),
        NowPlayingSession(
          packageName: TvProgram.stremioPackage,
          appName: "Stremio",
          title: "Half Loop",
          artist: "Severance",
          album: "Season 1",
        ),
      ]) {
        final picked = selectContinueWatchingPrograms(
          appFeeds: feeds,
          items: items,
          maxItems: 1,
          nowPlaying: session,
        );
        expect(picked.map((p) => p.title).toList(), ["Sinners"], reason: "Failed for session: ${session.title} / ${session.subtitle}");
      }

      // Movie with release year in Now Playing excludes matching movie and picks Watch Next fallback
      final movieSession = NowPlayingSession(
        packageName: TvProgram.stremioPackage,
        appName: "Stremio",
        title: "Sinners (2025)",
      );
      final pickedAfterMovie = selectContinueWatchingPrograms(
        appFeeds: {
          TvProgram.stremioPackage: [sinners],
          TvProgram.netflixPackage: [theBear],
        },
        items: [sinners, theBear],
        maxItems: 1,
        nowPlaying: movieSession,
      );
      expect(pickedAfterMovie.map((p) => p.title).toList(), ["The Bear"]);
    });

    test("selectDiscoveryPrograms prefers streaming catalog items and excludes Continue Watching and Now Playing titles", () {
      final cw = _program(id: 1, title: "Severance", packageName: TvProgram.stremioPackage);
      final playing = _program(
        id: 2,
        title: "Dune: Part Two",
        packageName: TvProgram.netflixPackage,
        sourceId: "catalog:com.netflix.ninja/nfx",
      );
      final other = _program(id: 3, title: "Other", packageName: TvProgram.youtubePackage);

      final picks = selectDiscoveryPrograms(
        appFeeds: {
          TvProgram.stremioPackage: [cw],
          TvProgram.netflixPackage: [playing],
          TvProgram.youtubePackage: [other],
        },
        items: [cw, other, playing],
        excludedTitles: {
          "severance",
          ...NowPlayingSession(
            packageName: TvProgram.stremioPackage,
            appName: "Stremio",
            title: "Dune: Part Two (2024)",
          ).exclusionKeys,
        },
      );

      expect(picks.map((p) => p.title).toList(), ["Other"]);
    });

    testWidgets("3-widget layout at 960x540: Search autofocus, 2 Continue Watching tiles, Camera, Discovery, peeking Apps, zero BackdropFilter & zero overflow", (tester) async {
      final env = await _pumpHomepage(tester, withNowPlaying: false, withCamera: true, voiceResult: "dune");

      // HeroDetails is removed from Page 1; HeroSearchBar + GlassClockCard (without small search icon) are present
      expect(find.byType(HeroDetails), findsNothing);
      expect(find.byType(HeroSearchBar), findsOneWidget);
      expect(find.byType(GlassClockCard), findsOneWidget);
      expect(find.byKey(const Key("clock-search-button")), findsNothing);
      expect(find.byType(BackdropFilter), findsNothing);

      // Continue Watching shows 2 side-by-side tiles when Now Playing is inactive
      expect(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.text("Severance")), findsOneWidget);
      expect(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.text("The Bear")), findsOneWidget);
      expect(find.descendant(of: find.byType(DiscoveryCard), matching: find.text("Dune: Part Two")), findsOneWidget);
      expect(find.byType(NowPlayingCard), findsNothing);
      expect(find.byType(CameraCard), findsOneWidget);
      expect(find.byType(DiscoveryCard), findsOneWidget);

      // Equal 164dp height across Bento row
      final cwRect = tester.getRect(find.byType(ContinueWatchingCard));
      final camRect = tester.getRect(find.byType(CameraCard));
      final discRect = tester.getRect(find.byType(DiscoveryCard));
      expect(cwRect.height, closeTo(164, 0.5));
      expect(camRect.height, closeTo(164, 0.5));
      expect(camRect.width, closeTo(254, 0.5));
      expect(discRect.height, closeTo(164, 0.5));

      // Peeking Apps shelf is visibly positioned at bottom ~90dp (450..540)
      final peekRect = tester.getRect(find.byKey(const Key("peeking-apps-shelf")));
      expect(peekRect.top, closeTo(450, 1.0));
      expect(peekRect.bottom, lessThanOrEqualTo(540));

      // Launch focus is on Search bar
      FocusNode focusOfKey(Key key) => Focus.of(
        tester.element(find.descendant(of: find.byKey(key), matching: find.byType(GestureDetector)).first),
      );
      expect(focusOfKey(const Key("hero-search-pill")).hasFocus, isTrue);

      // Up from Search -> Settings gear
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(
        Focus.of(tester.element(find.byIcon(Icons.settings_outlined))).hasFocus,
        isTrue,
      );

      // Return to Search bar and press Right -> Voice Mic
      focusOfKey(const Key("hero-search-pill")).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focusOfKey(const Key("hero-voice-search-button")).hasFocus, isTrue);

      // Select on Voice Mic invokes startVoiceSearch and opens SearchModal with spoken query
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(env.channel.voiceCalls, 1);
      expect(find.byType(SearchModal), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(SearchModal), findsNothing);

      // DiscoveryCard rotates after 15 seconds
      await tester.pump(DiscoveryCard.rotationInterval);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.descendant(of: find.byType(DiscoveryCard), matching: find.text("Andor")), findsOneWidget);

      expect(tester.takeException(), isNull);
    });

    testWidgets("4-widget layout at 960x540 & full D-pad flow: Search -> ContinueWatching -> NowPlaying -> Camera -> Discovery -> Peeking Apps Page 2 -> Back -> Search", (tester) async {
      await _pumpHomepage(tester, withNowPlaying: true, withCamera: true);

      expect(find.byType(BackdropFilter), findsNothing);

      // When Now Playing is active, Continue Watching shows 1 tile and all 4 widgets fit across 904dp at 164dp height
      expect(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.text("Severance")), findsOneWidget);
      expect(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.text("The Bear")), findsNothing);
      expect(find.byType(NowPlayingCard), findsOneWidget);
      expect(find.byType(CameraCard), findsOneWidget);
      expect(find.byType(DiscoveryCard), findsOneWidget);

      final cwRect = tester.getRect(find.byType(ContinueWatchingCard));
      final npRect = tester.getRect(find.byType(NowPlayingCard));
      final camRect = tester.getRect(find.byType(CameraCard));
      final discRect = tester.getRect(find.byType(DiscoveryCard));
      expect(cwRect.height, closeTo(164, 0.5));
      expect(npRect.height, closeTo(164, 0.5));
      expect(npRect.width, closeTo(242, 0.5));
      expect(camRect.height, closeTo(164, 0.5));
      expect(camRect.width, closeTo(204, 0.5));
      expect(discRect.height, closeTo(164, 0.5));
      expect(discRect.right, lessThanOrEqualTo(960 - 28 + 0.5));

      FocusNode focusOfKey(Key key) => Focus.of(
        tester.element(find.descendant(of: find.byKey(key), matching: find.byType(GestureDetector)).first),
      );

      // Start on Search bar -> Down ALWAYS lands on ContinueWatchingCard first
      expect(focusOfKey(const Key("hero-search-pill")).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(
        Focus.of(tester.element(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.byType(GestureDetector)).first)).hasFocus,
        isTrue,
      );

      // Right across Now Playing (4 buttons) -> Camera -> Discovery
      for (final keyName in [
        "now-playing-prev",
        "now-playing-play-pause",
        "now-playing-next",
        "now-playing-open",
      ]) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        expect(
          Focus.of(tester.element(find.descendant(of: find.byKey(Key(keyName)), matching: find.byType(Icon)))).hasFocus,
          isTrue,
        );
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(
        Focus.of(tester.element(find.descendant(of: find.byType(CameraCard), matching: find.byType(GestureDetector)).first)).hasFocus,
        isTrue,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(focusOfKey(const Key("discovery-card")).hasFocus, isTrue);

      // On Page 1 (peekingOnly == true), Page 2 catalog rows & TV Applications are not mounted
      expect(find.byKey(const ValueKey("feed-row:com.stremio.one")), findsNothing);
      expect(find.byKey(const ValueKey("feed-row:com.netflix.ninja")), findsNothing);
      expect(find.text("TV Applications"), findsNothing);

      // Down from Widgets Row -> focuses peeking Apps row and slides Page 2 to full screen (top == 0)
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      final page2TopAfter = tester.getTopLeft(find.byKey(const Key("peeking-apps-shelf"))).dy;
      expect(page2TopAfter, closeTo(0, 1.0));
      final belowFoldOpacity = tester.widget<Opacity>(
        find.descendant(of: find.byType(AppsUpNextPage), matching: find.byType(Opacity)).first,
      );
      expect(belowFoldOpacity.opacity, 1.0);
      expect(find.byKey(const ValueKey("feed-row:com.stremio.one")), findsOneWidget);
      expect(find.byKey(const ValueKey("feed-row:com.netflix.ninja")), findsOneWidget);
      expect(find.text("TV Applications"), findsOneWidget);

      // Down from peeking Apps row -> moves focus into first Page 2 catalog row
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      final stremioRowFocus = Focus.of(
        tester.element(
          find.descendant(
            of: find.byKey(const ValueKey("feed-row:com.stremio.one")),
            matching: find.byType(GestureDetector),
          ).first,
        ),
      );
      expect(stremioRowFocus.hasFocus, isTrue);

      // Back / Escape on Page 2 -> slides back to Page 1, focuses Search bar, and unmounts below-the-fold rows
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(focusOfKey(const Key("hero-search-pill")).hasFocus, isTrue);
      final page2TopReturned = tester.getTopLeft(find.byKey(const Key("peeking-apps-shelf"))).dy;
      expect(page2TopReturned, closeTo(450, 1.0));
      expect(find.byKey(const ValueKey("feed-row:com.stremio.one")), findsNothing);
      expect(find.text("TV Applications"), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets("homepage Bento cards deduplicate Continue Watching and Discovery against active Stremio Now Playing", (tester) async {
      final env = await _pumpHomepage(
        tester,
        withNowPlaying: true,
        withCamera: true,
        nowPlayingSession: {
          "packageName": TvProgram.stremioPackage,
          "appName": "Stremio",
          "title": "Severance - S02E03",
          "artist": "",
          "album": "",
          "durationMs": 3000000,
          "positionMs": 1200000,
          "speed": 1.0,
          "isPlaying": false,
        },
      );

      // Now Playing shows Severance; Continue Watching skips Severance and shows The Bear; Discovery shows Dune: Part Two.
      expect(find.descendant(of: find.byType(NowPlayingCard), matching: find.text("Severance - S02E03")), findsOneWidget);
      expect(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.text("Severance")), findsNothing);
      expect(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.text("The Bear")), findsOneWidget);
      expect(find.descendant(of: find.byType(DiscoveryCard), matching: find.text("Severance")), findsNothing);
      expect(find.descendant(of: find.byType(DiscoveryCard), matching: find.text("Dune: Part Two")), findsOneWidget);

      // Switching Now Playing to Dune: Part Two (2024) updates both Continue Watching and Discovery dynamically.
      env.mediaChannel.emit({
        "permitted": true,
        "session": {
          "packageName": TvProgram.stremioPackage,
          "appName": "Stremio",
          "title": "Dune: Part Two (2024)",
          "artist": "",
          "album": "",
          "durationMs": 9000000,
          "positionMs": 500000,
          "speed": 1.0,
          "isPlaying": false,
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.descendant(of: find.byType(ContinueWatchingCard), matching: find.text("Severance")), findsOneWidget);
      expect(find.descendant(of: find.byType(DiscoveryCard), matching: find.text("Dune: Part Two")), findsNothing);
      expect(find.descendant(of: find.byType(DiscoveryCard), matching: find.text("Andor")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("binding.handlePopRoute on Page 2 focuses Search without triggering CLOCK/SCREENSAVER or SystemNavigator.pop", (tester) async {
      final platformCalls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call);
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final env = await _pumpHomepage(
        tester,
        withNowPlaying: false,
        withCamera: false,
        backButtonAction: BACK_BUTTON_ACTION_SCREENSAVER,
        useFLauncherApp: true,
      );

      FocusNode focusOfKey(Key key) => Focus.of(
        tester.element(find.descendant(of: find.byKey(key), matching: find.byType(GestureDetector)).first),
      );

      // Navigate down from Search -> Continue Watching -> Page 2 (Peeking Apps)
      expect(focusOfKey(const Key("hero-search-pill")).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(tester.getTopLeft(find.byKey(const Key("peeking-apps-shelf"))).dy, closeTo(0, 1.0));

      // System Back (NavigationChannel.popRoute) while on Page 2 returns to Page 1 Search
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(focusOfKey(const Key("hero-search-pill")).hasFocus, isTrue);
      expect(tester.getTopLeft(find.byKey(const Key("peeking-apps-shelf"))).dy, closeTo(450, 1.0));
      expect(env.launcherState.handleBackNavigationCalls, 0);
      expect(env.apps.startAmbientModeCalls, 0);
      expect(env.launcherState.launcherVisible, isTrue);

      // Also verify with CLOCK action on Page 2
      await env.settings.setBackButtonAction(BACK_BUTTON_ACTION_CLOCK);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.getTopLeft(find.byKey(const Key("peeking-apps-shelf"))).dy, closeTo(0, 1.0));

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      expect(focusOfKey(const Key("hero-search-pill")).hasFocus, isTrue);
      expect(env.launcherState.handleBackNavigationCalls, 0);
      expect(env.launcherState.launcherVisible, isTrue);
      expect(find.byType(AlternativeLauncherView), findsNothing);

      // Now on Page 1: popRoute, Escape, and gameButtonB each invoke handleBackNavigation once
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 1);
      expect(env.launcherState.launcherVisible, isFalse);
      expect(find.byType(AlternativeLauncherView), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 2);
      expect(env.launcherState.launcherVisible, isTrue);
      expect(find.byType(AlternativeLauncherView), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 3);
      expect(env.launcherState.launcherVisible, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 4);
      expect(env.launcherState.launcherVisible, isTrue);

      expect(
        platformCalls.where((c) => c.method == "SystemNavigator.pop"),
        isEmpty,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
