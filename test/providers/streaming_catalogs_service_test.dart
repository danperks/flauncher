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
import 'package:flauncher/providers/streaming_catalogs_service.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _meta({
  required String id,
  required String type,
  required String name,
  String? background,
  String? logo,
  String? rating,
  String? releaseInfo,
}) => {
  "id": id,
  "type": type,
  "name": name,
  if (background != null) "background": background,
  if (logo != null) "logo": logo,
  if (rating != null) "imdbRating": rating,
  if (releaseInfo != null) "releaseInfo": releaseInfo,
};

void main() {
  group("TvProgram.fromStreamingCatalogMeta", () {
    test("parses Stremio deep-link, high-res backdrop, clearlogo, and year/rating subtitle", () {
      final program = TvProgram.fromStreamingCatalogMeta(
        _meta(
          id: "tt21906238",
          type: "series",
          name: "Rivals",
          background: "https://images.metahub.space/background/medium/tt21906238/img",
          logo: "https://images.metahub.space/logo/medium/tt21906238/img",
          rating: "7.9",
          releaseInfo: "2024–",
        ),
        packageName: TvProgram.disneyPlusPackage,
        catalogId: "dnp",
        channelName: "Disney+",
      )!;

      expect(program.isStreamingCatalog, isTrue);
      expect(program.packageName, TvProgram.disneyPlusPackage);
      expect(program.launchPackageName, TvProgram.stremioPackage);
      expect(program.intentUri, "stremio:///detail/series/tt21906238");
      expect(program.backdropUri, "https://images.metahub.space/background/large/tt21906238/img");
      expect(program.logoUri, "https://images.metahub.space/logo/medium/tt21906238/img");
      expect(program.cardSubtitle, "2024 · ★ 7.9");
    });

    test("preserves live.metahub.space medium URLs and falls back to metahub when artwork omitted", () {
      final liveProgram = TvProgram.fromStreamingCatalogMeta(
        _meta(
          id: "tt41492493",
          type: "series",
          name: "The Witch Farm",
          background: "https://live.metahub.space/background/medium/tt41492493/img",
          releaseInfo: "2026–",
        ),
        packageName: TvProgram.bbcIplayerPackage,
        catalogId: "bbc",
      )!;

      expect(liveProgram.backdropUri, "https://live.metahub.space/background/medium/tt41492493/img");
      expect(liveProgram.logoUri, "https://images.metahub.space/logo/medium/tt41492493/img");
      expect(liveProgram.cardSubtitle, "2026");

      final fallbackProgram = TvProgram.fromStreamingCatalogMeta(
        _meta(id: "tt1392170", type: "movie", name: "The Hunger Games", rating: "7.2"),
        packageName: TvProgram.bbcIplayerPackage,
        catalogId: "bbc",
      )!;
      expect(fallbackProgram.backdropUri, "https://images.metahub.space/background/large/tt1392170/img");
      expect(fallbackProgram.intentUri, "stremio:///detail/movie/tt1392170");
      expect(fallbackProgram.cardSubtitle, "★ 7.2");
    });

    test("skips entries without a valid IMDb ID, name, or type", () {
      expect(
        TvProgram.fromStreamingCatalogMeta(
          _meta(id: "tmdb:123", type: "movie", name: "No IMDb"),
          packageName: TvProgram.primeVideoPackage,
          catalogId: "amp",
        ),
        isNull,
      );
      expect(
        TvProgram.fromStreamingCatalogMeta(
          _meta(id: "tt1234567", type: "channel", name: "Not Movie Or Series"),
          packageName: TvProgram.primeVideoPackage,
          catalogId: "amp",
        ),
        isNull,
      );
    });
  });

  group("StreamingCatalogsService", () {
    test("fetches only installed non-excluded UK providers, interleaves series/movies, and dedupes", () async {
      final List<Uri> requestedUris = [];
      final service = StreamingCatalogsService(
        fetchJson: (uri) async {
          requestedUris.add(uri);
          if (uri.path.endsWith("/series/bbc.json")) {
            return {
              "metas": [
                _meta(id: "tt1000001", type: "series", name: "Show A", releaseInfo: "2025", rating: "8.1"),
                _meta(id: "tt1000002", type: "series", name: "Show B", releaseInfo: "2024", rating: "7.4"),
              ],
            };
          }
          if (uri.path.endsWith("/movie/bbc.json")) {
            return {
              "metas": [
                _meta(id: "tt2000001", type: "movie", name: "Movie A", releaseInfo: "2023", rating: "7.8"),
                _meta(id: "tt1000001", type: "series", name: "Show A", releaseInfo: "2025", rating: "8.1"),
              ],
            };
          }
          return {"metas": []};
        },
      );

      final feeds = await service.fetchForPackages(
        {TvProgram.bbcIplayerPackage, TvProgram.disneyPlusPackage},
        excludePackages: {TvProgram.disneyPlusPackage},
      );

      expect(feeds.keys, [TvProgram.bbcIplayerPackage]);
      expect(
        feeds[TvProgram.bbcIplayerPackage]!.map((p) => p.title).toList(),
        ["Show A", "Movie A", "Show B"],
      );
      expect(
        feeds[TvProgram.bbcIplayerPackage]!.map((p) => p.intentUri).toList(),
        [
          "stremio:///detail/series/tt1000001",
          "stremio:///detail/movie/tt2000001",
          "stremio:///detail/series/tt1000002",
        ],
      );
      expect(requestedUris.length, 2);
      expect(requestedUris.every((u) => u.path.contains("/bbc.json")), isTrue);
    });

    test("caches responses within TTL and refreshes after TTL expires", () async {
      DateTime clock = DateTime(2026, 11, 28, 10, 0);
      int fetchCount = 0;

      final service = StreamingCatalogsService(
        cacheTtl: const Duration(minutes: 45),
        now: () => clock,
        fetchJson: (uri) async {
          fetchCount++;
          if (uri.path.endsWith("/series/dnp.json")) {
            return {
              "metas": [_meta(id: "tt3000001", type: "series", name: "Disney Show $fetchCount")],
            };
          }
          return {"metas": []};
        },
      );

      final first = await service.fetchForPackages({TvProgram.disneyPlusPackage});
      expect(fetchCount, 2);
      expect(first[TvProgram.disneyPlusPackage]!.first.title, "Disney Show 1");
      expect(service.needsRefresh({TvProgram.disneyPlusPackage}), isFalse);

      // Within TTL: returns cached without hitting network.
      clock = clock.add(const Duration(minutes: 20));
      final second = await service.fetchForPackages({TvProgram.disneyPlusPackage});
      expect(fetchCount, 2);
      expect(second[TvProgram.disneyPlusPackage]!.first.title, "Disney Show 1");

      // After TTL: refreshes from network.
      clock = clock.add(const Duration(minutes: 30));
      expect(service.needsRefresh({TvProgram.disneyPlusPackage}), isTrue);
      final third = await service.fetchForPackages({TvProgram.disneyPlusPackage});
      expect(fetchCount, 4);
      expect(third[TvProgram.disneyPlusPackage]!.first.title, "Disney Show 3");
    });

    test("retains stale cache and never throws when network fails", () async {
      DateTime clock = DateTime(2026, 11, 28, 10, 0);
      bool shouldFail = false;

      final service = StreamingCatalogsService(
        cacheTtl: const Duration(minutes: 30),
        now: () => clock,
        fetchJson: (uri) async {
          if (shouldFail) {
            throw Exception("offline");
          }
          if (uri.path.endsWith("/series/amp.json")) {
            return {
              "metas": [_meta(id: "tt4000001", type: "series", name: "Prime Show")],
            };
          }
          return {"metas": []};
        },
      );

      final initial = await service.fetchForPackages({TvProgram.primeVideoPackage});
      expect(initial[TvProgram.primeVideoPackage]!.first.title, "Prime Show");

      clock = clock.add(const Duration(minutes: 60));
      shouldFail = true;

      final fallback = await service.fetchForPackages({TvProgram.primeVideoPackage});
      expect(fallback[TvProgram.primeVideoPackage]!.first.title, "Prime Show");
    });
  });
}
