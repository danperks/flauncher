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

import 'package:collection/collection.dart';

// TvContract aspect ratio constants.
const int _aspectRatio16x9 = 0;
const int _aspectRatio3x2 = 1;

// TvContract review rating styles.
const int _reviewRatingStylePercentage = 2;

enum TvProgramKind { preview, watchNext }

class MarqueeSource {
  static const Set<String> _lowSignalPackages = {
    "com.google.android.videos",
    "com.tubitv",
    "com.tcl.partnercustomizer",
  };

  final String id;
  final String packageName;
  final TvProgramKind kind;

  /// The preview channel display name; null for Watch Next.
  final String? channelName;
  final String? channelKey;
  final int programCount;
  final bool enabledByDefault;

  const MarqueeSource({
    required this.id,
    required this.packageName,
    required this.kind,
    required this.channelName,
    required this.programCount,
    this.channelKey,
    this.enabledByDefault = true,
  });

  static String previewSourceId(String packageName, String channelName) => "channel:$packageName/$channelName";

  static String watchNextSourceId(String packageName) => "watch_next:$packageName";

  /// Returns false for low-signal / promo channels that should be excluded from the
  /// Marquee carousel by default (users can still opt in via Settings → Marquee).
  static bool isDefaultEnabled({
    required String packageName,
    required TvProgramKind kind,
    String? channelName,
    String? channelKey,
  }) {
    if (kind == TvProgramKind.watchNext) {
      return true;
    }

    if (_lowSignalPackages.contains(packageName) || packageName.contains("partnercustomizer")) {
      return false;
    }

    final String key = (channelKey ?? "").toLowerCase();
    final String name = (channelName ?? "").toLowerCase();

    if (packageName == TvProgram.youtubePackage) {
      return key == "yt_158" || name.contains("recommended");
    }

    if (packageName == TvProgram.stremioPackage) {
      if (key == "library_channel_channel" || name.contains("library - channels")) {
        return false;
      }
      return true;
    }

    if (name.contains("featured") ||
        name.contains("selected") ||
        name.contains("sponsored") ||
        name.contains("top-selling") ||
        name.contains("top selling") ||
        name.contains("promo")) {
      return false;
    }

    return true;
  }
}

class TvProgram {
  static const String stremioPackage = "com.stremio.one";
  static const String itvxPackage = "air.ITVMobilePlayer";
  static const String youtubePackage = "com.google.android.youtube.tv";
  static const String netflixPackage = "com.netflix.ninja";
  static const String bbcIplayerPackage = "bbc.iplayer.android";
  static const String disneyPlusPackage = "com.disney.disneyplus";
  static const String primeVideoPackage = "com.amazon.amazonvideo.livingroom";
  static const String channel4Package = "com.channel4.ondemand";
  static const String spotifyPackage = "com.spotify.tv.android";

  static final RegExp _imdbIdPattern = RegExp(r"(?<![a-zA-Z0-9])(tt\d{5,})(?![0-9])");

  static String metahubLogoUri(String imdbId) => "https://images.metahub.space/logo/medium/$imdbId/img";

  static String metahubBackgroundUri(String imdbId) => "https://images.metahub.space/background/large/$imdbId/img";

  /// Extracts an IMDb ID (`tt...`) from a Stremio intent URI or Metahub artwork URIs.
  static String? extractImdbId({String? intentUri, String? thumbnailUri, String? posterUri}) {
    for (final String? candidate in [intentUri, thumbnailUri, posterUri]) {
      if (candidate == null || candidate.isEmpty) {
        continue;
      }
      final RegExpMatch? match = _imdbIdPattern.firstMatch(candidate);
      if (match != null) {
        return match.group(1);
      }
    }
    return null;
  }

  final int id;
  final String sourceId;
  final String packageName;
  final String? launchPackageName;
  final TvProgramKind kind;
  final String? channelName;
  final String? channelKey;
  final String title;
  final String? episodeTitle;
  final String? author;
  final String? description;
  final String? backdropUri;
  final String? logoUri;
  final List<String> genres;
  final int? durationMillis;
  final String? releaseYear;
  final String? contentRating;
  final String? reviewRating;
  final String? intentUri;
  final String? seasonNumber;
  final String? episodeNumber;
  final int? playbackPositionMillis;
  final int weight;
  final int lastEngagement;

