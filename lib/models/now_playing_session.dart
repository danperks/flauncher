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

import 'package:flutter/foundation.dart';

final RegExp _trailingYearPattern = RegExp(r"\s*[\(\[]\s*(?:19|20)\d{2}\s*[\)\]]\s*$");
final RegExp _episodeSuffixPattern = RegExp(
  r"\s*(?:[-–—·•|:]\s*|\s+)(?:s\d+[\s.]*e\d+|s\d+\b|\d+x\d+|season\s+\d+|ep(?:isode)?\.?\s*\d+)\b.*$",
  caseSensitive: false,
);
final RegExp _spacedSeparatorPattern = RegExp(r"\s+[-–—·•|]\s+");
final RegExp _whitespacePattern = RegExp(r"\s+");

/// Builds normalized lookup keys from a media title or subtitle, including
/// base series/movie variants with episode suffixes (` - S01E02`, ` · S1E2`,
/// `: S1E2`, ` - Episode Title`) and trailing release years (` (2024)`) stripped.
Set<String> mediaTitleKeys(String? raw) {
  if (raw == null) {
    return const {};
  }
  final String normalized = raw.trim().replaceAll(_whitespacePattern, " ").toLowerCase();
  if (normalized.isEmpty) {
    return const {};
  }

  final Set<String> keys = {normalized};

  void addCandidate(String value) {
    final String cleaned = value.trim().replaceAll(_whitespacePattern, " ");
    if (cleaned.isNotEmpty) {
      keys.add(cleaned);
    }
  }

  final String withoutYear = normalized.replaceFirst(_trailingYearPattern, "").trim();
  addCandidate(withoutYear);

  for (final String source in [normalized, withoutYear]) {
    final String withoutEpisode = source.replaceFirst(_episodeSuffixPattern, "").trim();
    if (withoutEpisode.isNotEmpty && withoutEpisode != source) {
      addCandidate(withoutEpisode);
      addCandidate(withoutEpisode.replaceFirst(_trailingYearPattern, ""));
    }

    final RegExpMatch? sepMatch = _spacedSeparatorPattern.firstMatch(source);
    if (sepMatch != null && sepMatch.start > 0) {
      final String prefix = source.substring(0, sepMatch.start).trim();
      addCandidate(prefix);
      addCandidate(prefix.replaceFirst(_trailingYearPattern, ""));
    }
  }

  return keys;
}

/// Builds normalized exclusion keys from active Now Playing session metadata so
/// Continue Watching and Discovery cards do not repeat the currently playing title.
Set<String> buildNowPlayingExclusionKeys({
  String? title,
  String? artist,
  String? album,
  String? subtitle,
}) {
  final Set<String> keys = {};
  keys.addAll(mediaTitleKeys(title));
  keys.addAll(mediaTitleKeys(subtitle));
  keys.addAll(mediaTitleKeys(artist));
  keys.addAll(mediaTitleKeys(album));
  return keys;
}

/// Snapshot of an active Android MediaSession pushed from native code.
class NowPlayingSession {
  final String packageName;
  final String appName;
  final String title;
  final String artist;
  final String album;
  final int durationMs;
  final int positionMs;
  final double speed;
  final int lastUpdateElapsedMs;
  final int? capturedElapsedMs;
  final DateTime receivedAt;
  final bool isPlaying;
  final String? artUri;
  final Uint8List? artBytes;

  NowPlayingSession({
    required this.packageName,
    required this.appName,
    required this.title,
    this.artist = "",
    this.album = "",
    this.durationMs = 0,
    this.positionMs = 0,
    this.speed = 1.0,
    this.lastUpdateElapsedMs = 0,
    this.capturedElapsedMs,
    DateTime? receivedAt,
    this.isPlaying = false,
    this.artUri,
    this.artBytes,
  }) : receivedAt = receivedAt ?? DateTime.now();

