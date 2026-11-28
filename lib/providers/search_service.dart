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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/streaming_catalogs_service.dart';

/// A movie or series returned by Stremio's Cinemeta catalog search.
class CinemetaItem {
  final String id;
  final String type;
  final String title;
  final String? releaseYear;
  final String? rating;
  final String backdropUri;
  final String? posterUri;
  final String logoUri;
  final String intentUri;

  const CinemetaItem({
    required this.id,
    required this.type,
    required this.title,
    this.releaseYear,
    this.rating,
    required this.backdropUri,
    this.posterUri,
    required this.logoUri,
    required this.intentUri,
  });

  String get typeLabel => type == "series" ? "Series" : "Movie";

  String? get subtitle {
    final List<String> parts = [
      if (releaseYear != null) releaseYear!,
      if (rating != null) "★ $rating",
    ];
    return parts.isEmpty ? null : parts.join(" · ");
  }

  /// Converts this item into a [TvProgram] using the same Stremio deep-link
  /// format as [TvProgram.fromStreamingCatalogMeta].
  TvProgram toTvProgram() => TvProgram(
    id: id.hashCode,
    sourceId: "cinemeta:$type/$id",
    packageName: TvProgram.stremioPackage,
    launchPackageName: TvProgram.stremioPackage,
    kind: TvProgramKind.preview,
    channelName: "Stremio",
    title: title,
    backdropUri: backdropUri,
    logoUri: logoUri,
    releaseYear: releaseYear,
    reviewRating: rating,
    intentUri: intentUri,
  );

  static CinemetaItem? fromJson(
    Map<dynamic, dynamic> meta, {
    required String fallbackType,
  }) {
    final String? id = _string(meta["id"]) ?? _string(meta["imdb_id"]);
    final String? title = _string(meta["name"]);
    final String rawType = _string(meta["type"]) ?? fallbackType;
    if (id == null || !id.startsWith("tt") || title == null || (rawType != "movie" && rawType != "series")) {
      return null;
    }

    final String backdropUri = _string(meta["background"])
        ?? "https://images.metahub.space/background/medium/$id/img";
    final String logoUri = _string(meta["logo"])
        ?? "https://images.metahub.space/logo/medium/$id/img";
    final String? posterUri = _string(meta["poster"]);

    final String? releaseYear = _extractYear(_string(meta["releaseInfo"]))
        ?? _extractYear(_string(meta["year"]))
        ?? _extractYear(_string(meta["released"]));

    final String? rawRating = _string(meta["imdbRating"]);
    final String? rating = (rawRating != null && double.tryParse(rawRating) != null) ? rawRating : null;

    return CinemetaItem(
      id: id,
      type: rawType,
      title: title,
      releaseYear: releaseYear,
      rating: rating,
      backdropUri: backdropUri,
      posterUri: posterUri,
      logoUri: logoUri,
      intentUri: "stremio:///detail/$rawType/$id",
    );
  }

  static String? _string(dynamic value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static String? _extractYear(String? raw) {
    final match = raw == null ? null : RegExp(r"\d{4}").firstMatch(raw);
    return match?.group(0);
  }
}

/// Grouped Cinemeta movie + series search results.
class CinemetaSearchResults {
  static const CinemetaSearchResults empty = CinemetaSearchResults(movies: [], series: []);

  final List<CinemetaItem> movies;
  final List<CinemetaItem> series;

  const CinemetaSearchResults({
    required this.movies,
    required this.series,
  });

  bool get isEmpty => movies.isEmpty && series.isEmpty;
  bool get isNotEmpty => !isEmpty;
}

/// Searches Stremio's Cinemeta movie and series catalogs.
class SearchService {
  static const String defaultCinemetaBaseUrl = "https://v3-cinemeta.strem.io";
  static const Duration _requestTimeout = Duration(seconds: 8);

  final String cinemetaBaseUrl;
  final JsonFetcher _fetchJson;
  final Map<String, CinemetaSearchResults> _cache = {};

  SearchService({
    this.cinemetaBaseUrl = defaultCinemetaBaseUrl,
    JsonFetcher? fetchJson,
  }) : _fetchJson = fetchJson ?? _defaultFetchJson;