  const TvProgram({
    required this.id,
    required this.sourceId,
    required this.packageName,
    this.launchPackageName,
    required this.kind,
    required this.title,
    this.channelName,
    this.channelKey,
    this.episodeTitle,
    this.author,
    this.description,
    this.backdropUri,
    this.logoUri,
    this.genres = const [],
    this.durationMillis,
    this.releaseYear,
    this.contentRating,
    this.reviewRating,
    this.intentUri,
    this.seasonNumber,
    this.episodeNumber,
    this.playbackPositionMillis,
    this.weight = 0,
    this.lastEngagement = 0,
  });

  bool get isStreamingCatalog => sourceId.startsWith("catalog:");

  TvProgram copyWith({
    String? backdropUri,
    String? logoUri,
    String? releaseYear,
    String? reviewRating,
  }) => TvProgram(
    id: id,
    sourceId: sourceId,
    packageName: packageName,
    launchPackageName: launchPackageName,
    kind: kind,
    channelName: channelName,
    channelKey: channelKey,
    title: title,
    episodeTitle: episodeTitle,
    author: author,
    description: description,
    backdropUri: backdropUri ?? this.backdropUri,
    logoUri: logoUri ?? this.logoUri,
    genres: genres,
    durationMillis: durationMillis,
    releaseYear: releaseYear ?? this.releaseYear,
    contentRating: contentRating,
    reviewRating: reviewRating ?? this.reviewRating,
    intentUri: intentUri,
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
    playbackPositionMillis: playbackPositionMillis,
    weight: weight,
    lastEngagement: lastEngagement,
  );

  /// Builds a program from a Stremio addon catalog `meta` entry (e.g. Streaming Catalogs),
  /// deep-linking straight into Stremio while grouping under [packageName].
  static TvProgram? fromStreamingCatalogMeta(
    Map<dynamic, dynamic> meta, {
    required String packageName,
    required String catalogId,
    String? channelName,
  }) {
    final String? imdbId = _string(meta["id"]) ?? _string(meta["imdb_id"]);
    final String? title = _string(meta["name"]);
    final String? type = _string(meta["type"]);
    if (imdbId == null || !imdbId.startsWith("tt") || title == null || (type != "movie" && type != "series")) {
      return null;
    }

    final String rawBackdrop = _string(meta["background"])
        ?? "https://images.metahub.space/background/large/$imdbId/img";
    final String backdropUri = highResolutionArtwork(rawBackdrop);
    final String logoUri = _string(meta["logo"])
        ?? "https://images.metahub.space/logo/medium/$imdbId/img";

    final String? releaseYear = _releaseYear(_string(meta["releaseInfo"]))
        ?? _releaseYear(_string(meta["year"]))
        ?? _releaseYear(_string(meta["released"]));

    final String? rawRating = _string(meta["imdbRating"]);
    final String? reviewRating = (rawRating != null && double.tryParse(rawRating) != null) ? rawRating : null;

    final List<String> genres = (meta["genres"] is List ? meta["genres"] as List : (meta["genre"] is List ? meta["genre"] as List : const []))
        .whereType<String>()
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toList(growable: false);

    return TvProgram(
      id: imdbId.hashCode,
      sourceId: "catalog:$packageName/$catalogId",
      packageName: packageName,
      launchPackageName: stremioPackage,
      kind: TvProgramKind.preview,
      channelName: channelName,
      channelKey: catalogId,
      title: title,
      description: _string(meta["description"]),
      backdropUri: backdropUri,
      logoUri: logoUri,
      genres: genres,
      releaseYear: releaseYear,
      reviewRating: reviewRating,
      intentUri: "stremio:///detail/$type/$imdbId",
    );
  }

