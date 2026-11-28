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
import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/gradients.dart';
import 'package:flauncher/models/app.dart';
import 'package:flauncher/models/category.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/launcher_state.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/providers/network_service.dart';
import 'package:flauncher/providers/now_playing_service.dart';
import 'package:flauncher/providers/search_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/providers/wallpaper_service.dart';
import 'package:flauncher/widgets/home/search_modal.dart';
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
  @override
  Future<Map<String, dynamic>> getActiveNetworkInformation() async => {
        "networkType": 1,
        "wirelessSignalLevel": 4,
        "internetAccess": true,
      };

  @override
  void addNetworkChangedListener(void Function(Map<String, dynamic>) listener) {}
}

class _FakeMediaSessionChannel extends MediaSessionChannel {
  @override
  void setSessionChangedHandler(void Function(Map<dynamic, dynamic> payload) handler) {}

  @override
  void clearHandler() {}

  @override
  Future<Map<dynamic, dynamic>?> getState() async => {"permitted": true, "session": null};
}

class _FakeAppsService extends ChangeNotifier implements AppsService {
  final List<App> _apps;
  final Category? _dockCategory;
  final List<LauncherSection> _sections;

  _FakeAppsService({
    required List<App> apps,
    Category? dockCategory,
    List<LauncherSection> sections = const [],
  })  : _apps = apps,
        _dockCategory = dockCategory,
        _sections = sections;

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
  final List<TvProgram> launchedPrograms = [];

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
  Future<void> launch(TvProgram program) async {
    launchedPrograms.add(program);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group("SearchService (Stremio Cinemeta)", () {
    test("parses Cinemeta movie + series catalogs, ranks exact/prefix matches first, and builds Stremio deep-links", () async {
      final List<Uri> requested = [];
      final service = SearchService(
        fetchJson: (uri) async {
          requested.add(uri);
          if (uri.path.contains("/catalog/movie/")) {
            return {
              "metas": [
                {
                  "id": "tt0234215",
                  "type": "movie",
                  "name": "The Matrix Reloaded",
                  "releaseInfo": "2003",
                  "imdbRating": "7.2",
                },
                {
                  "id": "tt0133093",
                  "type": "movie",
                  "name": "The Matrix",
                  "releaseInfo": "1999",
                  "imdbRating": "8.7",
                  "poster": "https://images.metahub.space/poster/medium/tt0133093/img",
                },
                {
                  "id": "invalid-id",
                  "type": "movie",
                  "name": "Should Skip",
                },
              ],
            };
          }
          if (uri.path.contains("/catalog/series/")) {
            return {
              "metas": [
                {
                  "id": "tt0106062",
                  "type": "series",
                  "name": "Matrix",
                  "releaseInfo": "1993-",
                  "imdbRating": "7.9",
                },
              ],
            };
          }
          return null;
        },
      );

      final results = await service.searchCinemeta("matrix");

      expect(requested.length, 2);
      expect(requested.any((u) => u.toString().endsWith("/catalog/movie/top/search=matrix.json")), isTrue);
      expect(requested.any((u) => u.toString().endsWith("/catalog/series/top/search=matrix.json")), isTrue);

      // Exact movie match ("Matrix") ranks before substring match ("The Matrix Reloaded").
      expect(results.movies.map((e) => e.id).toList(), ["tt0133093", "tt0234215"]);
      expect(results.series.map((e) => e.id).toList(), ["tt0106062"]);

      final seriesItem = results.series.first;
      expect(seriesItem.type, "series");
      expect(seriesItem.typeLabel, "Series");
      expect(seriesItem.releaseYear, "1993");
      expect(seriesItem.intentUri, "stremio:///detail/series/tt0106062");
      expect(seriesItem.backdropUri, "https://images.metahub.space/background/medium/tt0106062/img");
      expect(seriesItem.logoUri, "https://images.metahub.space/logo/medium/tt0106062/img");

      final movieProgram = results.movies.first.toTvProgram();
      expect(movieProgram.launchPackageName, TvProgram.stremioPackage);
      expect(movieProgram.intentUri, "stremio:///detail/movie/tt0133093");
    });

    test("FLauncherChannel.startVoiceSearch returns trimmed spoken query or null", () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('me.efesser.flauncher/method');
      String? mockResponse = "  the matrix  ";
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          if (call.method == "startVoiceSearch") {
            return mockResponse;
          }
          return null;
        },
      );
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      final fLauncherChannel = FLauncherChannel();
      expect(await fLauncherChannel.startVoiceSearch(), "the matrix");

      mockResponse = null;
      expect(await fLauncherChannel.startVoiceSearch(), isNull);
    });
  });

  group("SearchModal widget", () {
    testWidgets("renders clean empty state, supports voice & text search, launches Stremio, and navigates via D-pad with zero BackdropFilter", (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      final settingsService = SettingsService(prefs);
      final marqueeService = _FakeMarqueeService();

      final searchService = SearchService(
        fetchJson: (uri) async {
          if (uri.path.contains("/catalog/movie/")) {
            return {
              "metas": [
                {
                  "id": "tt0133093",
                  "type": "movie",
                  "name": "The Matrix",
                  "releaseInfo": "1999",
                  "imdbRating": "8.7",
                },
                {
                  "id": "tt0234215",
                  "type": "movie",
                  "name": "The Matrix Reloaded",
                  "releaseInfo": "2003",
                  "imdbRating": "7.2",
                },
              ],
            };
          }
          if (uri.path.contains("/catalog/series/")) {
            return {
              "metas": [
                {
                  "id": "tt0106062",
                  "type": "series",
                  "name": "Matrix",
                  "releaseInfo": "1993-",
                  "imdbRating": "7.9",
                },
              ],
            };
          }
          return {"metas": []};
        },
      );

      int voiceCalls = 0;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            ChangeNotifierProvider<MarqueeService>.value(value: marqueeService),
          ],
          child: Builder(
            builder: (appContext) => MaterialApp(
              actions: {
                ...WidgetsApp.defaultActions,
                DirectionalFocusIntent: SoundFeedbackDirectionalFocusAction(appContext),
              },
              home: Scaffold(
                body: SearchModal(
                  searchService: searchService,
                  onVoiceSearch: () async {
                    voiceCalls++;
                    return "matrix";
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Zero BackdropFilters for 60fps TV rendering
      expect(find.byType(BackdropFilter), findsNothing);
      // Minimal empty state
      expect(find.text("Search Stremio"), findsOneWidget);

      // Search input pill starts focused (not the TextField, so IME doesn't hijack D-pad)
      final textFieldFocus = Focus.of(tester.element(find.byKey(const Key("search-text-field"))));
      expect(textFieldFocus.hasFocus, isFalse);

      // D-pad Right from search pill -> Voice Mic button
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();

      // Activate Voice Mic button via Select
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(voiceCalls, 1);
      expect(find.text("Movies"), findsOneWidget);
      expect(find.text("Series"), findsAtLeastNWidgets(1));
      expect(find.text("The Matrix"), findsOneWidget);
      expect(find.text("The Matrix Reloaded"), findsOneWidget);
      expect(find.text("Matrix"), findsOneWidget);
      expect(find.byKey(const Key("search-clear-button")), findsOneWidget);

      // Selecting a movie card launches Stremio deep-link
      await tester.tap(find.byKey(const ValueKey("cinemeta-card:tt0133093")));
      await tester.pump();
      expect(marqueeService.launchedPrograms.length, 1);
      expect(marqueeService.launchedPrograms.first.intentUri, "stremio:///detail/movie/tt0133093");
      expect(marqueeService.launchedPrograms.first.launchPackageName, TvProgram.stremioPackage);

      expect(tester.takeException(), isNull);
    });

    testWidgets("supports initialQuery by running Cinemeta search immediately", (tester) async {
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      final settingsService = SettingsService(prefs);
      final marqueeService = _FakeMarqueeService();
      final searchService = SearchService(
        fetchJson: (uri) async {
          if (uri.path.contains("/catalog/movie/")) {
            return {
              "metas": [
                {"id": "tt0133093", "type": "movie", "name": "The Matrix", "releaseInfo": "1999", "imdbRating": "8.7"},
              ],
            };
          }
          return {"metas": []};
        },
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<SettingsService>.value(value: settingsService),
            ChangeNotifierProvider<MarqueeService>.value(value: marqueeService),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SearchModal(
                searchService: searchService,
                initialQuery: "matrix",
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text("The Matrix"), findsOneWidget);
      expect(find.byKey(const Key("search-clear-button")), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets("opens from HeroSearchBar and FLauncher Search key, and closes on Escape", (tester) async {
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

      final dockApp = App(packageName: "com.stremio.one", name: "Stremio", version: "1.0", hidden: false);
      final dockCategory = Category.withApplications(
        id: 1,
        name: "Favorites",
        order: 0,
        applications: [dockApp],
      );

      final appsService = _FakeAppsService(
        dockCategory: dockCategory,
        sections: [dockCategory],
        apps: [dockApp],
      );
      final wallpaperService = _FakeWallpaperService();
      final marqueeService = _FakeMarqueeService();
      final networkService = NetworkService(_FakeFLauncherChannel());
      final nowPlayingService = NowPlayingService(channel: _FakeMediaSessionChannel());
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

      // Duplicate small search button in GlassClockCard is removed
      expect(find.byKey(const Key("clock-search-button")), findsNothing);

      // 1. Open via centered HeroSearchBar pill
      expect(find.byKey(const Key("hero-search-pill")), findsOneWidget);
      await tester.tap(find.byKey(const Key("hero-search-pill")));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(SearchModal), findsOneWidget);

      // Close via Escape
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(SearchModal), findsNothing);

      // 2. Open via hardware Search key (LogicalKeyboardKey.browserSearch)
      await tester.sendKeyEvent(LogicalKeyboardKey.browserSearch);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(SearchModal), findsOneWidget);

      // Close via Escape
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(SearchModal), findsNothing);

      expect(tester.takeException(), isNull);
    });
  });
}