  /// Queries Stremio Cinemeta movie + series catalogs in parallel, deduplicating
  /// by IMDb ID and ranking exact/prefix title matches first. Never throws.
  Future<CinemetaSearchResults> searchCinemeta(
    String query, {
    int maxPerCategory = 15,
  }) async {
    final String trimmed = query.trim();
    if (trimmed.isEmpty) {
      return CinemetaSearchResults.empty;
    }
    final String cacheKey = trimmed.toLowerCase();
    final CinemetaSearchResults? cached = _cache[cacheKey];
    if (cached != null) {
      return cached;
    }

    final String encoded = Uri.encodeComponent(trimmed);
    final Uri moviesUri = Uri.parse("$cinemetaBaseUrl/catalog/movie/top/search=$encoded.json");
    final Uri seriesUri = Uri.parse("$cinemetaBaseUrl/catalog/series/top/search=$encoded.json");

    final List<Map<String, dynamic>?> responses = await Future.wait([
      _safeFetch(moviesUri),
      _safeFetch(seriesUri),
    ]);

    final String normalizedQuery = _normalize(trimmed);
    final List<CinemetaItem> movies = _rankAndDedupe(
      _parseCatalog(responses[0], fallbackType: "movie"),
      normalizedQuery,
      maxItems: maxPerCategory,
    );
    final List<CinemetaItem> series = _rankAndDedupe(
      _parseCatalog(responses[1], fallbackType: "series"),
      normalizedQuery,
      maxItems: maxPerCategory,
    );

    final CinemetaSearchResults results = CinemetaSearchResults(
      movies: movies,
      series: series,
    );
    if (results.isNotEmpty) {
      _cache[cacheKey] = results;
    }
    return results;
  }

  Future<Map<String, dynamic>?> _safeFetch(Uri uri) async {
    try {
      return await _fetchJson(uri);
    } catch (_) {
      return null;
    }
  }

  static List<CinemetaItem> _parseCatalog(
    Map<String, dynamic>? json, {
    required String fallbackType,
  }) {
    if (json == null || json["metas"] is! List) {
      return const [];
    }
    final List<dynamic> metas = json["metas"] as List<dynamic>;
    final List<CinemetaItem> items = [];
    for (final dynamic raw in metas) {
      if (raw is Map) {
        final CinemetaItem? item = CinemetaItem.fromJson(raw, fallbackType: fallbackType);
        if (item != null) {
          items.add(item);
        }
      }
    }
    return items;
  }

  static List<CinemetaItem> _rankAndDedupe(
    List<CinemetaItem> rawItems,
    String normalizedQuery, {
    required int maxItems,
  }) {
    final Set<String> seenIds = {};
    final String queryNoArticle = _stripLeadingArticle(normalizedQuery);
    final List<({CinemetaItem item, int score})> scored = [];
    for (final CinemetaItem item in rawItems) {
      if (!seenIds.add(item.id.toLowerCase())) {
        continue;
      }
      scored.add((
        item: item,
        score: _matchScore(item.title, normalizedQuery, queryNoArticle),
      ));
    }
    mergeSort(scored, compare: (a, b) => a.score.compareTo(b.score));
    return List.unmodifiable(scored.take(maxItems).map((entry) => entry.item));
  }

  /// Promotes exact title matches (ignoring leading "the/a/an") to the front
  /// while preserving Cinemeta's popularity/relevance ordering for everything else.
  static int _matchScore(String title, String normalizedQuery, String queryNoArticle) {
    final String normalized = _normalize(title);
    if (normalized == normalizedQuery || _stripLeadingArticle(normalized) == queryNoArticle) {
      return 0;
    }
    return 1;
  }

  static String _normalize(String value) => value.trim().toLowerCase().replaceAll(RegExp(r"\s+"), " ");

  static String _stripLeadingArticle(String normalized) =>
      normalized.replaceFirst(RegExp(r"^(the|a|an)\s+"), "");

  static Future<Map<String, dynamic>?> _defaultFetchJson(Uri uri) async {
    final HttpClient client = HttpClient()..connectionTimeout = _requestTimeout;
    try {
      final HttpClientRequest request = await client.getUrl(uri).timeout(_requestTimeout);
      request.headers.set(HttpHeaders.acceptHeader, "application/json");
      final HttpClientResponse response = await request.close().timeout(_requestTimeout);
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        return null;
      }
      final String body = await response.transform(utf8.decoder).join().timeout(_requestTimeout);
      final dynamic decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } finally {
      client.close(force: true);
    }
  }
}
