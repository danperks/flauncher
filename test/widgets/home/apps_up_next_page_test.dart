import 'package:flauncher/custom_traversal_policy.dart';
import 'package:flauncher/models/app.dart';
import 'package:flauncher/models/category.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/widgets/apps_grid.dart';
import 'package:flauncher/widgets/home/apps_up_next_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

App _app(String pkg, String name, {bool hidden = false}) => App(
  packageName: pkg,
  name: name,
  version: "1.0",
  hidden: hidden,
);

TvProgram _program(String pkg, {int id = 1, String title = "Title"}) => TvProgram(
  id: id,
  sourceId: "channel:$pkg/default",
  packageName: pkg,
  kind: TvProgramKind.preview,
  title: title,
  backdropUri: null,
);

// 1x1 transparent PNG
final Uint8List _kTransparentPng = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
  0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _FakeAppsService extends ChangeNotifier implements AppsService {
  final List<App> _apps;

  _FakeAppsService(this._apps);

  @override
  List<App> get applications => _apps;

  @override
  Category? get dockCategory => null;

  @override
  Future<Uint8List> getAppBanner(String packageName) async => _kTransparentPng;

  @override
  Future<Uint8List> getAppIcon(String packageName) async => _kTransparentPng;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMarqueeService extends ChangeNotifier implements MarqueeService {
  final Map<String, List<TvProgram>> _feeds;

  _FakeMarqueeService(this._feeds);

  @override
  Map<String, List<TvProgram>> get appFeeds => _feeds;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSettingsService extends ChangeNotifier implements SettingsService {
  @override
  bool get appHighlightAnimationEnabled => false;

  @override
  bool get showCategoryTitles => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test("orderFeedApps prioritizes Stremio, ITVX, YouTube, Netflix, then dock, then alphabetical", () {
    final apps = [
      _app("com.netflix.ninja", "Netflix"),
      _app("com.tubitv", "Tubi"),
      _app("com.google.android.youtube.tv", "YouTube"),
      _app("com.stremio.one", "Stremio"),
      _app("air.ITVMobilePlayer", "ITVX"),
      _app("bbc.iplayer.android", "BBC iPlayer"),
      _app("com.disney.disneyplus", "Disney+"),
      _app("com.hidden.app", "Hidden", hidden: true),
    ];

    final feeds = {
      "com.netflix.ninja": [_program("com.netflix.ninja")],
      "com.tubitv": [_program("com.tubitv")],
      "com.google.android.youtube.tv": [_program("com.google.android.youtube.tv")],
      "com.stremio.one": [_program("com.stremio.one")],
      "air.ITVMobilePlayer": [_program("air.ITVMobilePlayer")],
      "com.disney.disneyplus": [_program("com.disney.disneyplus")],
      "com.hidden.app": [_program("com.hidden.app")],
    };

    final ordered = orderFeedApps(
      apps,
      feeds,
      dockPackages: ["com.stremio.one", "com.disney.disneyplus"],
    );

    expect(
      ordered.map((a) => a.packageName).toList(),
      [
        "com.stremio.one",
        "air.ITVMobilePlayer",
        "com.google.android.youtube.tv",
        "com.netflix.ninja",
        "com.disney.disneyplus",
        "com.tubitv",
      ],
    );
  });

  test("orderFeedApps places BBC iPlayer, Disney+, Prime Video, and Channel 4 after Netflix", () {
    final apps = [
      _app("com.channel4.ondemand", "Channel 4"),
      _app("com.amazon.amazonvideo.livingroom", "Prime Video"),
      _app("com.disney.disneyplus", "Disney+"),
      _app("bbc.iplayer.android", "BBC iPlayer"),
      _app("com.netflix.ninja", "Netflix"),
    ];
    final feeds = {
      for (final app in apps) app.packageName: [_program(app.packageName)],
    };

    final ordered = orderFeedApps(apps, feeds);
    expect(
      ordered.map((a) => a.packageName).toList(),
      [
        "com.netflix.ninja",
        "bbc.iplayer.android",
        "com.disney.disneyplus",
        "com.amazon.amazonvideo.livingroom",
        "com.channel4.ondemand",
      ],
    );
  });

  test("filterSectionsExcludingPackages removes feed apps, drops empty categories, and does not mutate input", () {
    final stremio = _app("com.stremio.one", "Stremio");
    final netflix = _app("com.netflix.ninja", "Netflix");
    final plex = _app("com.plexapp.android", "Plex");

    final tvApps = Category.withApplications(
      id: 1,
      name: "TV Applications",
      type: CategoryType.grid,
      applications: [stremio, netflix, plex],
    );
    final allFeedCategory = Category.withApplications(
      id: 2,
      name: "Streaming",
      type: CategoryType.row,
      applications: [stremio, netflix],
    );
    final spacer = LauncherSpacer(id: 3, height: 24);

    final filtered = filterSectionsExcludingPackages(
      [tvApps, allFeedCategory, spacer],
      {"com.stremio.one", "com.netflix.ninja"},
    );

    expect(filtered.length, 2);
    expect(filtered[0], isA<Category>());
    final filteredTvApps = filtered[0] as Category;
    expect(filteredTvApps.name, "TV Applications");
    expect(filteredTvApps.applications.map((a) => a.packageName).toList(), ["com.plexapp.android"]);
    expect(filtered[1], same(spacer));

    // Original categories remain untouched.
    expect(tvApps.applications.length, 3);
    expect(allFeedCategory.applications.length, 2);
  });

  testWidgets("AppsUpNextPage deduplicates feed apps from bottom sections and clips horizontal carousel cleanly", (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final stremio = _app("com.stremio.one", "Stremio");
    final netflix = _app("com.netflix.ninja", "Netflix");
    final plex = _app("com.plexapp.android", "Plex");

    final tvApps = Category.withApplications(
      id: 1,
      name: "TV Applications",
      type: CategoryType.grid,
      applications: [stremio, netflix, plex],
    );
    final emptyAfterFilter = Category.withApplications(
      id: 2,
      name: "Streaming Only",
      type: CategoryType.row,
      applications: [stremio, netflix],
    );

    final appsService = _FakeAppsService([stremio, netflix, plex]);
    final marqueeService = _FakeMarqueeService({
      stremio.packageName: [
        for (int i = 0; i < 6; i++) _program(stremio.packageName, id: i, title: "Show $i"),
      ],
      netflix.packageName: [
        _program(netflix.packageName, id: 10, title: "Movie 10"),
      ],
    });
    final settingsService = _FakeSettingsService();
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppsService>.value(value: appsService),
          ChangeNotifierProvider<MarqueeService>.value(value: marqueeService),
          ChangeNotifierProvider<SettingsService>.value(value: settingsService),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: FocusTraversalGroup(
              policy: RowByRowTraversalPolicy(),
              child: AppsUpNextPage(
                sections: [tvApps, emptyAfterFilter],
                scrollController: scrollController,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Feed rows are shown for Stremio and Netflix.
    expect(find.byKey(const ValueKey("feed-row:com.stremio.one")), findsOneWidget);
    expect(find.byKey(const ValueKey("feed-row:com.netflix.ninja")), findsOneWidget);

    // Bottom section omits "Streaming Only" (all apps already in feed rows) and filters TV Applications to Plex only.
    expect(find.text("Streaming Only"), findsNothing);
    expect(find.text("TV Applications"), findsOneWidget);
    final appsGridFinder = find.byType(AppsGrid);
    expect(appsGridFinder, findsOneWidget);
    final AppsGrid appsGrid = tester.widget<AppsGrid>(appsGridFinder);
    expect(appsGrid.applications.map((a) => a.packageName).toList(), ["com.plexapp.android"]);

    // Horizontal catalog ListView clips cleanly to the right of the leading app tile.
    final stremioRow = find.byKey(const ValueKey("feed-row:com.stremio.one"));
    final carouselFinder = find.descendant(of: stremioRow, matching: find.byType(ListView));
    expect(carouselFinder, findsOneWidget);
    final ListView carousel = tester.widget<ListView>(carouselFinder);
    expect(carousel.clipBehavior, Clip.hardEdge);
    final EdgeInsets padding = carousel.padding! as EdgeInsets;
    expect(padding.left, greaterThanOrEqualTo(8));

    final double listLeft = tester.getTopLeft(carouselFinder).dx;
    final double rowLeft = tester.getTopLeft(stremioRow).dx;
    expect(listLeft, greaterThan(rowLeft + 178));

    // Leading app tile and first program card share exact center.dy for RowByRowTraversalPolicy Left/Right traversal.
    final List<Element> tileTapElements = find
        .descendant(of: stremioRow, matching: find.byType(GestureDetector))
        .evaluate()
        .toList();
    expect(tileTapElements.length, greaterThanOrEqualTo(2));
    final FocusNode leadingNode = Focus.of(tileTapElements.first);
    final FocusNode firstCardNode = Focus.of(tileTapElements[1]);
    expect(leadingNode.rect.center.dy.round(), firstCardNode.rect.center.dy.round());

    // Pressing Right from leading tile focuses the first program card, and Left returns to leading tile.
    leadingNode.requestFocus();
    await tester.pump();
    expect(leadingNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(firstCardNode.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(leadingNode.hasFocus, isTrue);
  });

  testWidgets("AppsUpNextPage omits below-the-fold catalog rows & AppsGrid while peekingOnly with dockCategory", (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 0.25;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final stremio = _app("com.stremio.one", "Stremio");
    final netflix = _app("com.netflix.ninja", "Netflix");
    final plex = _app("com.plexapp.android", "Plex");

    final dock = Category.withApplications(
      id: 0,
      name: "Favorites",
      type: CategoryType.row,
      applications: [stremio],
    );
    final tvApps = Category.withApplications(
      id: 1,
      name: "TV Applications",
      type: CategoryType.grid,
      applications: [plex],
    );

    final appsService = _FakeAppsService([stremio, netflix, plex]);
    final marqueeService = _FakeMarqueeService({
      stremio.packageName: [_program(stremio.packageName, id: 1, title: "Show 1")],
      netflix.packageName: [_program(netflix.packageName, id: 2, title: "Movie 2")],
    });
    final settingsService = _FakeSettingsService();
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);

    Widget buildPage({required bool peekingOnly}) => MultiProvider(
      providers: [
        ChangeNotifierProvider<AppsService>.value(value: appsService),
        ChangeNotifierProvider<MarqueeService>.value(value: marqueeService),
        ChangeNotifierProvider<SettingsService>.value(value: settingsService),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: AppsUpNextPage(
            dockCategory: dock,
            peekingOnly: peekingOnly,
            sections: [tvApps],
            scrollController: scrollController,
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildPage(peekingOnly: true));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key("peeking-apps-shelf")), findsOneWidget);
    expect(find.byKey(const ValueKey("feed-row:com.stremio.one")), findsNothing);
    expect(find.byKey(const ValueKey("feed-row:com.netflix.ninja")), findsNothing);
    expect(find.byType(AppsGrid), findsNothing);

    await tester.pumpWidget(buildPage(peekingOnly: false));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey("feed-row:com.stremio.one")), findsOneWidget);
    expect(find.byKey(const ValueKey("feed-row:com.netflix.ninja")), findsOneWidget);
    expect(find.byType(AppsGrid), findsOneWidget);
  });
}