  /// Builds a program from a raw TvProvider row, or returns null when it can't be featured.
  static TvProgram? fromProviderRow(
    Map<dynamic, dynamic> row,
    TvProgramKind kind, {
    String? channelName,
    String? channelKey,
  }) {
    final String? packageName = _string(row["package_name"]);
    final String? title = _string(row["title"]);
    if (packageName == null || title == null || row["browsable"] == 0) {
      return null;
    }

    final String? intentUri = _string(row["intent_uri"]);
    final String? posterUri = _string(row["poster_art_uri"]);
    final String? thumbnailUri = _string(row["thumbnail_uri"]);
    final String? stremioImdbId = packageName == stremioPackage
        ? extractImdbId(intentUri: intentUri, thumbnailUri: thumbnailUri, posterUri: posterUri)
        : null;

    final String? backdropUri = _pickBackdrop(row, stremioImdbId: stremioImdbId);
    if (backdropUri == null) {
      return null;
    }

    final String? logoUri = stremioImdbId != null ? metahubLogoUri(stremioImdbId) : null;

    final String sourceId = kind == TvProgramKind.preview
        ? MarqueeSource.previewSourceId(packageName, channelName ?? "")
        : MarqueeSource.watchNextSourceId(packageName);

    return TvProgram(
      id: _int(row["_id"]) ?? 0,
      sourceId: sourceId,
      packageName: packageName,
      kind: kind,
      channelName: channelName,
      channelKey: channelKey,
      title: title,
      episodeTitle: _string(row["episode_title"]) == title ? null : _string(row["episode_title"]),
      author: _string(row["author"]),
      description: _string(row["short_description"]) ?? _string(row["long_description"]),
      backdropUri: backdropUri,
      logoUri: logoUri,
      genres: _genres(_string(row["canonical_genre"])),
      durationMillis: _int(row["duration_millis"]),
      releaseYear: _releaseYear(_string(row["release_date"])),
      contentRating: _contentRating(_string(row["content_rating"])),
      reviewRating: _reviewRating(_string(row["review_rating"]), _int(row["review_rating_style"])),
      intentUri: intentUri,
      seasonNumber: _string(row["season_display_number"]),
      episodeNumber: _string(row["episode_display_number"]),
      playbackPositionMillis: _int(row["last_playback_position_millis"]),
      weight: _int(row["weight"]) ?? 0,
      lastEngagement: _int(row["last_engagement_time_utc_millis"]) ?? 0,
    );
  }

  /// Compact 1-line subtitle for horizontal media cards ("S1 E2", YouTube channel, "2024 · ★ 7.9", etc.).
  String? get cardSubtitle {
    if (isStreamingCatalog) {
      final List<String> parts = [
        if (releaseYear != null) releaseYear!,
        if (reviewRating != null) "★ $reviewRating",
      ];
      if (parts.isNotEmpty) {
        return parts.join(" · ");
      }
      return genres.isNotEmpty ? genres.first : null;
    }
    if (seasonNumber != null || episodeNumber != null) {
      final String ep = [
        if (seasonNumber != null) "S$seasonNumber",
        if (episodeNumber != null) "E$episodeNumber",
      ].join(" ");
      return episodeTitle != null ? "$ep · $episodeTitle" : ep;
    }
    if (episodeTitle != null) {
      return episodeTitle;
    }
    if (author != null) {
      return author;
    }
    if (packageName == youtubePackage && description != null) {
      return description;
    }
    if (kind == TvProgramKind.watchNext) {
      return "Continue Watching";
    }
    if (channelName != null && channelName!.isNotEmpty && channelName!.toLowerCase() != "netflix") {
      return channelName;
    }
    if (releaseYear != null) {
      return releaseYear;
    }
    if (durationMillis != null && durationMillis! > 0) {
      return formatDuration(Duration(milliseconds: durationMillis!));
    }
    if (genres.isNotEmpty) {
      return genres.first;
    }
    return null;
  }

  /// True when the program has meaningful resume progress worth displaying on a card.
  bool get hasResumeProgress => progress != null && progress! >= 0.01;

  /// "2026 · ACTION, HORROR · 1 H 29 MIN · 15" style metadata parts.
  List<String> get metadata => [
    if (seasonNumber != null || episodeNumber != null)
      [if (seasonNumber != null) "S$seasonNumber", if (episodeNumber != null) "E$episodeNumber"].join(" "),
    if (releaseYear != null) releaseYear!,
    if (genres.isNotEmpty) genres.take(2).join(", "),
    if (durationMillis != null && durationMillis! > 0) formatDuration(Duration(milliseconds: durationMillis!)),
    if (contentRating != null) contentRating!,
  ];

  /// Fraction of the program already watched, when the app reports a resume position.
  double? get progress {
    final int? position = playbackPositionMillis;
    final int? duration = durationMillis;
    if (position == null || duration == null || position <= 0 || duration <= 0) {
      return null;
    }
    return (position / duration).clamp(0.0, 1.0);
  }

  static String formatDuration(Duration duration) {
    final int hours = duration.inHours;
    final int minutes = duration.inMinutes % 60;
    if (hours == 0) {
      return "$minutes MIN";
    }
    return minutes == 0 ? "$hours H" : "$hours H $minutes MIN";
  }

