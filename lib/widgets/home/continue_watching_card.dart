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

import 'package:flauncher/models/now_playing_session.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flauncher/widgets/home/tv_artwork_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Selects Continue Watching programs from [MarqueeService]:
/// 1. Stremio Continue Watching (`packageName == stremioPackage` and channel name contains "continue",
///    channel key is `continue_watching_channel`, or `kind == watchNext`).
/// 2. Any other `TvProgramKind.watchNext` items.
/// Deduplicated by normalized title and excluding any items matching [excludedTitles]
/// or [nowPlaying]; falls back to [items] when no Continue Watching / Watch Next items exist.
List<TvProgram> selectContinueWatchingPrograms({
  required Map<String, List<TvProgram>> appFeeds,
  required List<TvProgram> items,
  int maxItems = 2,
  Set<String> excludedTitles = const {},
  NowPlayingSession? nowPlaying,
}) {
  if (maxItems <= 0) {
    return const [];
  }

  final Set<String> normalizedExcluded = {
    for (final String raw in excludedTitles) ...mediaTitleKeys(raw),
    if (nowPlaying != null) ...nowPlaying.exclusionKeys,
  };

  final List<TvProgram> stremioCw = [];
  final List<TvProgram> watchNext = [];

  bool isStremioContinueWatching(TvProgram p) {
    if (p.packageName != TvProgram.stremioPackage) {
      return false;
    }
    final String name = (p.channelName ?? "").toLowerCase();
    final String key = (p.channelKey ?? "").toLowerCase();
    return name.contains("continue") ||
        key == "continue_watching_channel" ||
        p.kind == TvProgramKind.watchNext;
  }

  // Scan Stremio feed first so Stremio Continue Watching is always prioritized.
  for (final TvProgram p in appFeeds[TvProgram.stremioPackage] ?? const []) {
    if (isStremioContinueWatching(p)) {
      stremioCw.add(p);
    }
  }
  for (final TvProgram p in items) {
    if (isStremioContinueWatching(p)) {
      stremioCw.add(p);
    } else if (p.kind == TvProgramKind.watchNext) {
      watchNext.add(p);
    }
  }
  for (final List<TvProgram> feed in appFeeds.values) {
    for (final TvProgram p in feed) {
      if (p.kind == TvProgramKind.watchNext && !isStremioContinueWatching(p)) {
        watchNext.add(p);
      }
    }
  }

  final List<TvProgram> prioritized = [...stremioCw, ...watchNext];
  final List<TvProgram> pool = prioritized.isNotEmpty ? prioritized : items;

  final Set<String> seenTitles = {};
  final List<TvProgram> result = [];
  for (final TvProgram program in pool) {
    final String key = program.title.trim().toLowerCase();
    if (key.isEmpty || seenTitles.contains(key)) {
      continue;
    }
    if (normalizedExcluded.isNotEmpty &&
        mediaTitleKeys(program.title).any(normalizedExcluded.contains)) {
      continue;
    }
    seenTitles.add(key);
    result.add(program);
    if (result.length >= maxItems) {
      break;
    }
  }
  return result;
}

/// Secondary homepage Bento widget showing 1 or 2 side-by-side focusable
/// Continue Watching tiles (164dp tall, 16dp radius, zero BackdropFilter).
class ContinueWatchingCard extends StatelessWidget {
  static const double cardHeight = 164;
  static const double borderRadius = 16;

  final FocusNode primaryFocusNode;
  final int maxItems;
  final Set<String> excludedTitles;
  final NowPlayingSession? nowPlaying;
  final VoidCallback? onEmptyActivate;

  const ContinueWatchingCard({
    super.key,
    required this.primaryFocusNode,
    this.maxItems = 2,
    this.excludedTitles = const {},
    this.nowPlaying,
    this.onEmptyActivate,
  });

