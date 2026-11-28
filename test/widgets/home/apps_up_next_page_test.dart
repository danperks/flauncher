import 'package:flauncher/models/app.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/widgets/home/apps_up_next_page.dart';
import 'package:flutter_test/flutter_test.dart';

App _app(String pkg, String name, {bool hidden = false}) => App(
  packageName: pkg,
  name: name,
  version: "1.0",
  hidden: hidden,
);

TvProgram _program(String pkg) => TvProgram(
  id: 1,
  sourceId: "channel:$pkg/default",
  packageName: pkg,
  kind: TvProgramKind.preview,
  title: "Title",
  backdropUri: "https://example.com/img.jpg",
);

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
}