  static String? _pickBackdrop(Map<dynamic, dynamic> row, {String? stremioImdbId}) {
    final String? poster = _string(row["poster_art_uri"]);
    final String? thumbnail = _string(row["thumbnail_uri"]);
    final int? posterRatio = _int(row["poster_art_aspect_ratio"]);
    final int? thumbnailRatio = _int(row["thumbnail_aspect_ratio"]);

    bool isWide(int? ratio) => ratio == _aspectRatio16x9 || ratio == _aspectRatio3x2;
    bool isPortraitMetahubPoster(String uri) => uri.contains("images.metahub.space/poster/");

    final String? picked;
    if (poster != null && isWide(posterRatio) && !isPortraitMetahubPoster(poster)) {
      picked = poster;
    } else if (thumbnail != null && (isWide(thumbnailRatio) || thumbnailRatio == null) && !isPortraitMetahubPoster(thumbnail)) {
      picked = thumbnail;
    } else if (stremioImdbId != null) {
      picked = metahubBackgroundUri(stremioImdbId);
    } else {
      picked = poster ?? thumbnail;
    }
    return picked == null ? null : highResolutionArtwork(picked);
  }

  /// Some apps publish small artwork meant for home screen cards; ask their CDNs for a
  /// size suitable for a full-screen backdrop.
  static String highResolutionArtwork(String uri) {
    if (uri.contains("ovp.itv.com/")) {
      return uri.replaceFirstMapped(RegExp(r"([?&])w=\d+"), (match) => "${match[1]}w=1920");
    }
    if (uri.contains("images.metahub.space/background/")) {
      return uri.replaceFirst(RegExp(r"/background/(small|medium)/"), "/background/large/");
    }
    return uri;
  }

  static List<String> _genres(String? canonicalGenre) {
    if (canonicalGenre == null) {
      return const [];
    }
    return canonicalGenre
        .split(",")
        .map((genre) => genre.trim().replaceAll("_", " "))
        .where((genre) => genre.isNotEmpty)
        .toList(growable: false);
  }

  static String? _releaseYear(String? releaseDate) {
    final match = releaseDate == null ? null : RegExp(r"\d{4}").firstMatch(releaseDate);
    return match?.group(0);
  }

  /// "com.android.tv/UK_TV/UK_TV_15" -> "15"
  static String? _contentRating(String? rating) {
    if (rating == null) {
      return null;
    }
    final List<String> parts = rating.split(",").first.split("/");
    String value = parts.last;
    if (parts.length >= 2 && value.startsWith("${parts[parts.length - 2]}_")) {
      value = value.substring(parts[parts.length - 2].length + 1);
    }
    return value.isEmpty ? null : value.replaceAll("_", "-");
  }

  static String? _reviewRating(String? rating, int? style) {
    if (rating == null) {
      return null;
    }
    return style == _reviewRatingStylePercentage ? "$rating%" : null;
  }

  static String? _string(dynamic value) {
    if (value is! String) {
      return null;
    }
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int? _int(dynamic value) => value is int ? value : (value is String ? int.tryParse(value) : null);
}

class MarqueeCatalog {
  final List<MarqueeSource> sources;
  final List<TvProgram> programs;
  final Map<String, List<TvProgram>> programsByPackage;
  final Map<String, List<TvProgram>> _programsBySource;

  const MarqueeCatalog(
    this.sources,
    this.programs, [
    this.programsByPackage = const {},
    this._programsBySource = const {},
  ]);

  static const MarqueeCatalog empty = MarqueeCatalog([], [], {}, {});

