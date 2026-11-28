import 'dart:async';
import 'dart:typed_data';

import 'package:flauncher/database.dart';
import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/models/app.dart';
import 'package:flauncher/models/category.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/marquee_metadata_enricher.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/providers/streaming_catalogs_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FakeChannel extends FLauncherChannel {
  final Completer<List<Map<dynamic, dynamic>>> appsCompleter = Completer();
  final Map<String, int> bannerCalls = {};
  final Map<String, int> iconCalls = {};
  void Function(Map<String, dynamic>)? appsChangedListener;

  @override
  Future<List<Map<dynamic, dynamic>>> getApplications() => appsCompleter.future;

  @override
  Future<bool> applicationExists(String packageName) async => true;

  @override
  Future<Uint8List> getApplicationBanner(String packageName) async {
    bannerCalls[packageName] = (bannerCalls[packageName] ?? 0) + 1;
    return Uint8List.fromList([1, 2, 3]);
  }

  @override
  Future<Uint8List> getApplicationIcon(String packageName) async {
    iconCalls[packageName] = (iconCalls[packageName] ?? 0) + 1;
    return Uint8List.fromList([4, 5, 6]);
  }

  @override
  void addAppsChangedListener(void Function(Map<String, dynamic>) listener) {
    appsChangedListener = listener;
  }

  @override
  Future<bool> hasTvListingsPermission() async => true;

  @override
  Future<List<Map<dynamic, dynamic>>> getTvChannels() async => [
        {"_id": 1, "package_name": TvProgram.stremioPackage, "display_name": "Continue Watching"},
      ];

  @override
  Future<List<Map<dynamic, dynamic>>> getTvPreviewPrograms() async => [
        {
          "_id": 10,
          "channel_id": 1,
          "package_name": TvProgram.stremioPackage,
          "title": "Severance",
          "poster_art_uri": "https://example.com/sev.jpg",
        },
      ];

  @override
  Future<List<Map<dynamic, dynamic>>> getTvWatchNextPrograms() async => const [];
}

class _FakeDatabase implements FLauncherDatabase {
  @override
  bool wasCreated;

  final List<App> _apps;
  final List<Category> _categories;
  final List<AppCategory> _appCategories;
  final List<LauncherSpacer> _spacers;
  int persistCalls = 0;

  _FakeDatabase({
    required this.wasCreated,
    required List<App> apps,
    required List<Category> categories,
    required List<AppCategory> appCategories,
  })  : _apps = apps,
        _categories = categories,
        _appCategories = appCategories,
        _spacers = const [];

  @override
  Future<List<App>> getApplications() async => _apps;

  @override
  Future<List<Category>> getCategories() async => _categories;

  @override
  Future<List<AppCategory>> getAppsCategories() async => _appCategories;

  @override
  Future<List<LauncherSpacer>> getLauncherSpacers() async => _spacers;

  @override
  Future<void> persistApps(Iterable<AppsCompanion> applications) async {
    persistCalls++;
  }

  @override
  Future<void> deleteApps(List<String> packageNames) async {}

  @override
  Future<T> transaction<T>(Future<T> Function() action, {bool requireNew = false}) => action();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TrackingStreamingCatalogsService extends StreamingCatalogsService {
  int fetchCalls = 0;

  @override
  bool needsRefresh(Set<String> installedPackages, {Set<String> excludePackages = const {}}) =>
      installedPackages.isNotEmpty;

  @override
  Future<Map<String, List<TvProgram>>> fetchForPackages(
    Set<String> installedPackages, {
    Set<String> excludePackages = const {},
    int maxItemsPerApp = 20,
  }) async {
    fetchCalls++;
    return const {};
  }
}

class _TrackingEnricher extends MarqueeMetadataEnricher {
  int enrichCalls = 0;

  @override
  bool shouldEnrich(TvProgram program) => program.logoUri == null;

