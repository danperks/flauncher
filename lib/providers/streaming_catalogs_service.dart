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

typedef JsonFetcher = Future<Map<String, dynamic>?> Function(Uri uri);

class StreamingCatalogProvider {
  final String packageName;
  final String catalogId;
  final String displayName;

  const StreamingCatalogProvider({
    required this.packageName,
    required this.catalogId,
    required this.displayName,
  });
}

class _CacheEntry {
  final List<TvProgram> programs;
  final DateTime fetchedAt;

  const _CacheEntry(this.programs, this.fetchedAt);
}

/// Fetches UK Streaming Catalogs rows (BBC iPlayer, Disney+, Prime Video, Channel 4)
/// from the public Stremio Streaming Catalogs addon for installed apps that do not
/// expose native Android TV TvProvider channels.
class StreamingCatalogsService {
  static const String defaultBaseUrl = "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club";
  static const Duration defaultCacheTtl = Duration(minutes: 45);
  static const Duration _requestTimeout = Duration(seconds: 10);

  static const List<StreamingCatalogProvider> ukProviders = [
    StreamingCatalogProvider(
      packageName: TvProgram.bbcIplayerPackage,
      catalogId: "bbc",
      displayName: "BBC iPlayer",
    ),
    StreamingCatalogProvider(
      packageName: TvProgram.disneyPlusPackage,
      catalogId: "dnp",
      displayName: "Disney+",
    ),
    StreamingCatalogProvider(
      packageName: TvProgram.primeVideoPackage,
      catalogId: "amp",
      displayName: "Prime Video",
    ),
    StreamingCatalogProvider(
      packageName: TvProgram.channel4Package,
      catalogId: "al4",
      displayName: "Channel 4",
    ),
  ];

  final String baseUrl;
  final Duration cacheTtl;
  final List<StreamingCatalogProvider> providers;
  final JsonFetcher _fetchJson;
  final DateTime Function() _now;

  final Map<String, _CacheEntry> _cache = {};
  final Map<String, Future<List<TvProgram>>> _inFlight = {};

  StreamingCatalogsService({
    this.baseUrl = defaultBaseUrl,
    this.cacheTtl = defaultCacheTtl,
    this.providers = ukProviders,
    JsonFetcher? fetchJson,
    DateTime Function()? now,
  })  : _fetchJson = fetchJson ?? _defaultFetchJson,
        _now = now ?? DateTime.now;

  /// Returns currently cached feeds synchronously for installed packages not in [excludePackages].
  Map<String, List<TvProgram>> cachedFeedsFor(
    Set<String> installedPackages, {
    Set<String> excludePackages = const {},
  }) {
    final Map<String, List<TvProgram>> result = {};
    for (final provider in providers) {
      if (!installedPackages.contains(provider.packageName) || excludePackages.contains(provider.packageName)) {
        continue;
      }
      final _CacheEntry? entry = _cache[provider.packageName];
      if (entry != null && entry.programs.isNotEmpty) {
        result[provider.packageName] = entry.programs;
      }
    }
    return result;
  }

  /// Returns true if any installed, non-excluded provider has no fresh cache entry yet.
  bool needsRefresh(
    Set<String> installedPackages, {
    Set<String> excludePackages = const {},
  }) {
    final DateTime now = _now();
    for (final provider in providers) {
      if (!installedPackages.contains(provider.packageName) || excludePackages.contains(provider.packageName)) {
        continue;
      }
      final _CacheEntry? entry = _cache[provider.packageName];
      if (entry == null || now.difference(entry.fetchedAt) >= cacheTtl) {
        return true;
      }
    }
    return false;
  }

