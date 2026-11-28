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


import 'package:flauncher/custom_traversal_policy.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/launcher_state.dart';
import 'package:flauncher/providers/now_playing_service.dart';
import 'package:flauncher/providers/wallpaper_service.dart';
import 'package:flauncher/widgets/home/app_dock.dart';
import 'package:flauncher/widgets/home/apps_up_next_page.dart';
import 'package:flauncher/widgets/home/camera_card.dart';
import 'package:flauncher/widgets/home/glass_clock_card.dart';
import 'package:flauncher/widgets/home/hero_marquee.dart';
import 'package:flauncher/widgets/home/now_playing_card.dart';
import 'package:flauncher/widgets/home/search_modal.dart';
import 'package:flauncher/widgets/launcher_alternative_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';

import 'models/category.dart';

class FLauncher extends StatefulWidget {
  const FLauncher();

  @override
  State<FLauncher> createState() => _FLauncherState();
}

class _FLauncherState extends State<FLauncher> {
  static const Duration _pageTransitionDuration = Duration(milliseconds: 450);

  final FocusNode _marqueeFocusNode = FocusNode(debugLabel: "marquee");
  final FocusNode _searchFocusNode = FocusNode(debugLabel: "search");
  final FocusNode _settingsFocusNode = FocusNode(debugLabel: "settings");
  final FocusNode _cameraFocusNode = FocusNode(debugLabel: "camera");
  final ScrollController _page2ScrollController = ScrollController();
  bool _showingAllApps = false;
  bool _searchOpen = false;

  @override
  void dispose() {
    _marqueeFocusNode.dispose();
    _searchFocusNode.dispose();
    _settingsFocusNode.dispose();
    _cameraFocusNode.dispose();
    _page2ScrollController.dispose();
    super.dispose();
  }

  Future<void> _openSearch(BuildContext context) async {
    if (_searchOpen) {
      return;
    }
    _searchOpen = true;
    try {
      await showSearchModal(context);
    } finally {
      _searchOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (node, event) {
      if (event is KeyDownEvent &&
          (event.logicalKey == LogicalKeyboardKey.browserSearch ||
              event.logicalKey == LogicalKeyboardKey.find)) {
        _openSearch(context);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: FocusTraversalGroup(
      policy: RowByRowTraversalPolicy(),
      child: Stack(
        children: [
          Consumer<WallpaperService>(
            builder: (_, wallpaperService, __) => _wallpaper(context, wallpaperService)
          ),
          Consumer<LauncherState>(
            builder: (_, state, child) => Visibility(
              child: child!,
              replacement: const Center(
                child: AlternativeLauncherView()
              ),
              visible: state.launcherVisible
            ),
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Consumer<AppsService>(
                builder: (context, appsService, _) {
                  if (appsService.initialized) {
                    return _home(context, appsService);
                  }
                  else {
                    return _emptyState(context);
                  }
                }
              )
            )
          )
        ]
      )
    ),
  );

  /// Two stacked full-screen pages: the hero (marquee, clock, dock) and the regular
  /// launcher sections, which slide into view when one of their apps gets focus.
  Widget _home(BuildContext context, AppsService appsService) => LayoutBuilder(
    builder: (context, constraints) {
      final double height = constraints.maxHeight;
      final Category? dockCategory = appsService.dockCategory;
      final List<LauncherSection> sections = appsService.launcherSections
          .where((section) => section != dockCategory)
          .toList(growable: false);

      final Widget heroPage = RepaintBoundary(
        child: _heroPage(dockCategory, constraints.maxWidth),
      );
      final Widget sectionsPage = RepaintBoundary(
        child: _sectionsPage(sections),
      );

      return Stack(
        children: [
          const Positioned.fill(child: HeroBackdrop()),
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _showingAllApps ? 1 : 0,
                duration: _pageTransitionDuration,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xDC080A10), Color(0xF005070B)],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ClipRect(
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _showingAllApps ? 1 : 0),
              duration: _pageTransitionDuration,
              curve: Curves.easeInOutCubic,
              builder: (context, progress, _) {
                final bool paintPage2 = _showingAllApps || progress > 0;
                return Transform.translate(
                  offset: Offset(0, -height * progress),
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: height * 2,
                    maxHeight: height * 2,
                    child: Column(
                      children: [
                        SizedBox(height: height, child: heroPage),
                        SizedBox(
                          height: height,
                          child: TickerMode(
                            enabled: paintPage2,
                            child: Opacity(
                              opacity: paintPage2 ? 1.0 : 0.0,
                              child: sectionsPage,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    }
  );

  Widget _heroPage(Category? dockCategory, double width) => Stack(
    children: [
      Positioned(
        left: 48,
        top: 40,
        width: width * 0.44,
        child: HeroDetails(focusNode: _marqueeFocusNode),
      ),
      Positioned(
        top: 20,
        right: 28,
        child: Selector<NowPlayingService, bool>(
          selector: (_, nowPlaying) => nowPlaying.hasSession,
          builder: (context, hasNowPlaying, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              GlassClockCard(
                settingsFocusNode: _settingsFocusNode,
                searchFocusNode: _searchFocusNode,
                onSearch: () => _openSearch(context),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topRight,
                child: hasNowPlaying
                    ? const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: NowPlayingCard(),
                      )
                    : const SizedBox.shrink(),
              ),
              SizedBox(height: hasNowPlaying ? 10 : 12),
              CameraCard(
                focusNode: _cameraFocusNode,
                paused: _showingAllApps,
                compact: hasNowPlaying,
              ),
            ],
          ),
        ),
      ),
      Positioned(
        left: 28,
        right: 28,
        bottom: 22,
        child: AppDock(category: dockCategory),
      ),
    ],
  );

  Widget _sectionsPage(List<LauncherSection> sections) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      setState(() => _showingAllApps = focused);
      if (!focused && _page2ScrollController.hasClients && _page2ScrollController.offset > 0) {
        _page2ScrollController.animateTo(
          0,
          duration: _pageTransitionDuration,
          curve: Curves.easeOutCubic,
        );
      }
    },
    onKeyEvent: (node, event) {
      if (event is KeyDownEvent
          && (event.logicalKey == LogicalKeyboardKey.goBack || event.logicalKey == LogicalKeyboardKey.escape)) {
        (_marqueeFocusNode.context != null ? _marqueeFocusNode : _settingsFocusNode).requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: AppsUpNextPage(
      sections: sections,
      scrollController: _page2ScrollController,
    ),
  );

  Widget _wallpaper(BuildContext context, WallpaperService wallpaperService) {
    if (wallpaperService.wallpaper != null) {
      final physicalSize = MediaQuery.sizeOf(context);
      return Image(
        image: wallpaperService.wallpaper!,
        key: const Key("background"),
        fit: BoxFit.cover,
        height: physicalSize.height,
        width: physicalSize.width
      );
    }
    else {
      return Container(key: const Key("background"), decoration: BoxDecoration(gradient: wallpaperService.gradient.gradient));
    }
  }

  Widget _emptyState(BuildContext context) {
    AppLocalizations localizations = AppLocalizations.of(context)!;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(localizations.loading, style: Theme.of(context).textTheme.titleLarge),
        ],
      ),
    );
  }
}