  @override
  Widget build(BuildContext context) {
    final MarqueeService marquee = context.watch<MarqueeService>();
    final List<TvProgram> programs = selectContinueWatchingPrograms(
      appFeeds: marquee.appFeeds,
      items: marquee.items,
      maxItems: maxItems,
      excludedTitles: excludedTitles,
      nowPlaying: nowPlaying,
    );

    if (programs.isEmpty) {
      return RepaintBoundary(
        child: SizedBox(
          height: cardHeight,
          child: _EmptyContinueWatchingTile(
            focusNode: primaryFocusNode,
            onActivate: onEmptyActivate,
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: SizedBox(
        height: cardHeight,
        child: Row(
          children: [
            for (int i = 0; i < programs.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: _ContinueWatchingTile(
                  key: ValueKey("continue-watching-tile:$i:${programs[i].sourceId}#${programs[i].id}"),
                  program: programs[i],
                  focusNode: i == 0 ? primaryFocusNode : null,
                  onActivate: () => marquee.launch(programs[i]),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContinueWatchingTile extends StatelessWidget {
  final TvProgram program;
  final FocusNode? focusNode;
  final VoidCallback onActivate;

  const _ContinueWatchingTile({
    super.key,
    required this.program,
    required this.focusNode,
    required this.onActivate,
  });

  @override
  Widget build(BuildContext context) {
    final String? subtitle = program.cardSubtitle;

    return FocusGlow(
      focusNode: focusNode,
      borderRadius: ContinueWatchingCard.borderRadius,
      focusedScale: 1.03,
      onActivate: onActivate,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        height: ContinueWatchingCard.cardHeight,
        decoration: BoxDecoration(
          color: const Color(0xFF10141D),
          borderRadius: BorderRadius.circular(ContinueWatchingCard.borderRadius),
          border: Border.all(
            color: focused ? Colors.white : Colors.white.withOpacity(0.16),
            width: focused ? 2.0 : 1.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(ContinueWatchingCard.borderRadius - 1.5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (program.backdropUri != null)
                Image(
                  image: TvArtworkImage.forUri(program.backdropUri!, maxWidth: 560),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const _TileFallback(),
                )
              else
                const _TileFallback(),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x9906080E), Color(0x2806080E), Color(0xE606080E)],
                    stops: [0.0, 0.42, 1.0],
                  ),
                ),
              ),
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Row(
                  children: [
                    _HeaderBadge(
                      label: "CONTINUE WATCHING",
                      packageName: program.packageName,
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 12,
                right: 12,
                bottom: program.hasResumeProgress ? 13 : 11,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ProgramTitleOrLogo(program: program),
                    if (subtitle != null && subtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          color: Colors.white.withOpacity(0.76),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (program.hasResumeProgress)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 3.5,
                  child: LinearProgressIndicator(
                    value: program.progress,
                    backgroundColor: Colors.white.withOpacity(0.24),
                    valueColor: const AlwaysStoppedAnimation(Colors.white),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProgramTitleOrLogo extends StatelessWidget {
  final TvProgram program;

  const _ProgramTitleOrLogo({required this.program});

  Widget _titleText() => Text(
    program.title,
    maxLines: 2,
    overflow: TextOverflow.ellipsis,
    style: const TextStyle(
      fontSize: 14,
      height: 1.15,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
      color: Colors.white,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final String? logoUri = program.logoUri;
    if (logoUri == null) {
      return _titleText();
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 32, maxWidth: 180),
      child: Image(
        image: TvArtworkImage.forUri(logoUri, maxWidth: 360),
        fit: BoxFit.contain,
        alignment: Alignment.bottomLeft,
        errorBuilder: (_, __, ___) => _titleText(),
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) {
            return child;
          }
          return _titleText();
        },
      ),
    );
  }
}

class _HeaderBadge extends StatelessWidget {
  final String label;
  final String packageName;

  const _HeaderBadge({required this.label, required this.packageName});

  @override
  Widget build(BuildContext context) => Flexible(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: const Color(0xBF0B0E16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withOpacity(0.16), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ServiceBadgeIcon(
            packageName: packageName,
            height: 11,
            color: Colors.white.withOpacity(0.92),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _EmptyContinueWatchingTile extends StatelessWidget {
  final FocusNode focusNode;
  final VoidCallback? onActivate;

  const _EmptyContinueWatchingTile({
    required this.focusNode,
    this.onActivate,
  });

  @override
  Widget build(BuildContext context) => FocusGlow(
    focusNode: focusNode,
    borderRadius: ContinueWatchingCard.borderRadius,
    focusedScale: 1.03,
    onActivate: onActivate,
    builder: (context, focused) => GlassPanel(
      borderRadius: ContinueWatchingCard.borderRadius,
      padding: const EdgeInsets.all(14),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(ContinueWatchingCard.borderRadius - 4),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Row(
              children: [
                _HeaderBadge(
                  label: "CONTINUE WATCHING",
                  packageName: TvProgram.stremioPackage,
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Nothing in progress",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withOpacity(focused ? 1.0 : 0.88),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  "Start watching on Stremio to resume here",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    color: Colors.white.withOpacity(0.58),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _TileFallback extends StatelessWidget {
  const _TileFallback();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF1A2030), Color(0xFF0C1018)],
      ),
    ),
  );
}