  @override
  Future<TvProgram> enrich(TvProgram program) async {
    enrichCalls++;
    return program;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test("AppsService initializes immediately from SQLite before getApplications() completes and caches banners/icons", () async {
    final channel = _FakeChannel();
    final stremio = App(
      packageName: TvProgram.stremioPackage,
      name: "Stremio",
      version: "1.0",
      hidden: false,
    );
    final dock = Category(id: 1, name: "Favorites", order: 0);
    final db = _FakeDatabase(
      wasCreated: false,
      apps: [stremio],
      categories: [dock],
      appCategories: [
        const AppCategory(categoryId: 1, appPackageName: TvProgram.stremioPackage, order: 0),
      ],
    );

    final service = AppsService(channel, db);
    int notifications = 0;
    service.addListener(() => notifications++);

    // Flush microtasks for SQLite reads while channel.getApplications() is still pending.
    await Future<void>.delayed(Duration.zero);

    expect(service.initialized, isTrue);
    expect(service.applications.map((a) => a.packageName), [TvProgram.stremioPackage]);
    expect(service.dockCategory?.applications.length, 1);
    expect(notifications, 1);

    // Banner and icon fetches are memoized per package in Dart.
    await service.getAppBanner(TvProgram.stremioPackage);
    await service.getAppBanner(TvProgram.stremioPackage);
    await service.getAppIcon(TvProgram.stremioPackage);
    await service.getAppIcon(TvProgram.stremioPackage);
    expect(channel.bannerCalls[TvProgram.stremioPackage], 1);
    expect(channel.iconCalls[TvProgram.stremioPackage], 1);

    // Completing getApplications() with unchanged apps does not trigger redundant notifyListeners() or DB writes.
    channel.appsCompleter.complete([
      {
        "packageName": TvProgram.stremioPackage,
        "name": "Stremio",
        "version": "1.0",
        "sideloaded": false,
      },
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(db.persistCalls, 0);
    expect(notifications, 1);

    // PACKAGE_CHANGED invalidates cached banner/icon so subsequent fetch hits the channel again.
    channel.appsChangedListener?.call({
      "action": "PACKAGE_CHANGED",
      "activityInfo": {
        "packageName": TvProgram.stremioPackage,
        "name": "Stremio",
        "version": "1.1",
        "sideloaded": false,
      },
    });
    await Future<void>.delayed(Duration.zero);
    await service.getAppBanner(TvProgram.stremioPackage);
    expect(channel.bannerCalls[TvProgram.stremioPackage], 2);

    service.dispose();
  });

  test("MarqueeService populates local TvProvider items immediately and defers external HTTP calls on cold start", () async {
    SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    final settings = SettingsService(prefs);

    final channel = _FakeChannel();
    final stremio = App(
      packageName: TvProgram.stremioPackage,
      name: "Stremio",
      version: "1.0",
      hidden: false,
    );
    final db = _FakeDatabase(
      wasCreated: false,
      apps: [stremio],
      categories: [Category(id: 1, name: "Favorites", order: 0)],
      appCategories: [
        const AppCategory(categoryId: 1, appPackageName: TvProgram.stremioPackage, order: 0),
      ],
    );
    final appsService = AppsService(channel, db);
    await Future<void>.delayed(Duration.zero);

    final catalogs = _TrackingStreamingCatalogsService();
    final enricher = _TrackingEnricher();
    final marquee = MarqueeService(
      channel,
      settings,
      appsService,
      catalogs,
      enricher,
      const Duration(milliseconds: 80),
    );
    addTearDown(() {
      marquee.dispose();
      appsService.dispose();
    });

    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(marquee.loaded, isTrue);
    expect(marquee.items.map((p) => p.title), ["Severance"]);
    expect(catalogs.fetchCalls, 0);
    expect(enricher.enrichCalls, 0);

    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(catalogs.fetchCalls, 1);
    expect(enricher.enrichCalls, 1);
  });
}