  factory NowPlayingSession.fromMap(Map<dynamic, dynamic> map, {DateTime? receivedAt}) {
    final String packageName = (map["packageName"] as String?)?.trim() ?? "";
    final String rawAppName = (map["appName"] as String?)?.trim() ?? "";
    final String? rawArtUri = (map["artUri"] as String?)?.trim();
    final Object? rawArtBytes = map["artBytes"];

    return NowPlayingSession(
      packageName: packageName,
      appName: rawAppName.isNotEmpty ? rawAppName : packageName,
      title: (map["title"] as String?)?.trim() ?? "",
      artist: (map["artist"] as String?)?.trim() ?? "",
      album: (map["album"] as String?)?.trim() ?? "",
      durationMs: ((map["durationMs"] as num?)?.toInt() ?? 0).clamp(0, 1 << 52),
      positionMs: ((map["positionMs"] as num?)?.toInt() ?? 0).clamp(0, 1 << 52),
      speed: (map["speed"] as num?)?.toDouble() ?? 1.0,
      lastUpdateElapsedMs: (map["lastUpdateElapsedMs"] as num?)?.toInt() ?? 0,
      capturedElapsedMs: (map["capturedElapsedMs"] as num?)?.toInt(),
      receivedAt: receivedAt,
      isPlaying: map["isPlaying"] == true,
      artUri: rawArtUri != null && rawArtUri.isNotEmpty ? rawArtUri : null,
      artBytes: rawArtBytes is Uint8List && rawArtBytes.isNotEmpty ? rawArtBytes : null,
    );
  }

  /// Combined "Artist · Album" subtitle, omitting empty or duplicate segments.
  String get subtitle {
    final bool hasArtist = artist.isNotEmpty;
    final bool hasAlbum = album.isNotEmpty && album != artist;
    if (hasArtist && hasAlbum) {
      return "$artist · $album";
    }
    if (hasArtist) {
      return artist;
    }
    if (hasAlbum) {
      return album;
    }
    return "";
  }

  /// Extrapolated playback position in milliseconds at [now].
  int positionAt(DateTime now) {
    final int base = positionMs < 0 ? 0 : positionMs;
    if (!isPlaying) {
      return durationMs > 0 ? base.clamp(0, durationMs) : base;
    }

    final double effectiveSpeed = speed > 0 ? speed : 1.0;
    final int nativeLagMs = (capturedElapsedMs != null &&
            lastUpdateElapsedMs > 0 &&
            capturedElapsedMs! > lastUpdateElapsedMs)
        ? capturedElapsedMs! - lastUpdateElapsedMs
        : 0;
    final int localElapsedMs = now.difference(receivedAt).inMilliseconds;
    final int totalElapsedMs = nativeLagMs + (localElapsedMs > 0 ? localElapsedMs : 0);
    final int extrapolated = base + (totalElapsedMs * effectiveSpeed).round();
    if (durationMs > 0) {
      return extrapolated.clamp(0, durationMs);
    }
    return extrapolated < 0 ? 0 : extrapolated;
  }

  /// Normalized playback progress in `[0.0, 1.0]` at [now].
  double progressAt(DateTime now) {
    if (durationMs <= 0) {
      return 0.0;
    }
    return (positionAt(now) / durationMs).clamp(0.0, 1.0);
  }

  /// Stable cache identity for artwork so playback-state ticks don't reload images.
  String get artworkKey => "$packageName|$title|$album|${artUri ?? (artBytes?.length ?? 0)}";

  /// Normalized title/subtitle/series keys used to deduplicate home Bento cards.
  Set<String> get exclusionKeys => buildNowPlayingExclusionKeys(
        title: title,
        artist: artist,
        album: album,
        subtitle: subtitle,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NowPlayingSession &&
          packageName == other.packageName &&
          appName == other.appName &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          durationMs == other.durationMs &&
          positionMs == other.positionMs &&
          speed == other.speed &&
          lastUpdateElapsedMs == other.lastUpdateElapsedMs &&
          capturedElapsedMs == other.capturedElapsedMs &&
          isPlaying == other.isPlaying &&
          artUri == other.artUri &&
          listEquals(artBytes, other.artBytes);

  @override
  int get hashCode => Object.hash(
        packageName,
        appName,
        title,
        artist,
        album,
        durationMs,
        positionMs,
        speed,
        lastUpdateElapsedMs,
        capturedElapsedMs,
        isPlaying,
        artUri,
        artBytes?.length,
      );
}
