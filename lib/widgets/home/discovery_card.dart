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

import 'package:flauncher/models/now_playing_session.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/widgets/home/glass.dart';
import 'package:flauncher/widgets/home/service_badge_icon.dart';
import 'package:flauncher/widgets/home/tv_artwork_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Selects rotating Discovery picks from [MarqueeService.appFeeds] and [items],
/// preferring Stremio & UK Streaming Catalog items not currently shown in Continue Watching.
List<TvProgram> selectDiscoveryPrograms({
  required Map<String, List<TvProgram>> appFeeds,
  required List<TvProgram> items,
  Set<String> excludedTitles = const {},
  int maxItems = 20,
}) {
  final List<TvProgram> catalogPicks = [];
  final List<TvProgram> stremioPicks = [];
  final List<TvProgram> otherFeedPicks = [];

  for (final MapEntry<String, List<TvProgram>> entry in appFeeds.entries) {
    for (final TvProgram program in entry.value) {
      if (program.isStreamingCatalog) {
        catalogPicks.add(program);
      } else if (program.packageName == TvProgram.stremioPackage) {
        stremioPicks.add(program);
      } else {
        otherFeedPicks.add(program);
      }
    }
  }

  final List<TvProgram> ordered = [
    ...catalogPicks,
    ...stremioPicks,
    ...otherFeedPicks,
    ...items,
  ];

  final Set<String> normalizedExcluded = {
    for (final String raw in excludedTitles) ...mediaTitleKeys(raw),
  };

  final Set<String> seenTitles = {};
  final List<TvProgram> result = [];
  for (final TvProgram program in ordered) {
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

  if (result.isEmpty && items.isNotEmpty) {
    final Set<String> fallbackSeen = {};
    for (final TvProgram program in items) {
      final String key = program.title.trim().toLowerCase();
      if (key.isNotEmpty && fallbackSeen.add(key)) {
        result.add(program);
        if (result.length >= maxItems) {
          break;
        }
      }
    }
  }

  return result;
}

/// Rightmost Bento widget displaying rotating Stremio / streaming catalog picks
/// (164dp tall, 16dp radius, rotates every 15s inside a RepaintBoundary).
class DiscoveryCard extends StatefulWidget {
  static const double cardHeight = 164;
  static const double borderRadius = 16;
  static const Duration rotationInterval = Duration(seconds: 15);

  final Set<String> excludedTitles;
  final FocusNode? focusNode;
  final VoidCallback? onEmptyActivate;

  const DiscoveryCard({
    super.key,
    this.excludedTitles = const {},
    this.focusNode,
    this.onEmptyActivate,
  });

  @override
  State<DiscoveryCard> createState() => _DiscoveryCardState();
}

class _DiscoveryCardState extends State<DiscoveryCard> {
  Timer? _rotationTimer;
  int _index = 0;
  int _candidateCount = 0;

  @override
  void dispose() {
    _rotationTimer?.cancel();
    _rotationTimer = null;
    super.dispose();
  }

  void _syncTimer(int count) {
    if (count == _candidateCount && (count <= 1 || _rotationTimer != null)) {
      return;
    }
    _candidateCount = count;
    _rotationTimer?.cancel();
    _rotationTimer = null;
    if (count > 1) {
      _rotationTimer = Timer.periodic(DiscoveryCard.rotationInterval, (_) {
        if (mounted && _candidateCount > 1) {
          setState(() => _index = (_index + 1) % _candidateCount);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final MarqueeService marquee = context.watch<MarqueeService>();
    final List<TvProgram> picks = selectDiscoveryPrograms(
      appFeeds: marquee.appFeeds,
      items: marquee.items,
      excludedTitles: widget.excludedTitles,
    );
    _syncTimer(picks.length);

    if (picks.isEmpty) {
      return RepaintBoundary(
        child: SizedBox(
          height: DiscoveryCard.cardHeight,
          child: _EmptyDiscoveryTile(
            focusNode: widget.focusNode,
            onActivate: widget.onEmptyActivate,
          ),
        ),
      );
    }

    final TvProgram program = picks[_index % picks.length];
    final String? subtitle = program.cardSubtitle;

    return RepaintBoundary(
      child: FocusGlow(
        key: const Key("discovery-card"),
        focusNode: widget.focusNode,
        borderRadius: DiscoveryCard.borderRadius,
        focusedScale: 1.03,
        onActivate: () => marquee.launch(program),
        builder: (context, focused) => AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          height: DiscoveryCard.cardHeight,
          decoration: BoxDecoration(
            color: const Color(0xFF10141D),
            borderRadius: BorderRadius.circular(DiscoveryCard.borderRadius),
            border: Border.all(
              color: focused ? Colors.white : Colors.white.withOpacity(0.16),
              width: focused ? 2.0 : 1.0,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(DiscoveryCard.borderRadius - 1.5),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 450),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              layoutBuilder: (current, previous) => Stack(
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              child: Stack(
                key: ValueKey("${program.sourceId}#${program.id}"),
                fit: StackFit.expand,
                children: [
                  if (program.backdropUri != null)
                    Image(
                      image: TvArtworkImage.forUri(program.backdropUri!, maxWidth: 560),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const _DiscoveryFallback(),
                    )
                  else
                    const _DiscoveryFallback(),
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
                        Container(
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
                                packageName: program.packageName,
                                height: 11,
                                color: Colors.white.withOpacity(0.92),
                              ),
                              const SizedBox(width: 6),
                              const Text(
                                "DISCOVER",
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.7,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 11,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _DiscoveryTitleOrLogo(program: program),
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
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DiscoveryTitleOrLogo extends StatelessWidget {
  final TvProgram program;

  const _DiscoveryTitleOrLogo({required this.program});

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

class _EmptyDiscoveryTile extends StatelessWidget {
  final FocusNode? focusNode;
  final VoidCallback? onActivate;

  const _EmptyDiscoveryTile({this.focusNode, this.onActivate});

  @override
  Widget build(BuildContext context) => FocusGlow(
    key: const Key("discovery-card"),
    focusNode: focusNode,
    borderRadius: DiscoveryCard.borderRadius,
    focusedScale: 1.03,
    onActivate: onActivate,
    builder: (context, focused) => GlassPanel(
      borderRadius: DiscoveryCard.borderRadius,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
            decoration: BoxDecoration(
              color: const Color(0xBF0B0E16),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: Colors.white.withOpacity(0.16), width: 0.8),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ServiceBadgeIcon(
                  packageName: TvProgram.stremioPackage,
                  height: 11,
                  color: Colors.white,
                ),
                SizedBox(width: 6),
                Text(
                  "DISCOVER",
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "Explore Stremio",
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
                "Trending movies & series",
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
  );
}

class _DiscoveryFallback extends StatelessWidget {
  const _DiscoveryFallback();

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
