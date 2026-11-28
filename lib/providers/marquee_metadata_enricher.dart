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

import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/streaming_catalogs_service.dart';

class CinemetaEnrichment {
  final String imdbId;
  final String logoUri;
  final String? releaseYear;
  final String? reviewRating;

  const CinemetaEnrichment({
    required this.imdbId,
    required this.logoUri,
    this.releaseYear,
    this.reviewRating,
  });
}

/// Asynchronously enriches ITVX and Netflix movie/TV programs with transparent
/// Metahub title clearlogos (and missing year/rating) via Cinemeta title search.
class MarqueeMetadataEnricher {
  static const String defaultBaseUrl = "https://v3-cinemeta.strem.io";
  static const Duration _requestTimeout = Duration(seconds: 8);

  static const Set<String> eligiblePackages = {
    TvProgram.itvxPackage,
    TvProgram.netflixPackage,
  };

  static final RegExp _apostrophePattern = RegExp(r"['’`]");
  static final RegExp _nonAlnumPattern = RegExp(r"[^a-z0-9]+");
  static final RegExp _trailingParenPattern = RegExp(r"\s*\([^)]*\)\s*$");
  static final RegExp _yearPattern = RegExp(r"\d{4}");

  final String baseUrl;
  final JsonFetcher _fetchJson;

  final Map<String, CinemetaEnrichment?> _cache = {};
  final Map<String, Future<CinemetaEnrichment?>> _inFlight = {};

  MarqueeMetadataEnricher({
    this.baseUrl = defaultBaseUrl,
    JsonFetcher? fetchJson,
  }) : _fetchJson = fetchJson ?? _defaultFetchJson;

  /// True when [program] should be looked up via Cinemeta (ITVX / Netflix without a logo).
  bool shouldEnrich(TvProgram program) =>
      program.logoUri == null &&
      eligiblePackages.contains(program.packageName) &&
      normalizeTitle(program.title).isNotEmpty;

  /// Synchronously applies a cached enrichment to [program] if already available.
  TvProgram applyCached(TvProgram program) {
    if (!shouldEnrich(program)) {
      return program;
    }
    final String key = _cacheKey(program);
    if (!_cache.containsKey(key)) {
      return program;
    }
    return _apply(program, _cache[key]);
  }

  /// True if we have already resolved (hit or miss) this program in memory.
  bool isCached(TvProgram program) => _cache.containsKey(_cacheKey(program));

  /// Looks up [program] via Cinemeta (cached in memory) and returns an enriched copy
  /// when a strict title match is found.
  Future<TvProgram> enrich(TvProgram program) async {
    if (!shouldEnrich(program)) {
      return program;
    }
    final String key = _cacheKey(program);
    if (_cache.containsKey(key)) {
      return _apply(program, _cache[key]);
    }

    final CinemetaEnrichment? match = await (_inFlight[key] ??= _lookup(program).whenComplete(() {
      _inFlight.remove(key);
    }));
    _cache[key] = match;
    return _apply(program, match);
  }

  /// Normalizes a title for strict comparison: lowercases, removes apostrophes,
  /// expands `&` to `and`, strips punctuation, and collapses whitespace.
  static String normalizeTitle(String raw) {
    final String lower = raw.toLowerCase().replaceAll(_apostrophePattern, "").replaceAll("&", " and ");
    return lower.replaceAll(_nonAlnumPattern, " ").trim();
  }

  /// Strict title matching score: returns null if [candidateTitle] is not an exact
  /// or near-exact match for [queryTitle].
  static int? matchTitleScore(String queryTitle, String candidateTitle) {
    final String normQuery = normalizeTitle(queryTitle);
    final String normCandidate = normalizeTitle(candidateTitle);
    if (normQuery.isEmpty || normCandidate.isEmpty) {
      return null;
    }
    if (normQuery == normCandidate) {
      return 100;
    }

    final String strippedCandidate = normalizeTitle(candidateTitle.replaceFirst(_trailingParenPattern, ""));
    if (strippedCandidate.isNotEmpty && strippedCandidate == normQuery) {
      return 85;
    }

    final String queryNoThe = _stripLeadingThe(normQuery);
    final String candidateNoThe = _stripLeadingThe(normCandidate);
    if (queryNoThe.length >= 6 && queryNoThe == candidateNoThe) {
      return 80;
    }

    return null;
  }