  /// Groups raw TvProvider rows into sources and interleaves their programs so a single app
  /// doesn't dominate the marquee. Recent Watch Next entries come first.
  /// Also builds full curated, deduplicated feeds per package for the Apps & Up Next page.
  factory MarqueeCatalog.fromProviderRows({
    required List<Map<dynamic, dynamic>> channels,
    required List<Map<dynamic, dynamic>> previewPrograms,
    required List<Map<dynamic, dynamic>> watchNextPrograms,
    int maxPrograms = 40,
    int maxProgramsPerApp = 25,
  }) {
    final Map<int, String> channelNames = {};
    final Map<int, String?> channelKeys = {};
    for (final channel in channels) {
      final int? id = TvProgram._int(channel["_id"]);
      if (id != null) {
        channelNames[id] = TvProgram._string(channel["display_name"]) ?? "";
        channelKeys[id] = TvProgram._string(channel["internal_provider_id"])
            ?? TvProgram._string(channel["system_channel_key"]);
      }
    }

    final List<TvProgram> previews = previewPrograms
        .map((row) {
          final int? channelId = TvProgram._int(row["channel_id"]);
          return TvProgram.fromProviderRow(
            row,
            TvProgramKind.preview,
            channelName: channelNames[channelId] ?? "",
            channelKey: channelKeys[channelId],
          );
        })
        .whereType<TvProgram>()
        .toList();
    mergeSort(previews, compare: (a, b) => b.weight.compareTo(a.weight));

    final List<TvProgram> watchNext = watchNextPrograms
        .map((row) => TvProgram.fromProviderRow(row, TvProgramKind.watchNext))
        .whereType<TvProgram>()
        .toList();
    mergeSort(watchNext, compare: (a, b) => b.lastEngagement.compareTo(a.lastEngagement));

    final List<TvProgram> allPrograms = [...watchNext, ...previews];

    final Map<String, List<TvProgram>> bySource = {};
    final Map<String, List<TvProgram>> rawByPackage = {};
    for (final program in allPrograms) {
      bySource.putIfAbsent(program.sourceId, () => []).add(program);
      rawByPackage.putIfAbsent(program.packageName, () => []).add(program);
    }

    final List<MarqueeSource> sources = bySource.values.map((programs) {
      final TvProgram first = programs.first;
      return MarqueeSource(
        id: first.sourceId,
        packageName: first.packageName,
        kind: first.kind,
        channelName: first.channelName,
        channelKey: first.channelKey,
        programCount: programs.length,
        enabledByDefault: MarqueeSource.isDefaultEnabled(
          packageName: first.packageName,
          kind: first.kind,
          channelName: first.channelName,
          channelKey: first.channelKey,
        ),
      );
    }).toList();

    mergeSort(sources, compare: (a, b) => _marqueeSourcePriority(a).compareTo(_marqueeSourcePriority(b)));

    final Map<String, List<TvProgram>> orderedBySource = {
      for (final source in sources) source.id: List.unmodifiable(bySource[source.id]!),
    };

    final List<TvProgram> interleaved = _interleaveSources(
      sources.map((s) => orderedBySource[s.id]!).toList(growable: false),
      maxPrograms: maxPrograms,
    );

    final Map<String, List<TvProgram>> curatedByPackage = {
      for (final entry in rawByPackage.entries)
        entry.key: _curatePackageFeed(entry.key, entry.value, maxItems: maxProgramsPerApp),
    };
    curatedByPackage.removeWhere((_, items) => items.isEmpty);

    return MarqueeCatalog(sources, interleaved, curatedByPackage, orderedBySource);
  }

  static List<TvProgram> _interleaveSources(List<List<TvProgram>> sourceLists, {int maxPrograms = 40}) {
    final List<TvProgram> interleaved = [];
    final List<Iterator<TvProgram>> iterators = sourceLists.map((programs) => programs.iterator).toList();
    while (iterators.isNotEmpty && interleaved.length < maxPrograms) {
      iterators.removeWhere((iterator) {
        if (!iterator.moveNext()) {
          return true;
        }
        if (interleaved.length < maxPrograms) {
          interleaved.add(iterator.current);
        }
        return false;
      });
    }
    return interleaved;
  }

  static int _marqueeSourcePriority(MarqueeSource source) {
    if (!source.enabledByDefault) {
      return 50;
    }
    if (source.kind == TvProgramKind.watchNext) {
      return 0;
    }
    final String key = (source.channelKey ?? "").toLowerCase();
    final String name = (source.channelName ?? "").toLowerCase();
    if (source.packageName == TvProgram.stremioPackage) {
      if (key == "continue_watching_channel" || name.contains("continue watching")) {
        return 1;
      }
      if (key == "library_series_channel" || name.contains("library - series")) {
        return 4;
      }
      if (key == "library_movie_channel" || name.contains("library - movies")) {
        return 5;
      }
      return 6;
    }
    if (source.packageName == TvProgram.youtubePackage && (key == "yt_158" || name.contains("recommended"))) {
      return 2;
    }
    if (source.packageName == TvProgram.netflixPackage) {
      return 3;
    }
    return 4;
  }

