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

    test("prefers a wide thumbnail over a portrait poster", () {
      final program = TvProgram.fromProviderRow(_stremioPreview, TvProgramKind.preview, channelName: "Library - Movies")!;

      expect(program.backdropUri, "https://images.metahub.space/background/large/tt12042730/img");
      expect(program.sourceId, "channel:com.stremio.one/Library - Movies");
      expect(program.metadata, ["2 H 36 MIN"]);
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
  });
}