  /// Fetches (or returns cached) UK streaming catalogs for installed packages that don't
  /// already have TvProvider feeds ([excludePackages]). Never throws.
  Future<Map<String, List<TvProgram>>> fetchForPackages(
    Set<String> installedPackages, {
    Set<String> excludePackages = const {},
    int maxItemsPerApp = 25,
  }) async {
    final List<StreamingCatalogProvider> targets = providers
        .where((p) => installedPackages.contains(p.packageName) && !excludePackages.contains(p.packageName))
        .toList(growable: false);

    if (targets.isEmpty) {
      return const {};
    }

    final List<List<TvProgram>> results = await Future.wait(
      targets.map((provider) => _fetchProvider(provider, maxItems: maxItemsPerApp)),
    );

    final Map<String, List<TvProgram>> feeds = {};
    for (int i = 0; i < targets.length; i++) {
      if (results[i].isNotEmpty) {
        feeds[targets[i].packageName] = results[i];
      }
    }
    return feeds;
  }

  Future<List<TvProgram>> _fetchProvider(StreamingCatalogProvider provider, {required int maxItems}) {
    final DateTime now = _now();
    final _CacheEntry? cached = _cache[provider.packageName];
    if (cached != null && now.difference(cached.fetchedAt) < cacheTtl) {
      return Future.value(cached.programs);
    }

    return _inFlight[provider.packageName] ??= _loadProvider(provider, maxItems: maxItems).whenComplete(() {
      _inFlight.remove(provider.packageName);
    });
  }

  Future<List<TvProgram>> _loadProvider(StreamingCatalogProvider provider, {required int maxItems}) async {
    final Uri seriesUri = Uri.parse("$baseUrl/catalog/series/${provider.catalogId}.json");
    final Uri moviesUri = Uri.parse("$baseUrl/catalog/movie/${provider.catalogId}.json");

    final List<Map<String, dynamic>?> responses = await Future.wait([
      _safeFetch(seriesUri),
      _safeFetch(moviesUri),
    ]);

    final List<TvProgram> series = _parseCatalog(responses[0], provider);
    final List<TvProgram> movies = _parseCatalog(responses[1], provider);
    final List<TvProgram> combined = _interleaveAndDedupe(series, movies, maxItems: maxItems);

    if (combined.isNotEmpty) {
      _cache[provider.packageName] = _CacheEntry(combined, _now());
      return combined;
    }

    return _cache[provider.packageName]?.programs ?? const [];
  }

  Future<Map<String, dynamic>?> _safeFetch(Uri uri) async {
    try {
      return await _fetchJson(uri);
    } catch (_) {
      return null;
    }
  }

  List<TvProgram> _parseCatalog(Map<String, dynamic>? json, StreamingCatalogProvider provider) {
    if (json == null || json["metas"] is! List) {
      return const [];
    }
    final List<dynamic> metas = json["metas"] as List<dynamic>;
    final List<TvProgram> programs = [];
    for (final dynamic item in metas) {
      if (item is Map) {
        final TvProgram? program = TvProgram.fromStreamingCatalogMeta(
          item,
          packageName: provider.packageName,
          catalogId: provider.catalogId,
          channelName: provider.displayName,
        );
        if (program != null) {
          programs.add(program);
        }
      }
    }
    return programs;
  }

  static List<TvProgram> _interleaveAndDedupe(
    List<TvProgram> first,
    List<TvProgram> second, {
    required int maxItems,
  }) {
    final List<TvProgram> result = [];
    final Set<String> seenIntents = {};
    final Set<String> seenTitles = {};

    final Iterator<TvProgram> itA = first.iterator;
    final Iterator<TvProgram> itB = second.iterator;
    bool hasA = itA.moveNext();
    bool hasB = itB.moveNext();

    void tryAdd(TvProgram program) {
      if (result.length >= maxItems) {
        return;
      }
      final String normTitle = program.title.trim().toLowerCase();
      final String? intent = program.intentUri;
      if (seenTitles.contains(normTitle) || (intent != null && seenIntents.contains(intent))) {
        return;
      }
      seenTitles.add(normTitle);
      if (intent != null) {
        seenIntents.add(intent);
      }
      result.add(program);
    }

    while ((hasA || hasB) && result.length < maxItems) {
      if (hasA) {
        tryAdd(itA.current);
        hasA = itA.moveNext();
      }
      if (hasB && result.length < maxItems) {
        tryAdd(itB.current);
        hasB = itB.moveNext();
      }
    }

    return List.unmodifiable(result);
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