  static List<TvProgram> _curatePackageFeed(
    String packageName,
    List<TvProgram> programs, {
    required int maxItems,
  }) {
    Iterable<TvProgram> filtered = programs;

    if (packageName == TvProgram.youtubePackage) {
      // Exclude Free movies from YouTube (yt_502) and YouTube Music (yt_828).
      final List<TvProgram> clean = programs.where((p) {
        final String key = (p.channelKey ?? "").toLowerCase();
        final String name = (p.channelName ?? "").toLowerCase();
        if (key == "yt_502" || name.contains("free movies")) {
          return false;
        }
        if (key == "yt_828" || name.contains("youtube music")) {
          return false;
        }
        return true;
      }).toList();

      // Prefer Recommended for you (yt_158) + Watch Next; only fall back to Trending if none exist.
      final List<TvProgram> recommended = clean.where((p) {
        if (p.kind == TvProgramKind.watchNext) {
          return true;
        }
        final String key = (p.channelKey ?? "").toLowerCase();
        final String name = (p.channelName ?? "").toLowerCase();
        return key == "yt_158" || name.contains("recommended");
      }).toList();

      filtered = recommended.isNotEmpty ? recommended : clean;
    } else if (packageName == TvProgram.stremioPackage) {
      filtered = programs.where((p) {
        final String key = (p.channelKey ?? "").toLowerCase();
        final String name = (p.channelName ?? "").toLowerCase();
        return key != "library_channel_channel" && !name.contains("library - channels");
      });
    }

    final List<TvProgram> sorted = List<TvProgram>.of(filtered);
    mergeSort(sorted, compare: (a, b) => _channelPriority(packageName, a).compareTo(_channelPriority(packageName, b)));

    final Set<String> seenTitles = {};
    final Set<String> seenIntents = {};
    final List<TvProgram> deduped = [];

    for (final program in sorted) {
      final String normalizedTitle = program.title.trim().toLowerCase();
      final String? intentUri = program.intentUri;
      if (seenTitles.contains(normalizedTitle) || (intentUri != null && seenIntents.contains(intentUri))) {
        continue;
      }
      seenTitles.add(normalizedTitle);
      if (intentUri != null) {
        seenIntents.add(intentUri);
      }
      deduped.add(program);
      if (deduped.length >= maxItems) {
        break;
      }
    }

    return List.unmodifiable(deduped);
  }

  static int _channelPriority(String packageName, TvProgram program) {
    if (program.kind == TvProgramKind.watchNext) {
      return 0;
    }

    final String key = (program.channelKey ?? "").toLowerCase();
    final String name = (program.channelName ?? "").toLowerCase();

    if (packageName == TvProgram.stremioPackage) {
      if (key == "continue_watching_channel" || name.contains("continue watching")) {
        return 1;
      }
      if (key == "library_series_channel" || name.contains("library - series")) {
        return 2;
      }
      if (key == "library_movie_channel" || name.contains("library - movies")) {
        return 3;
      }
      return 4;
    }

    if (packageName == TvProgram.youtubePackage) {
      if (key == "yt_158" || name.contains("recommended")) {
        return 1;
      }
      if (key == "yt_249" || name.contains("trending")) {
        return 2;
      }
      return 3;
    }

    return 1;
  }

  List<TvProgram> programsExcluding(Set<String> disabledSourceIds) =>
      programs.where((program) => !disabledSourceIds.contains(program.sourceId)).toList(growable: false);

  /// Interleaves programs only from sources enabled by default (plus explicit opt-ins,
  /// minus explicit opt-outs), preserving high-signal priority order.
  List<TvProgram> programsForMarquee({
    Set<String> disabledSourceIds = const {},
    Set<String> enabledSourceIds = const {},
    int maxPrograms = 40,
  }) {
    final List<List<TvProgram>> activeLists = [];
    for (final source in sources) {
      final bool enabled = disabledSourceIds.contains(source.id)
          ? false
          : enabledSourceIds.contains(source.id)
              ? true
              : source.enabledByDefault;
      if (enabled) {
        final List<TvProgram>? items = _programsBySource[source.id];
        if (items != null && items.isNotEmpty) {
          activeLists.add(items);
        }
      }
    }
    return _interleaveSources(activeLists, maxPrograms: maxPrograms);
  }

  /// Keeps only sources published by the given (launchable) packages.
  MarqueeCatalog restrictedTo(Set<String> packageNames) => MarqueeCatalog(
    sources.where((source) => packageNames.contains(source.packageName)).toList(growable: false),
    programs.where((program) => packageNames.contains(program.packageName)).toList(growable: false),
    {
      for (final entry in programsByPackage.entries)
        if (packageNames.contains(entry.key) && entry.value.isNotEmpty) entry.key: entry.value,
    },
    {
      for (final entry in _programsBySource.entries)
        if (entry.value.isNotEmpty && packageNames.contains(entry.value.first.packageName)) entry.key: entry.value,
    },
  );
}
