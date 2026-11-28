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

import 'package:flauncher/app_image_type.dart';
import 'package:flauncher/models/app.dart';
import 'package:flauncher/models/category.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/widgets/app_card.dart';
import 'package:flauncher/widgets/apps_grid.dart';
import 'package:flauncher/widgets/category_row.dart';
import 'package:flauncher/widgets/ensure_visible.dart';
import 'package:flauncher/widgets/home/tv_artwork_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:tuple/tuple.dart';

const List<LogicalKeyboardKey> _activationKeys = [
  LogicalKeyboardKey.select,
  LogicalKeyboardKey.enter,
  LogicalKeyboardKey.gameButtonA,
];

const List<String> _preferredFeedOrder = [
  TvProgram.stremioPackage,
  TvProgram.itvxPackage,
  TvProgram.youtubePackage,
  TvProgram.netflixPackage,
  TvProgram.bbcIplayerPackage,
  TvProgram.disneyPlusPackage,
  TvProgram.primeVideoPackage,
  TvProgram.channel4Package,
];

/// Orders launchable apps that have TvProvider feeds:
/// preferred streaming apps first (Stremio, ITVX, YouTube, Netflix), then dock order,
/// then remaining apps alphabetically by name.
List<App> orderFeedApps(
  List<App> applications,
  Map<String, List<TvProgram>> appFeeds, {
  List<String> dockPackages = const [],
}) {
  final List<App> withFeeds = applications
      .where((app) => !app.hidden && (appFeeds[app.packageName]?.isNotEmpty ?? false))
      .toList();

  int rank(App app) {
    final int preferredIdx = _preferredFeedOrder.indexOf(app.packageName);
    if (preferredIdx != -1) {
      return preferredIdx;
    }
    final int dockIdx = dockPackages.indexOf(app.packageName);
    if (dockIdx != -1) {
      return _preferredFeedOrder.length + dockIdx;
    }
    return _preferredFeedOrder.length + dockPackages.length + 1;
  }

  withFeeds.sort((a, b) {
    final int cmp = rank(a).compareTo(rank(b));
    return cmp != 0 ? cmp : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return withFeeds;
}

/// Filters out apps already displayed in Page 2's vertical feed rows from the bottom
/// launcher sections, omitting any [Category] that has no remaining apps.
/// Does not mutate the original [sections] or underlying database state.
List<LauncherSection> filterSectionsExcludingPackages(
  List<LauncherSection> sections,
  Set<String> excludedPackages,
) {
  if (excludedPackages.isEmpty) {
    return sections;
  }
  final List<LauncherSection> filtered = [];
  for (final LauncherSection section in sections) {
    if (section is Category) {
      final List<App> remaining = section.applications
          .where((app) => !excludedPackages.contains(app.packageName))
          .toList(growable: false);
      if (remaining.isEmpty) {
        continue;
      }
      filtered.add(
        Category.withApplications(
          name: section.name,
          applications: remaining,
          id: section.id,
          order: section.order,
          columnsCount: section.columnsCount,
          rowHeight: section.rowHeight,
          sort: section.sort,
          type: section.type,
        ),
      );
    } else {
      filtered.add(section);
    }
  }
  return filtered;
}

/// Page 2 ("Apps & Up Next"): top peeking Favourite Apps shelf (`dockCategory`)
/// followed by a vertical stack of feed-backed app rows (pinned app card on the
/// left + horizontal 16:9 recommendations / Continue Watching carousel on the right)
/// and the regular launcher sections so every installed app stays reachable.
class AppsUpNextPage extends StatelessWidget {
  final Category? dockCategory;
  final bool peekingOnly;
  final List<LauncherSection> sections;
  final ScrollController scrollController;

  const AppsUpNextPage({
    super.key,
    this.dockCategory,
    this.peekingOnly = false,
    required this.sections,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    final Category? effectiveDock = dockCategory;
    final bool hasPeekingDock = effectiveDock != null && effectiveDock.applications.isNotEmpty;

    if (peekingOnly && hasPeekingDock) {
      return SingleChildScrollView(
        controller: scrollController,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _TopAppsShelf(
              category: effectiveDock,
              peekingOnly: true,
            ),
          ],
        ),
      );
    }

    final AppsService appsService = context.watch<AppsService>();
    final MarqueeService marqueeService = context.watch<MarqueeService>();

    final List<String> dockPackages = (effectiveDock ?? appsService.dockCategory)?.applications
            .map((app) => app.packageName)
            .toList(growable: false)
        ?? const [];

    final List<App> allFeedApps = orderFeedApps(
      appsService.applications,
      marqueeService.appFeeds,
      dockPackages: dockPackages,
    );
    final Set<String> feedPackages = allFeedApps.map((app) => app.packageName).toSet();
    final List<LauncherSection> allFilteredSections = filterSectionsExcludingPackages(
      sections,
      feedPackages,
    );

    // Fallback when dockCategory is null/empty while peeking: keep only the first
    // reachable row mounted so D-pad Down can still focus Page 2 and trigger full mount.
    final List<App> feedApps = peekingOnly
        ? (allFeedApps.isNotEmpty ? [allFeedApps.first] : const [])
        : allFeedApps;
    final List<LauncherSection> filteredSections = peekingOnly
        ? (allFeedApps.isEmpty && allFilteredSections.isNotEmpty ? [allFilteredSections.first] : const [])
        : allFilteredSections;

    final Widget belowFold = TickerMode(
      enabled: !peekingOnly,
      child: Opacity(
        opacity: peekingOnly ? 0.0 : 1.0,
        child: Padding(
          padding: EdgeInsets.fromLTRB(28, effectiveDock != null ? 18 : 22, 0, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (effectiveDock == null)
                Padding(
                  padding: const EdgeInsets.only(right: 28, bottom: 14),
                  child: Row(
                    children: [
                      const Text(
                        "Apps & Up Next",
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: Colors.white,
                        ),
                      ),
                      const Spacer(),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.keyboard_arrow_up_rounded, size: 16, color: Colors.white.withOpacity(0.45)),
                          const SizedBox(width: 2),
                          Text(
                            "Home",
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withOpacity(0.45),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              for (final app in feedApps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: _AppFeedRow(
                    key: ValueKey("feed-row:${app.packageName}"),
                    app: app,
                    programs: marqueeService.appFeeds[app.packageName] ?? const [],
                  ),
                ),
              if (filteredSections.isNotEmpty) ...[
                if (feedApps.isNotEmpty) const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 28),
                  child: _LauncherSections(sections: filteredSections),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return SingleChildScrollView(
      controller: scrollController,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (effectiveDock != null)
            _TopAppsShelf(
              category: effectiveDock,
              peekingOnly: peekingOnly,
            ),
          belowFold,
        ],
      ),
    );
  }
}

class _TopAppsShelf extends StatelessWidget {
  static const double cardHeight = 54;

  final Category category;
  final bool peekingOnly;

  const _TopAppsShelf({
    required this.category,
    required this.peekingOnly,
  });

  @override
  Widget build(BuildContext context) {
    final List<App> apps = category.applications;

    return Padding(
      key: const Key("peeking-apps-shelf"),
      padding: const EdgeInsets.fromLTRB(48, 8, 48, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text(
                "Apps",
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  color: Colors.white.withOpacity(peekingOnly ? 0.72 : 0.92),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                peekingOnly ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_up_rounded,
                size: 16,
                color: Colors.white.withOpacity(peekingOnly ? 0.56 : 0.65),
              ),
              if (!peekingOnly) ...[
                const Spacer(),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.keyboard_arrow_up_rounded, size: 15, color: Colors.white.withOpacity(0.45)),
                    const SizedBox(width: 2),
                    Text(
                      "Home",
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withOpacity(0.45),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: cardHeight,
            child: apps.isEmpty
                ? const SizedBox.shrink()
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    itemCount: apps.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, index) => RepaintBoundary(
                      key: Key("top-app:${apps[index].packageName}"),
                      child: AppCard(
                        category: category,
                        application: apps[index],
                        autofocus: false,
                        onMove: (direction) => _onMove(context, category, direction, index),
                        onMoveEnd: () => context.read<AppsService>().saveApplicationOrderInCategory(category),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  void _onMove(BuildContext context, Category category, AxisDirection direction, int index) {
    int newIndex;
    if (direction == AxisDirection.right && index < category.applications.length - 1) {
      newIndex = index + 1;
    } else if (direction == AxisDirection.left && index > 0) {
      newIndex = index - 1;
    } else {
      return;
    }
    context.read<AppsService>().reorderApplication(category, index, newIndex);
  }
}

class _AppFeedRow extends StatelessWidget {
  static const double rowHeight = 182;
  static const double leadingWidth = 178;

  final App app;
  final List<TvProgram> programs;

  const _AppFeedRow({
    super.key,
    required this.app,
    required this.programs,
  });

  String _feedBadge() {
    if (programs.isEmpty) {
      return "Up Next";
    }
    final TvProgram first = programs.first;
    if (first.isStreamingCatalog) {
      return "Trending · Stremio";
    }
    if (first.kind == TvProgramKind.watchNext) {
      return "Watch Next";
    }
    final String key = (first.channelKey ?? "").toLowerCase();
    final String name = (first.channelName ?? "").toLowerCase();
    if (key == "continue_watching_channel" || name.contains("continue watching")) {
      return "Continue Watching";
    }
    if (key == "yt_158" || name.contains("recommended")) {
      return "Recommended";
    }
    return "Up Next";
  }

  @override
  Widget build(BuildContext context) => EnsureVisible(
    alignment: 0.25,
    child: SizedBox(
      height: rowHeight,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: leadingWidth,
            child: _LeadingAppTile(
              app: app,
              subtitle: _feedBadge(),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.hardEdge,
              padding: const EdgeInsets.only(left: 8, right: 28),
              itemCount: programs.length,
              itemBuilder: (context, index) => Padding(
                key: ValueKey("${programs[index].sourceId}#${programs[index].id}"),
                padding: const EdgeInsets.only(right: 14),
                child: _ProgramCard(program: programs[index]),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _LeadingAppTile extends StatefulWidget {
  final App app;
  final String subtitle;

  const _LeadingAppTile({required this.app, required this.subtitle});

  @override
  State<_LeadingAppTile> createState() => _LeadingAppTileState();
}

class _LeadingAppTileState extends State<_LeadingAppTile> {
  bool _focused = false;
  late Future<Tuple2<AppImageType, ImageProvider>> _imageFuture;

  @override
  void initState() {
    super.initState();
    _imageFuture = _loadImage(context.read<AppsService>());
  }

  @override
  void didUpdateWidget(covariant _LeadingAppTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.app.packageName != widget.app.packageName) {
      _imageFuture = _loadImage(context.read<AppsService>());
    }
  }

  Future<Tuple2<AppImageType, ImageProvider>> _loadImage(AppsService service) async {
    Uint8List bytes = await service.getAppBanner(widget.app.packageName);
    AppImageType type = AppImageType.Banner;
    if (bytes.isEmpty) {
      type = AppImageType.Icon;
      bytes = await service.getAppIcon(widget.app.packageName);
    }
    return Tuple2(type, MemoryImage(bytes));
  }

  void _launch() => context.read<AppsService>().launchApp(widget.app);

  @override
  Widget build(BuildContext context) => Focus(
    onFocusChange: (focused) => setState(() => _focused = focused),
    onKeyEvent: (node, event) {
      if (event is KeyDownEvent && _activationKeys.contains(event.logicalKey)) {
        _launch();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: GestureDetector(
      onTap: _launch,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: AnimatedScale(
          scale: _focused ? 1.05 : 1.0,
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: const Color(0xFF141822),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _focused ? Colors.white : Colors.white.withOpacity(0.14),
                width: _focused ? 2.5 : 1,
              ),
              boxShadow: [
                if (_focused)
                  BoxShadow(
                    color: Colors.white.withOpacity(0.28),
                    blurRadius: 16,
                    spreadRadius: 1,
                  ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: FutureBuilder<Tuple2<AppImageType, ImageProvider>>(
                      future: _imageFuture,
                      builder: (context, snapshot) {
                        if (snapshot.hasData) {
                          final Tuple2<AppImageType, ImageProvider> data = snapshot.data!;
                          if (data.item1 == AppImageType.Banner) {
                            return Image(image: data.item2, fit: BoxFit.cover);
                          }
                          return Padding(
                            padding: const EdgeInsets.all(14),
                            child: Image(image: data.item2, fit: BoxFit.contain),
                          );
                        }
                        return Center(
                          child: Text(
                            widget.app.name,
                            maxLines: 2,
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white70),
                          ),
                        );
                      },
                    ),
                  ),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      color: const Color(0xFF0E1118),
                      alignment: Alignment.centerLeft,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.app.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withOpacity(0.55),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _ProgramCard extends StatefulWidget {
  static const double cardWidth = 224;
  static const double thumbnailHeight = 126;

  final TvProgram program;

  const _ProgramCard({required this.program});

  @override
  State<_ProgramCard> createState() => _ProgramCardState();
}

class _ProgramCardState extends State<_ProgramCard> {
  bool _focused = false;

  void _launch() => context.read<MarqueeService>().launch(widget.program);

  @override
  Widget build(BuildContext context) {
    final TvProgram program = widget.program;
    final String? subtitle = program.cardSubtitle;

    return Focus(
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) {
          Scrollable.ensureVisible(
            context,
            alignment: 0.15,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
          );
        }
      },
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && _activationKeys.contains(event.logicalKey)) {
          _launch();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: _launch,
        child: SizedBox(
          width: _ProgramCard.cardWidth,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedScale(
                  scale: _focused ? 1.04 : 1.0,
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    height: _ProgramCard.thumbnailHeight,
                    decoration: BoxDecoration(
                      color: const Color(0xFF181C26),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _focused ? Colors.white : Colors.white.withOpacity(0.10),
                        width: _focused ? 2.5 : 1,
                      ),
                      boxShadow: [
                        if (_focused)
                          BoxShadow(
                            color: Colors.white.withOpacity(0.28),
                            blurRadius: 16,
                            spreadRadius: 1,
                          ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (program.backdropUri != null)
                            Image(
                              image: TvArtworkImage.forUri(program.backdropUri!, maxWidth: 560),
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => const _ArtworkFallback(),
                            )
                          else
                            const _ArtworkFallback(),
                          if (program.logoUri != null) ...[
                            const Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 66,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Color(0x00000000), Color(0xCC000000)],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 10,
                              right: 36,
                              bottom: 8,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxHeight: 38),
                                child: Align(
                                  alignment: Alignment.bottomLeft,
                                  child: Image(
                                    image: TvArtworkImage.forUri(program.logoUri!, maxWidth: 360),
                                    fit: BoxFit.contain,
                                    alignment: Alignment.bottomLeft,
                                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                          if (program.hasResumeProgress) ...[
                            const Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 24,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [Color(0x00000000), Color(0x99000000)],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 3.5,
                              child: LinearProgressIndicator(
                                value: program.progress,
                                backgroundColor: Colors.white.withOpacity(0.28),
                                valueColor: const AlwaysStoppedAnimation(Colors.white),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  program.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: _focused ? Colors.white : Colors.white.withOpacity(0.9),
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.25,
                      fontWeight: FontWeight.w400,
                      color: Colors.white.withOpacity(_focused ? 0.78 : 0.56),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ArtworkFallback extends StatelessWidget {
  const _ArtworkFallback();

  @override
  Widget build(BuildContext context) => Container(
    color: const Color(0xFF181C26),
    alignment: Alignment.center,
    child: Icon(Icons.live_tv_rounded, size: 32, color: Colors.white.withOpacity(0.22)),
  );
}

class _LauncherSections extends StatelessWidget {
  final List<LauncherSection> sections;

  const _LauncherSections({required this.sections});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: sections.map((section) {
      final Key sectionKey = Key(section.id.toString());
      if (section is LauncherSpacer) {
        return SizedBox(key: sectionKey, height: section.height.toDouble());
      }

      final Category category = section as Category;
      final Widget categoryWidget = switch (category.type) {
        CategoryType.row => CategoryRow(
          key: sectionKey,
          category: category,
          applications: category.applications,
        ),
        CategoryType.grid => AppsGrid(
          key: sectionKey,
          category: category,
          applications: category.applications,
        ),
      };

      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: categoryWidget,
      );
    }).toList(),
  );
}
