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

import 'dart:math';

import 'package:flauncher/custom_traversal_policy.dart';
import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/models/now_playing_session.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/launcher_state.dart';
import 'package:flauncher/providers/marquee_service.dart';
import 'package:flauncher/providers/now_playing_service.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/providers/wallpaper_service.dart';
import 'package:flauncher/widgets/home/apps_up_next_page.dart';
import 'package:flauncher/widgets/home/camera_card.dart';
import 'package:flauncher/widgets/home/continue_watching_card.dart';
import 'package:flauncher/widgets/home/discovery_card.dart';
import 'package:flauncher/widgets/home/glass_clock_card.dart';
import 'package:flauncher/widgets/home/hero_marquee.dart';
import 'package:flauncher/widgets/home/hero_search_bar.dart';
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

  final FocusNode _searchFocusNode = FocusNode(debugLabel: "search");
  final FocusNode _voiceSearchFocusNode = FocusNode(debugLabel: "voice-search");
  final FocusNode _settingsFocusNode = FocusNode(debugLabel: "settings");
  final FocusNode _continueWatchingFocusNode = FocusNode(debugLabel: "continue-watching");
  final FocusNode _cameraFocusNode = FocusNode(debugLabel: "camera");
  final ScrollController _page2ScrollController = ScrollController();
  bool _showingAllApps = false;
  bool _searchOpen = false;
  bool _listeningVoice = false;

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _voiceSearchFocusNode.dispose();
    _settingsFocusNode.dispose();
    _continueWatchingFocusNode.dispose();
    _cameraFocusNode.dispose();
    _page2ScrollController.dispose();
    super.dispose();
  }

  FLauncherChannel _resolveChannel(BuildContext context) {
    try {
      return Provider.of<FLauncherChannel>(context, listen: false);
    } catch (_) {
      return FLauncherChannel();
    }
  }

  Future<void> _openSearch(BuildContext context, {String? initialQuery}) async {
    if (_searchOpen) {
      return;
    }
    _searchOpen = true;
    try {
      await showSearchModal(context, initialQuery: initialQuery);
    } finally {
      _searchOpen = false;
    }
  }

  Future<void> _startVoiceSearch(BuildContext context) async {
    if (_searchOpen || _listeningVoice) {
      return;
    }
    setState(() => _listeningVoice = true);
    String? spoken;
    try {
      spoken = await _resolveChannel(context).startVoiceSearch();
    } catch (_) {
      spoken = null;
    } finally {
      if (mounted) {
        setState(() => _listeningVoice = false);
      }
    }
    if (mounted && spoken != null && spoken.trim().isNotEmpty) {
      await _openSearch(context, initialQuery: spoken.trim());
    }
  }

  bool _focusContinueWatching() {
    if (_continueWatchingFocusNode.context != null && _continueWatchingFocusNode.canRequestFocus) {
      _continueWatchingFocusNode.requestFocus();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) {
        return;
      }
      final LauncherState launcherState = context.read<LauncherState>();
      if (launcherState.launcherVisible && _showingAllApps) {
        _searchFocusNode.requestFocus();
        return;
      }
      launcherState.handleBackNavigation(context);
    },
    child: Focus(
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
              builder: (_, wallpaperService, __) => _wallpaper(context, wallpaperService),
            ),
            Consumer<LauncherState>(
              builder: (_, state, child) => Visibility(
                child: child!,
                replacement: const Center(
                  child: AlternativeLauncherView(),
                ),
                visible: state.launcherVisible,
              ),
              child: Scaffold(
                backgroundColor: Colors.transparent,
                body: Consumer<AppsService>(
                  builder: (context, appsService, _) {
                    if (appsService.initialized) {
                      return _home(context, appsService);
                    } else {
                      return _emptyState(context);
                    }
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  /// Two vertically stacked pages: Page 1 (Search-first + Widgets Bento row) occupies
  /// `heroHeight = height - peekHeight`, leaving the top `peekHeight` (~90dp) of Page 2's
  /// Apps shelf visibly peeking at the bottom edge until focus moves down.
  Widget _home(BuildContext context, AppsService appsService) => LayoutBuilder(
    builder: (context, constraints) {
      final double height = constraints.maxHeight;
      final double peekHeight = min(90.0, height * 0.18);
      final double heroHeight = height - peekHeight;
      final Category? dockCategory = appsService.dockCategory;
      final List<LauncherSection> sections = appsService.launcherSections
          .where((section) => section != dockCategory)
          .toList(growable: false);

      final Widget heroPage = _heroPage(context);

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
                final bool peekingOnly = !_showingAllApps && progress == 0;
                return Transform.translate(
                  offset: Offset(0, -heroHeight * progress),
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minHeight: heroHeight + height,
                    maxHeight: heroHeight + height,
                    child: Column(
                      children: [
                        SizedBox(
                          height: heroHeight,
                          child: RepaintBoundary(
                            child: Opacity(
                              opacity: progress < 1.0 ? 1.0 : 0.0,
                              child: heroPage,
                            ),
                          ),
                        ),
                        SizedBox(
                          height: height,
                          child: RepaintBoundary(
                            child: _sectionsPage(
                              dockCategory,
                              sections,
                              peekingOnly: peekingOnly,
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
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 24,
            child: IgnorePointer(
              child: AnimatedOpacity(
                opacity: _showingAllApps ? 0.0 : 1.0,
                duration: _pageTransitionDuration,
                child: const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x0005070B), Color(0xCC05070B)],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _heroPage(BuildContext context) => Stack(
    children: [
      Positioned(
        top: 16,
        right: 28,
        child: GlassClockCard(
          settingsFocusNode: _settingsFocusNode,
        ),
      ),
      Positioned(
        top: 108,
        left: 0,
        right: 0,
        child: Center(
          child: HeroSearchBar(
            searchFocusNode: _searchFocusNode,
            voiceSearchFocusNode: _voiceSearchFocusNode,
            onSearch: () => _openSearch(context),
            onVoiceSearch: () => _startVoiceSearch(context),
            onArrowDown: _focusContinueWatching,
            listeningVoice: _listeningVoice,
          ),
        ),
      ),
      Positioned(
        left: 28,
        right: 28,
        bottom: 16,
        height: ContinueWatchingCard.cardHeight,
        child: _widgetsBentoRow(context),
      ),
    ],
  );

  Widget _widgetsBentoRow(BuildContext context) => Selector2<
        NowPlayingService,
        SettingsService,
        ({
          bool hasNowPlaying,
          String? nowPlayingTitle,
          String? nowPlayingArtist,
          String? nowPlayingAlbum,
          String? nowPlayingSubtitle,
          bool showCamera,
        })
      >(
        selector: (_, nowPlaying, settings) {
          final NowPlayingSession? session = nowPlaying.hasSession ? nowPlaying.session : null;
          return (
            hasNowPlaying: session != null,
            nowPlayingTitle: session?.title,
            nowPlayingArtist: session?.artist,
            nowPlayingAlbum: session?.album,
            nowPlayingSubtitle: session?.subtitle,
            showCamera: settings.showCameraWidget,
          );
        },
        builder: (context, layout, _) {
          final double gap = layout.hasNowPlaying ? 10 : 12;
          final int cwMaxItems = layout.hasNowPlaying ? 1 : 2;
          final MarqueeService marquee = context.watch<MarqueeService>();
          final Set<String> nowPlayingExcluded = layout.hasNowPlaying
              ? buildNowPlayingExclusionKeys(
                  title: layout.nowPlayingTitle,
                  artist: layout.nowPlayingArtist,
                  album: layout.nowPlayingAlbum,
                  subtitle: layout.nowPlayingSubtitle,
                )
              : const {};
          final List<TvProgram> cwPrograms = selectContinueWatchingPrograms(
            appFeeds: marquee.appFeeds,
            items: marquee.items,
            maxItems: cwMaxItems,
            excludedTitles: nowPlayingExcluded,
          );
          final Set<String> discoveryExcluded = {
            ...nowPlayingExcluded,
            for (final TvProgram p in cwPrograms) ...mediaTitleKeys(p.title),
          };

          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: layout.hasNowPlaying ? 1 : 2,
                child: ContinueWatchingCard(
                  primaryFocusNode: _continueWatchingFocusNode,
                  maxItems: cwMaxItems,
                  excludedTitles: nowPlayingExcluded,
                  onEmptyActivate: () => _openSearch(context),
                ),
              ),
              if (layout.hasNowPlaying) ...[
                SizedBox(width: gap),
                const NowPlayingCard(),
              ],
              if (layout.showCamera) ...[
                SizedBox(width: gap),
                CameraCard(
                  focusNode: _cameraFocusNode,
                  paused: _showingAllApps,
                  compact: layout.hasNowPlaying,
                ),
              ],
              SizedBox(width: gap),
              Expanded(
                flex: 1,
                child: DiscoveryCard(
                  excludedTitles: discoveryExcluded,
                  onEmptyActivate: () => _openSearch(context),
                ),
              ),
            ],
          );
        },
      );

  Widget _sectionsPage(
    Category? dockCategory,
    List<LauncherSection> sections, {
    required bool peekingOnly,
  }) => Focus(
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
      if (event is KeyDownEvent &&
          (event.logicalKey == LogicalKeyboardKey.goBack ||
              event.logicalKey == LogicalKeyboardKey.escape ||
              event.logicalKey == LogicalKeyboardKey.gameButtonB)) {
        _searchFocusNode.requestFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: AppsUpNextPage(
      dockCategory: dockCategory,
      peekingOnly: peekingOnly,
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
        width: physicalSize.width,
      );
    } else {
      return Container(
        key: const Key("background"),
        decoration: BoxDecoration(gradient: wallpaperService.gradient.gradient),
      );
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