  static String _stripLeadingThe(String normalized) =>
      normalized.startsWith("the ") ? normalized.substring(4) : normalized;

  static bool _prefersSeries(TvProgram program) =>
      program.seasonNumber != null || program.episodeNumber != null || program.episodeTitle != null;

  static String _cacheKey(TvProgram program) {
    final String norm = normalizeTitle(program.title);
    final String kind = _prefersSeries(program) ? "series" : "any";
    final String year = program.releaseYear ?? "";
    return "$norm|$kind|$year";
  }

  TvProgram _apply(TvProgram program, CinemetaEnrichment? enrichment) {
    if (enrichment == null) {
      return program;
    }
    return program.copyWith(
      logoUri: enrichment.logoUri,
      releaseYear: program.releaseYear ?? enrichment.releaseYear,
      reviewRating: program.reviewRating ?? enrichment.reviewRating,
    );
  }

  Future<CinemetaEnrichment?> _lookup(TvProgram program) async {
    final String encoded = Uri.encodeComponent(program.title.trim());
    final Uri seriesUri = Uri.parse("$baseUrl/catalog/series/top/search=$encoded.json");
    final Uri movieUri = Uri.parse("$baseUrl/catalog/movie/top/search=$encoded.json");

    final List<Map<String, dynamic>?> responses = await Future.wait([
      _safeFetch(seriesUri),
      _safeFetch(movieUri),
    ]);

    final bool preferSeries = _prefersSeries(program);
    final List<Map<dynamic, dynamic>> candidates = [
      ..._extractMetas(responses[0], defaultType: "series"),
      ..._extractMetas(responses[1], defaultType: "movie"),
    ];

    int bestScore = -1;
    CinemetaEnrichment? best;

    for (final Map<dynamic, dynamic> meta in candidates) {
      final String? name = _string(meta["name"]);
      final String? imdbId = _imdbId(meta);
      if (name == null || imdbId == null) {
        continue;
      }

      final int? titleScore = matchTitleScore(program.title, name);
      if (titleScore == null) {
        continue;
      }

      int score = titleScore;
      final String? type = _string(meta["type"]);
      if (preferSeries && type == "series") {
        score += 10;
      }

      final String? releaseYear = _extractYear(meta);
      if (program.releaseYear != null && releaseYear == program.releaseYear) {
        score += 5;
      }

      if (score > bestScore) {
        bestScore = score;
        final String? rawRating = _string(meta["imdbRating"]);
        final String? rating = (rawRating != null && double.tryParse(rawRating) != null) ? rawRating : null;
        best = CinemetaEnrichment(
          imdbId: imdbId,
          logoUri: TvProgram.metahubLogoUri(imdbId),
          releaseYear: releaseYear,
          reviewRating: rating,
        );
      }
    }

    return best;
  }

  Future<Map<String, dynamic>?> _safeFetch(Uri uri) async {
    try {
      return await _fetchJson(uri);
    } catch (_) {
      return null;
    }
  }

  static List<Map<dynamic, dynamic>> _extractMetas(
    Map<String, dynamic>? json, {
    required String defaultType,
  }) {
    if (json == null || json["metas"] is! List) {
      return const [];
    }
    final List<Map<dynamic, dynamic>> result = [];
    for (final dynamic item in json["metas"] as List<dynamic>) {
      if (item is Map) {
        if (item["type"] == null) {
          result.add({...item, "type": defaultType});
        } else {
          result.add(item);
        }
      }
    }
    return result;
  }

  static String? _imdbId(Map<dynamic, dynamic> meta) {
    for (final dynamic candidate in [meta["id"], meta["imdb_id"]]) {
      final String? value = _string(candidate);
      if (value != null && value.startsWith("tt") && value.length >= 7) {
        return value;
      }
    }
    return null;
  }

  static String? _extractYear(Map<dynamic, dynamic> meta) {
    for (final dynamic candidate in [meta["releaseInfo"], meta["year"], meta["released"]]) {
      final String? value = _string(candidate);
      final RegExpMatch? match = value == null ? null : _yearPattern.firstMatch(value);
      if (match != null) {
        return match.group(0);
      }
    }
    return null;
  }

  static String? _string(dynamic value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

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
