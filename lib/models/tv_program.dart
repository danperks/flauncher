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

// TvContract aspect ratio constants.
const int _aspectRatio16x9 = 0;
const int _aspectRatio3x2 = 1;

// TvContract review rating styles.
const int _reviewRatingStylePercentage = 2;

enum TvProgramKind { preview, watchNext }

class MarqueeSource {
  final String id;
  final String packageName;
  final TvProgramKind kind;

  /// The preview channel display name; null for Watch Next.
  final String? channelName;
  final int programCount;

  const MarqueeSource({
    required this.id,
    required this.packageName,
    required this.kind,
    required this.channelName,
    required this.programCount,
  });

  static String previewSourceId(String packageName, String channelName) => "channel:$packageName/$channelName";

  static String watchNextSourceId(String packageName) => "watch_next:$packageName";
}

class TvProgram {
  final int id;
  final String sourceId;
  final String packageName;
  final TvProgramKind kind;
  final String? channelName;
  final String title;
  final String? episodeTitle;
  final String? description;
  final String? backdropUri;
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
    required this.kind,
    required this.title,
    this.channelName,
    this.episodeTitle,
    this.description,
    this.backdropUri,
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

  /// Builds a program from a raw TvProvider row, or returns null when it can't be featured.
  static TvProgram? fromProviderRow(Map<dynamic, dynamic> row, TvProgramKind kind, {String? channelName}) {
    final String? packageName = _string(row["package_name"]);
    final String? title = _string(row["title"]);
    if (packageName == null || title == null || row["browsable"] == 0) {
      return null;
    }

    final String? backdropUri = _pickBackdrop(row);
    if (backdropUri == null) {
      return null;
    }

    final String sourceId = kind == TvProgramKind.preview
        ? MarqueeSource.previewSourceId(packageName, channelName ?? "")
        : MarqueeSource.watchNextSourceId(packageName);

    return TvProgram(
      id: _int(row["_id"]) ?? 0,
      sourceId: sourceId,
      packageName: packageName,
      kind: kind,
      channelName: channelName,
      title: title,
      episodeTitle: _string(row["episode_title"]) == title ? null : _string(row["episode_title"]),
      description: _string(row["short_description"]) ?? _string(row["long_description"]),
      backdropUri: backdropUri,
      genres: _genres(_string(row["canonical_genre"])),
      durationMillis: _int(row["duration_millis"]),
      releaseYear: _releaseYear(_string(row["release_date"])),
      contentRating: _contentRating(_string(row["content_rating"])),
      reviewRating: _reviewRating(_string(row["review_rating"]), _int(row["review_rating_style"])),
      intentUri: _string(row["intent_uri"]),
      seasonNumber: _string(row["season_display_number"]),
      episodeNumber: _string(row["episode_display_number"]),
      playbackPositionMillis: _int(row["last_playback_position_millis"]),
      weight: _int(row["weight"]) ?? 0,
      lastEngagement: _int(row["last_engagement_time_utc_millis"]) ?? 0,
    );
  }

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

  static String? _pickBackdrop(Map<dynamic, dynamic> row) {
    final String? poster = _string(row["poster_art_uri"]);
    final String? thumbnail = _string(row["thumbnail_uri"]);
    final int? posterRatio = _int(row["poster_art_aspect_ratio"]);
    final int? thumbnailRatio = _int(row["thumbnail_aspect_ratio"]);

    bool isWide(int? ratio) => ratio == _aspectRatio16x9 || ratio == _aspectRatio3x2;

    final String? picked;
    if (poster != null && isWide(posterRatio)) {
      picked = poster;
    } else if (thumbnail != null && (isWide(thumbnailRatio) || thumbnailRatio == null)) {
      picked = thumbnail;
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

  const MarqueeCatalog(this.sources, this.programs);

  static const MarqueeCatalog empty = MarqueeCatalog([], []);

  /// Groups raw TvProvider rows into sources and interleaves their programs so a single app
  /// doesn't dominate the marquee. Recent Watch Next entries come first.
  factory MarqueeCatalog.fromProviderRows({
    required List<Map<dynamic, dynamic>> channels,
    required List<Map<dynamic, dynamic>> previewPrograms,
    required List<Map<dynamic, dynamic>> watchNextPrograms,
    int maxPrograms = 40,
  }) {
    final Map<int, String> channelNames = {
      for (final channel in channels)
        if (channel["_id"] is int) channel["_id"] as int: TvProgram._string(channel["display_name"]) ?? ""
    };

    final List<TvProgram> previews = previewPrograms
        .map((row) => TvProgram.fromProviderRow(row, TvProgramKind.preview,
            channelName: channelNames[TvProgram._int(row["channel_id"])] ?? ""))
        .whereType<TvProgram>()
        .toList();
    previews.sort((a, b) => b.weight.compareTo(a.weight));

    final List<TvProgram> watchNext = watchNextPrograms
        .map((row) => TvProgram.fromProviderRow(row, TvProgramKind.watchNext))
        .whereType<TvProgram>()
        .toList();
    watchNext.sort((a, b) => b.lastEngagement.compareTo(a.lastEngagement));

    final Map<String, List<TvProgram>> bySource = {};
    for (final program in [...watchNext, ...previews]) {
      bySource.putIfAbsent(program.sourceId, () => []).add(program);
    }

    final List<MarqueeSource> sources = bySource.values.map((programs) => MarqueeSource(
      id: programs.first.sourceId,
      packageName: programs.first.packageName,
      kind: programs.first.kind,
      channelName: programs.first.channelName,
      programCount: programs.length,
    )).toList();

    final List<TvProgram> interleaved = [];
    final List<Iterator<TvProgram>> iterators = bySource.values.map((programs) => programs.iterator).toList();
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

    return MarqueeCatalog(sources, interleaved);
  }

  List<TvProgram> programsExcluding(Set<String> disabledSourceIds) =>
      programs.where((program) => !disabledSourceIds.contains(program.sourceId)).toList(growable: false);

  /// Keeps only sources published by the given (launchable) packages.
  MarqueeCatalog restrictedTo(Set<String> packageNames) => MarqueeCatalog(
    sources.where((source) => packageNames.contains(source.packageName)).toList(growable: false),
    programs.where((program) => packageNames.contains(program.packageName)).toList(growable: false),
  );
}
