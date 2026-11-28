import 'package:flauncher/models/app.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/widgets/home/hero_marquee.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_image_mock/network_image_mock.dart';
import 'package:provider/provider.dart';

class _FakeAppsService extends ChangeNotifier implements AppsService {
  final List<App> _apps;

  _FakeAppsService(this._apps);

  @override
  List<App> get applications => _apps;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMarqueeService extends ChangeNotifier implements MarqueeService {
  final List<TvProgram> _items;
  int _index = 0;

  _FakeMarqueeService(this._items);

  @override
  bool get enabled => true;

  @override
  bool get hasPermission => true;

  @override
  List<TvProgram> get items => _items;

  @override
  int get currentIndex => _index;

  @override
  TvProgram? get current => _items.isEmpty ? null : _items[_index % _items.length];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _wrap(Widget child, {required List<TvProgram> items}) => MultiProvider(
  providers: [
    ChangeNotifierProvider<AppsService>.value(
      value: _FakeAppsService([
        App(packageName: TvProgram.stremioPackage, name: "Stremio", version: "1.0", hidden: false),
        App(packageName: TvProgram.itvxPackage, name: "ITVX", version: "1.0", hidden: false),
        App(packageName: TvProgram.youtubePackage, name: "YouTube", version: "1.0", hidden: false),
      ]),
    ),
    ChangeNotifierProvider<MarqueeService>.value(value: _FakeMarqueeService(items)),
  ],
  child: MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      backgroundColor: Colors.black,
      body: SizedBox(width: 500, child: child),
    ),
  ),
);

void main() {
  group("ServiceBadgeIcon", () {
    test("maps all supported streaming packages to their brands and falls back to generic", () {
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.netflixPackage), ServiceBrand.netflix);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.disneyPlusPackage), ServiceBrand.disneyPlus);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.youtubePackage), ServiceBrand.youtube);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.spotifyPackage), ServiceBrand.spotify);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.stremioPackage), ServiceBrand.stremio);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.itvxPackage), ServiceBrand.itvx);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.bbcIplayerPackage), ServiceBrand.bbcIplayer);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.primeVideoPackage), ServiceBrand.primeVideo);
      expect(ServiceBadgeIcon.brandForPackage(TvProgram.channel4Package), ServiceBrand.channel4);
      expect(ServiceBadgeIcon.brandForPackage("com.unknown.player"), ServiceBrand.generic);
    });

    testWidgets("paints every service brand cleanly", (tester) async {
      final packages = [
        TvProgram.netflixPackage,
        TvProgram.disneyPlusPackage,
        TvProgram.youtubePackage,
        TvProgram.spotifyPackage,
        TvProgram.stremioPackage,
        TvProgram.itvxPackage,
        TvProgram.bbcIplayerPackage,
        TvProgram.primeVideoPackage,
        TvProgram.channel4Package,
        "com.unknown.app",
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Wrap(
              spacing: 12,
              children: [
                for (final pkg in packages) ServiceBadgeIcon(packageName: pkg, height: 24),
              ],
            ),
          ),
        ),
      );

      expect(find.byType(ServiceBadgeIcon), findsNWidgets(packages.length));
    });
  });

  group("HeroDetails", () {
    testWidgets("renders transparent clearlogo image and top-left monochrome service icon without FROM text", (tester) async {
      await mockNetworkImagesFor(() async {
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        final stremioProgram = TvProgram(
          id: 1,
          sourceId: "channel:com.stremio.one/Continue Watching",
          packageName: TvProgram.stremioPackage,
          kind: TvProgramKind.preview,
          channelName: "Continue Watching",
          title: "Project Hail Mary",
          backdropUri: "https://images.metahub.space/background/large/tt12042730/img",
          logoUri: "https://images.metahub.space/logo/medium/tt12042730/img",
        );

        await tester.pumpWidget(_wrap(HeroDetails(focusNode: focusNode), items: [stremioProgram]));
        await tester.pump();

        expect(find.byType(ServiceBadgeIcon), findsOneWidget);
        expect(tester.widget<ServiceBadgeIcon>(find.byType(ServiceBadgeIcon)).brand, ServiceBrand.stremio);
        expect(find.text("Continue Watching"), findsOneWidget);
        expect(find.text("FROM"), findsNothing);
        expect(find.byKey(const ValueKey("https://images.metahub.space/logo/medium/tt12042730/img")), findsOneWidget);
      });
    });

    testWidgets("falls back to bold white text title when logoUri is null", (tester) async {
      final focusNode = FocusNode();
      addTearDown(focusNode.dispose);

      final youtubeProgram = TvProgram(
        id: 2,
        sourceId: "channel:com.google.android.youtube.tv/Recommended for you",
        packageName: TvProgram.youtubePackage,
        kind: TvProgramKind.preview,
        channelName: "Recommended for you",
        title: "A YouTube Video Title",
        backdropUri: "https://i.ytimg.com/vi/123/sddefault.jpg",
      );

      await tester.pumpWidget(_wrap(HeroDetails(focusNode: focusNode), items: [youtubeProgram]));
      await tester.pump();

      expect(find.byType(ServiceBadgeIcon), findsOneWidget);
      expect(tester.widget<ServiceBadgeIcon>(find.byType(ServiceBadgeIcon)).brand, ServiceBrand.youtube);
      expect(find.text("A YouTube Video Title"), findsOneWidget);
      expect(find.text("FROM"), findsNothing);
    });
  });
}
