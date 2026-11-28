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

import 'package:flauncher/models/tv_program.dart';
import 'package:flutter_test/flutter_test.dart';

// Rows trimmed from what the TvProvider returns on a TCL Google TV.
final Map<String, dynamic> _itvxWatchNext = {
  "_id": 3,
  "package_name": "air.ITVMobilePlayer",
  "title": "The Party",
  "episode_title": "The Party",
  "season_display_number": "1",
  "episode_display_number": "2",
  "canonical_genre": "",
  "duration_millis": 3600000,
  "poster_art_uri": "https://ovp.itv.com/v2/images/programme/ryhxvkz/itv_hub/08_Episodic/16x9?distributionPartner=&fallback=standard&treatment=title&w=460",
  "poster_art_aspect_ratio": 0,
  "intent_uri": "https://app.10ft.itv.com/androidtv?productionId=10_1766_0002.001&referrer=googlecw",
  "last_playback_position_millis": 1080000,
  "last_engagement_time_utc_millis": 1793638078000,
  "browsable": 1,
};

final Map<String, dynamic> _stremioPreview = {
  "_id": 40,
  "package_name": "com.stremio.one",
  "channel_id": 301,
  "title": "Project Hail Mary",
  "duration_millis": 9391709,
  "poster_art_uri": "https://images.metahub.space/poster/small/tt12042730/img",
  "poster_art_aspect_ratio": 5,
  "thumbnail_uri": "https://images.metahub.space/background/medium/tt12042730/img",
  "intent_uri": "stremio:///detail/movie/tt12042730",
  "browsable": 1,
};

Map<String, dynamic> _youtubePreview(int id) => {
  "_id": id,
  "package_name": "com.google.android.youtube.tv",
  "channel_id": 7,
  "title": "Video $id",
  "poster_art_uri": "https://i.ytimg.com/vi/$id/sddefault.jpg",
  "intent_uri": "intent://www.youtube.com/watch?v=$id#Intent;scheme=https;package=com.google.android.youtube.tv;end",
  "weight": id,
};

