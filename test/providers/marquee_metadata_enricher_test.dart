import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/marquee_metadata_enricher.dart';
import 'package:flutter_test/flutter_test.dart';

TvProgram _program({
  required String packageName,
  required String title,
  String? logoUri,
  String? seasonNumber,
  String? episodeNumber,
  String? releaseYear,
}) => TvProgram(
  id: 1,
  sourceId: "watch_next:$packageName",
  packageName: packageName,
  kind: TvProgramKind.watchNext,
  title: title,
  backdropUri: "https://example.com/bg.jpg",
  logoUri: logoUri,
  seasonNumber: seasonNumber,
  episodeNumber: episodeNumber,
  releaseYear: releaseYear,
);

void main() {
  group("MarqueeMetadataEnricher title normalization & matching", () {
    test("normalizes punctuation, apostrophes, ampersands, and case", () {
      expect(
        MarqueeMetadataEnricher.normalizeTitle("I'm a Celebrity, Get Me Out of Here!"),
        "im a celebrity get me out of here",
      );
      expect(
        MarqueeMetadataEnricher.normalizeTitle("I’m a Celebrity... Get Me Out of Here!"),
        "im a celebrity get me out of here",
      );
      expect(
        MarqueeMetadataEnricher.normalizeTitle("Law & Order: UK"),
        "law and order uk",
      );
    });

    test("matches exact and near-exact titles while rejecting wrong shows", () {
      expect(
        MarqueeMetadataEnricher.matchTitleScore(
          "I'm a Celebrity, Get Me Out of Here!",
          "I'm a Celebrity... Get Me Out of Here!",
        ),
        100,
      );
      expect(
        MarqueeMetadataEnricher.matchTitleScore("The Office", "The Office (UK)"),
        85,
      );
      expect(
        MarqueeMetadataEnricher.matchTitleScore("The Party", "The Party Animal"),
        isNull,
      );
      expect(
        MarqueeMetadataEnricher.matchTitleScore("The Party", "Sausage Party"),
        isNull,
      );
    });
  });

  group("MarqueeMetadataEnricher.enrich", () {
    test("skips YouTube and already-enriched programs", () async {
      int calls = 0;
      final enricher = MarqueeMetadataEnricher(fetchJson: (_) async {
        calls++;
        return null;
      });

      final yt = _program(packageName: TvProgram.youtubePackage, title: "My Video");
      final withLogo = _program(
        packageName: TvProgram.itvxPackage,
        title: "The Party",
        logoUri: "https://images.metahub.space/logo/medium/tt1234567/img",
      );

      expect(enricher.shouldEnrich(yt), isFalse);
      expect(enricher.shouldEnrich(withLogo), isFalse);
      expect((await enricher.enrich(yt)).logoUri, isNull);
      expect((await enricher.enrich(withLogo)).logoUri, withLogo.logoUri);
      expect(calls, 0);
    });

    test("enriches ITVX series via Cinemeta and caches result in memory", () async {
      int calls = 0;
      final enricher = MarqueeMetadataEnricher(fetchJson: (uri) async {
        calls++;
        if (uri.path.contains("/catalog/series/")) {
          return {
            "metas": [
              {
                "id": "tt0324865",
                "type": "series",
                "name": "I'm a Celebrity... Get Me Out of Here!",
                "releaseInfo": "2002-",
                "imdbRating": "5.3",
              },
            ],
          };
        }
        return {"metas": []};
      });

      final program = _program(
        packageName: TvProgram.itvxPackage,
        title: "I'm a Celebrity, Get Me Out of Here!",
        seasonNumber: "24",
        episodeNumber: "3",
      );

      final enriched = await enricher.enrich(program);
      expect(enriched.logoUri, "https://images.metahub.space/logo/medium/tt0324865/img");
      expect(enriched.releaseYear, "2002");
      expect(enriched.reviewRating, "5.3");
      expect(calls, 2); // 1 series + 1 movie query

      // Second call hits in-memory cache with zero additional network requests.
      final cached = await enricher.enrich(program);
      expect(cached.logoUri, enriched.logoUri);
      expect(calls, 2);

      // Synchronous applyCached also returns the enriched program.
      expect(enricher.applyCached(program).logoUri, enriched.logoUri);
    });

    test("prefers series over movie when program has episode info", () async {
      final enricher = MarqueeMetadataEnricher(fetchJson: (uri) async {
        if (uri.path.contains("/catalog/series/")) {
          return {
            "metas": [
              {"id": "tt1111111", "type": "series", "name": "The Party", "releaseInfo": "2024"},
            ],
          };
        }
        return {
          "metas": [
            {"id": "tt2222222", "type": "movie", "name": "The Party", "releaseInfo": "1968"},
          ],
        };
      });

      final episode = _program(
        packageName: TvProgram.itvxPackage,
        title: "The Party",
        seasonNumber: "1",
        episodeNumber: "2",
      );

      final enriched = await enricher.enrich(episode);
      expect(enriched.logoUri, "https://images.metahub.space/logo/medium/tt1111111/img");
    });

    test("does not assign logo when Cinemeta only returns loose non-exact matches", () async {
      int calls = 0;
      final enricher = MarqueeMetadataEnricher(fetchJson: (_) async {
        calls++;
        return {
          "metas": [
            {"id": "tt9999999", "type": "movie", "name": "Totally Different Show"},
          ],
        };
      });

      final netflix = _program(packageName: TvProgram.netflixPackage, title: "The Party");
      final result = await enricher.enrich(netflix);
      expect(result.logoUri, isNull);
      expect(enricher.isCached(netflix), isTrue);

      // Miss is cached so no repeat lookups happen.
      await enricher.enrich(netflix);
      expect(calls, 2);
    });
  });
}