void main() {
  group("TvProgram.fromProviderRow", () {
    test("parses an ITVX Watch Next row with high resolution artwork", () {
      final program = TvProgram.fromProviderRow(_itvxWatchNext, TvProgramKind.watchNext)!;

      expect(program.sourceId, "watch_next:air.ITVMobilePlayer");
      expect(program.backdropUri, contains("&w=1920"));
      expect(program.backdropUri, isNot(contains("w=460")));
      expect(program.episodeTitle, isNull);
      expect(program.genres, isEmpty);
      expect(program.metadata, ["S1 E2", "1 H"]);
      expect(program.progress, closeTo(0.3, 0.001));
      expect(program.intentUri, startsWith("https://app.10ft.itv.com/"));
    });

    test("prefers a wide thumbnail over a portrait poster and derives Stremio logoUri", () {
      final program = TvProgram.fromProviderRow(_stremioPreview, TvProgramKind.preview, channelName: "Library - Movies")!;

      expect(program.backdropUri, "https://images.metahub.space/background/large/tt12042730/img");
      expect(program.logoUri, "https://images.metahub.space/logo/medium/tt12042730/img");
      expect(program.sourceId, "channel:com.stremio.one/Library - Movies");
      expect(program.metadata, ["2 H 36 MIN"]);
    });

    test("upgrades Stremio portrait-only poster to Metahub 16:9 background and extracts IMDb ID", () {
      final program = TvProgram.fromProviderRow({
        "_id": 41,
        "package_name": "com.stremio.one",
        "channel_id": 300,
        "title": "South Park",
        "poster_art_uri": "https://images.metahub.space/poster/small/tt0121955/img",
        "poster_art_aspect_ratio": 5,
        "intent_uri": "stremio:///detail/series/tt0121955/tt0121955%3A7%3A5?autoPlay=true",
        "browsable": 1,
      }, TvProgramKind.preview, channelName: "Continue Watching")!;

      expect(program.logoUri, "https://images.metahub.space/logo/medium/tt0121955/img");
      expect(program.backdropUri, "https://images.metahub.space/background/large/tt0121955/img");
    });

    test("extracts IMDb ID from poster/thumbnail URI when intentUri lacks one", () {
      expect(
        TvProgram.extractImdbId(
          intentUri: "stremio:///detail/movie/kitsu:12345",
          posterUri: "https://images.metahub.space/poster/medium/tt31510819/img",
        ),
        "tt31510819",
      );
      expect(
        TvProgram.extractImdbId(intentUri: "https://www.youtube.com/watch?v=abc"),
        isNull,
      );
    });

    test("formats metadata, content rating and percentage reviews", () {
      final program = TvProgram.fromProviderRow({
        ..._stremioPreview,
        "canonical_genre": "MOVIES,DRAMA_AND_SOAPS,COMEDY",
        "release_date": "2026-10-19T16:51:33Z",
        "content_rating": "com.android.tv/UK_TV/UK_TV_15",
        "review_rating": "67",
        "review_rating_style": 2,
      }, TvProgramKind.preview)!;

      expect(program.metadata, ["2026", "MOVIES, DRAMA AND SOAPS", "2 H 36 MIN", "15"]);
      expect(program.reviewRating, "67%");
    });

    test("skips rows without artwork, title or that are not browsable", () {
      expect(TvProgram.fromProviderRow({..._itvxWatchNext, "poster_art_uri": null}, TvProgramKind.watchNext), isNull);
      expect(TvProgram.fromProviderRow({..._itvxWatchNext, "title": " "}, TvProgramKind.watchNext), isNull);
      expect(TvProgram.fromProviderRow({..._itvxWatchNext, "browsable": 0}, TvProgramKind.watchNext), isNull);
    });
  });

  group("MarqueeCatalog", () {
    final catalog = MarqueeCatalog.fromProviderRows(
      channels: [
        {"_id": 7, "package_name": "com.google.android.youtube.tv", "display_name": "Recommended for you"},
        {"_id": 301, "package_name": "com.stremio.one", "display_name": "Library - Movies"},
      ],
      previewPrograms: [_youtubePreview(1), _youtubePreview(2), _youtubePreview(3), _stremioPreview],
      watchNextPrograms: [_itvxWatchNext],
    );

    test("groups programs into sources", () {
      expect(catalog.sources.map((source) => (source.id, source.programCount)), [
        ("watch_next:air.ITVMobilePlayer", 1),
        ("channel:com.google.android.youtube.tv/Recommended for you", 3),
        ("channel:com.stremio.one/Library - Movies", 1),
      ]);
    });

    test("interleaves sources, Watch Next first and heaviest previews first", () {
      expect(catalog.programs.map((program) => program.title),
          ["The Party", "Video 3", "Project Hail Mary", "Video 2", "Video 1"]);
    });

    test("restricts to launchable packages", () {
      final restricted = catalog.restrictedTo({"air.ITVMobilePlayer", "com.stremio.one"});
      expect(restricted.sources.map((source) => source.packageName), ["air.ITVMobilePlayer", "com.stremio.one"]);
      expect(restricted.programs.map((program) => program.title), ["The Party", "Project Hail Mary"]);
    });

    test("excludes disabled sources", () {
      final programs = catalog.programsExcluding({"channel:com.google.android.youtube.tv/Recommended for you"});
      expect(programs.map((program) => program.title), ["The Party", "Project Hail Mary"]);
    });

    test("curates Stremio with Continue Watching first, then Series, then Movies, deduped", () {
      final curated = MarqueeCatalog.fromProviderRows(
        channels: [
          {"_id": 300, "package_name": "com.stremio.one", "display_name": "Continue Watching", "internal_provider_id": "continue_watching_channel"},
          {"_id": 301, "package_name": "com.stremio.one", "display_name": "Library - Movies", "internal_provider_id": "library_movie_channel"},
          {"_id": 302, "package_name": "com.stremio.one", "display_name": "Library - Series", "internal_provider_id": "library_series_channel"},
        ],
        previewPrograms: [
          {..._stremioPreview, "_id": 1, "channel_id": 301, "title": "Project Hail Mary"},
          {..._stremioPreview, "_id": 2, "channel_id": 302, "title": "South Park", "season_display_number": "7", "episode_display_number": "4", "intent_uri": "stremio:///detail/series/tt0121955"},
          {..._stremioPreview, "_id": 3, "channel_id": 302, "title": "MobLand", "season_display_number": "2", "episode_display_number": "10", "intent_uri": "stremio:///detail/series/tt31510819"},
          {..._stremioPreview, "_id": 4, "channel_id": 300, "title": "South Park", "season_display_number": "7", "episode_display_number": "5", "intent_uri": "stremio:///detail/series/tt0121955/tt0121955%3A7%3A5?autoPlay=true"},
        ],
        watchNextPrograms: const [],
      );

      final stremioFeed = curated.programsByPackage["com.stremio.one"]!;
      expect(stremioFeed.map((p) => p.title), ["South Park", "MobLand", "Project Hail Mary"]);
      // Continue Watching entry won over Library - Series duplicate.
      expect(stremioFeed.first.episodeNumber, "5");
      expect(stremioFeed.first.cardSubtitle, "S7 E5");
    });

    test("curates YouTube Page 2 feed to Recommended (yt_158) and excludes Free movies & YouTube Music", () {
      final curated = MarqueeCatalog.fromProviderRows(
        channels: [
          {"_id": 8, "package_name": "com.google.android.youtube.tv", "display_name": "Trending", "system_channel_key": "yt_249"},
          {"_id": 7, "package_name": "com.google.android.youtube.tv", "display_name": "Recommended for you", "system_channel_key": "yt_158"},
          {"_id": 12, "package_name": "com.google.android.youtube.tv", "display_name": "Free movies from YouTube", "system_channel_key": "yt_502"},
          {"_id": 486, "package_name": "com.google.android.youtube.tv", "display_name": "YouTube Music", "system_channel_key": "yt_828"},
        ],
        previewPrograms: [
          {..._youtubePreview(10), "channel_id": 8, "title": "Trend 1", "weight": 0, "short_description": "TrendChan • 1 day ago"},
          {..._youtubePreview(11), "channel_id": 7, "title": "Rec 1", "weight": 0, "short_description": "RecChan • 2 hours ago"},
          {..._youtubePreview(12), "channel_id": 12, "title": "Free Movie 1", "weight": 0},
          {..._youtubePreview(13), "channel_id": 486, "title": "Music Mix", "weight": 0},
        ],
        watchNextPrograms: const [],
      );

      final ytFeed = curated.programsByPackage["com.google.android.youtube.tv"]!;
      expect(ytFeed.map((p) => p.title), ["Rec 1"]);
      expect(ytFeed.first.cardSubtitle, "RecChan • 2 hours ago");
    });

    test("default marquee excludes low-signal channels, prioritizes Watch Next & Continue Watching, and supports manual opt-in", () {
      final curated = MarqueeCatalog.fromProviderRows(
        channels: [
          {"_id": 1, "package_name": "com.google.android.videos", "display_name": "Top-selling movies"},
          {"_id": 5, "package_name": "com.netflix.ninja", "display_name": "Netflix"},
          {"_id": 7, "package_name": "com.google.android.youtube.tv", "display_name": "Recommended for you", "system_channel_key": "yt_158"},
          {"_id": 8, "package_name": "com.google.android.youtube.tv", "display_name": "Trending", "system_channel_key": "yt_249"},
          {"_id": 12, "package_name": "com.google.android.youtube.tv", "display_name": "Free movies from YouTube", "system_channel_key": "yt_502"},
          {"_id": 486, "package_name": "com.google.android.youtube.tv", "display_name": "YouTube Music", "system_channel_key": "yt_828"},
          {"_id": 300, "package_name": "com.stremio.one", "display_name": "Continue Watching", "internal_provider_id": "continue_watching_channel"},
          {"_id": 301, "package_name": "com.stremio.one", "display_name": "Library - Movies", "internal_provider_id": "library_movie_channel"},
          {"_id": 502, "package_name": "com.tubitv", "display_name": "Featured on Tubi"},
        ],
        previewPrograms: [
          {..._stremioPreview, "_id": 1, "package_name": "com.google.android.videos", "channel_id": 1, "title": "Play Movie"},
          {..._stremioPreview, "_id": 2, "package_name": "com.tubitv", "channel_id": 502, "title": "Tubi Promo"},
          {..._youtubePreview(10), "channel_id": 8, "title": "YT Trending", "weight": 0},
          {..._youtubePreview(11), "channel_id": 12, "title": "YT Free Movie", "weight": 0},
          {..._youtubePreview(12), "channel_id": 486, "title": "YT Music", "weight": 0},
          {..._youtubePreview(13), "channel_id": 7, "title": "YT Rec", "weight": 0},
          {..._stremioPreview, "_id": 3, "package_name": "com.netflix.ninja", "channel_id": 5, "title": "Netflix Show"},
          {..._stremioPreview, "_id": 4, "channel_id": 301, "title": "Stremio Movie"},
          {..._stremioPreview, "_id": 5, "channel_id": 300, "title": "Stremio CW"},
        ],
        watchNextPrograms: [_itvxWatchNext],
      );

      final defaultItems = curated.programsForMarquee();
      expect(
        defaultItems.map((p) => p.title),
        ["The Party", "Stremio CW", "YT Rec", "Netflix Show", "Stremio Movie"],
      );

      // Manual opt-in to YouTube Trending includes it.
      final withTrending = curated.programsForMarquee(
        enabledSourceIds: {"channel:com.google.android.youtube.tv/Trending"},
      );
      expect(withTrending.map((p) => p.title), contains("YT Trending"));
      expect(withTrending.map((p) => p.title), isNot(contains("YT Music")));
    });

    test("curates ITVX Watch Next sorted by recency with resume progress threshold", () {
      final curated = MarqueeCatalog.fromProviderRows(
        channels: const [],
        previewPrograms: const [],
        watchNextPrograms: [
          {..._itvxWatchNext, "_id": 1, "title": "Older Show", "last_engagement_time_utc_millis": 1000, "last_playback_position_millis": 1, "intent_uri": "https://app.10ft.itv.com/1"},
          {..._itvxWatchNext, "_id": 2, "title": "Newer Show", "last_engagement_time_utc_millis": 2000, "last_playback_position_millis": 1080000, "intent_uri": "https://app.10ft.itv.com/2"},
        ],
      );

      final itvxFeed = curated.programsByPackage["air.ITVMobilePlayer"]!;
      expect(itvxFeed.map((p) => p.title), ["Newer Show", "Older Show"]);
      expect(itvxFeed[0].hasResumeProgress, isTrue);
      expect(itvxFeed[1].hasResumeProgress, isFalse);
    });
  });
}
