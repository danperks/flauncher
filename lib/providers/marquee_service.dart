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

import 'package:flauncher/flauncher_channel.dart';
import 'package:flauncher/models/tv_program.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/marquee_metadata_enricher.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/providers/streaming_catalogs_service.dart';
import 'package:flutter/widgets.dart';

class MarqueeService extends ChangeNotifier with WidgetsBindingObserver {
  static const Duration rotationInterval = Duration(seconds: 12);
  static const Duration _refreshInterval = Duration(minutes: 10);
  static const Duration _defaultColdStartNetworkDelay = Duration(milliseconds: 600);
  static const int _enrichLookahead = 6;

  final FLauncherChannel _fLauncherChannel;
  final SettingsService _settingsService;
  final AppsService _appsService;
  final StreamingCatalogsService _streamingCatalogsService;
  final MarqueeMetadataEnricher _metadataEnricher;
  final Duration _coldStartNetworkDelay;

  MarqueeCatalog _providerCatalog = MarqueeCatalog.empty;
  MarqueeCatalog _catalog = MarqueeCatalog.empty;
  Map<String, List<TvProgram>> _appFeeds = const {};
  List<TvProgram> _items = const [];
  bool _loaded = false;
  bool _hasPermission = true;
  bool _permissionRequested = false;
  bool _disposed = false;
  bool _deferExternalNetwork = true;
  int _currentIndex = 0;
  Timer? _rotationTimer;
  Timer? _refreshTimer;
  Timer? _networkDeferTimer;
  Future<void>? _pendingRefresh;
  Future<void>? _pendingCatalogRefresh;

  bool get loaded => _loaded;
  bool get hasPermission => _hasPermission;
  bool get enabled => _settingsService.marqueeEnabled;
  List<MarqueeSource> get sources => _catalog.sources;
  List<TvProgram> get items => enabled ? _items : const [];
  Map<String, List<TvProgram>> get appFeeds => _appFeeds;
  int get currentIndex => _currentIndex;
  TvProgram? get current => items.isEmpty ? null : items[_currentIndex % items.length];

  MarqueeService(
    this._fLauncherChannel,
    this._settingsService,
    this._appsService, [
    StreamingCatalogsService? streamingCatalogsService,
    MarqueeMetadataEnricher? metadataEnricher,
    Duration coldStartNetworkDelay = _defaultColdStartNetworkDelay,
  ])  : _streamingCatalogsService = streamingCatalogsService ?? StreamingCatalogsService(),
        _metadataEnricher = metadataEnricher ?? MarqueeMetadataEnricher(),
        _coldStartNetworkDelay = coldStartNetworkDelay,
        _deferExternalNetwork = coldStartNetworkDelay > Duration.zero {
    _settingsService.addListener(_applySettings);
    _appsService.addListener(_applySettings);
    WidgetsBinding.instance.addObserver(this);
    _refreshTimer = Timer.periodic(_refreshInterval, (_) => refresh());
    refresh();
  }

  @override
  void dispose() {
    _disposed = true;
    _settingsService.removeListener(_applySettings);
    _appsService.removeListener(_applySettings);
    WidgetsBinding.instance.removeObserver(this);
    _rotationTimer?.cancel();
    _refreshTimer?.cancel();
    _networkDeferTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refresh();
    }
  }

  Future<void> refresh() => _pendingRefresh ??= _refresh().whenComplete(() => _pendingRefresh = null);

  Future<void> _refresh() async {
    try {
      _hasPermission = await _fLauncherChannel.hasTvListingsPermission();
      if (!_hasPermission && !_permissionRequested) {
        _permissionRequested = true;
        await _fLauncherChannel.requestTvListingsPermission();
      }

      final results = await Future.wait([
        _fLauncherChannel.getTvChannels(),
        _fLauncherChannel.getTvPreviewPrograms(),
        _fLauncherChannel.getTvWatchNextPrograms(),
      ]);

      _providerCatalog = MarqueeCatalog.fromProviderRows(
        channels: results[0],
        previewPrograms: results[1],
        watchNextPrograms: results[2],
      );
    }
    catch (_) {
      _providerCatalog = MarqueeCatalog.empty;
    }

    _loaded = true;
    _applySettings();
  }

  void _applySettings() {
    final TvProgram? previous = current;
    final Set<String> installedPackages = _appsService.initialized
        ? _appsService.applications.where((app) => !app.hidden).map((app) => app.packageName).toSet()
        : const {};
    _catalog = _appsService.initialized
        ? _providerCatalog.restrictedTo(_appsService.applications.map((app) => app.packageName).toSet())
        : MarqueeCatalog.empty;
    _items = _catalog
        .programsForMarquee(
          disabledSourceIds: _settingsService.marqueeDisabledSources,
          enabledSourceIds: _settingsService.marqueeEnabledSources,
        )
        .map(_metadataEnricher.applyCached)
        .toList(growable: false);

    _rebuildAppFeeds(installedPackages);

    final int previousIndex = previous == null
        ? -1
        : _items.indexWhere((item) => item.sourceId == previous.sourceId && item.id == previous.id);
    _currentIndex = previousIndex == -1 ? 0 : previousIndex;

    _restartRotation();
    notifyListeners();

    if (_deferExternalNetwork) {
      if (_appsService.initialized || _items.isNotEmpty) {
        _networkDeferTimer ??= Timer(_coldStartNetworkDelay, _onColdStartDelayElapsed);
      }
    } else {
      _scheduleExternalNetworkWork(installedPackages);
    }
  }

  void _onColdStartDelayElapsed() {
    _networkDeferTimer = null;
    _deferExternalNetwork = false;
    if (_disposed) {
      return;
    }
    final Set<String> installedPackages = _appsService.initialized
        ? _appsService.applications.where((app) => !app.hidden).map((app) => app.packageName).toSet()
        : const {};
    _scheduleExternalNetworkWork(installedPackages);
  }

  void _scheduleExternalNetworkWork(Set<String> installedPackages) {
    if (_appsService.initialized &&
        _streamingCatalogsService.needsRefresh(
          installedPackages,
          excludePackages: _catalog.programsByPackage.keys.toSet(),
        )) {
      unawaited(_refreshStreamingCatalogs(installedPackages));
    }
    unawaited(_enrichUpcomingItems());
  }

  Future<void> _enrichUpcomingItems() async {
    if (_disposed || _items.isEmpty) {
      return;
    }
    final int count = _items.length < _enrichLookahead ? _items.length : _enrichLookahead;
    final List<TvProgram> targets = [];
    for (int offset = 0; offset < count; offset++) {
      final TvProgram item = _items[(_currentIndex + offset) % _items.length];
      if (_metadataEnricher.shouldEnrich(item) && !_metadataEnricher.isCached(item)) {
        targets.add(item);
      }
    }
    if (targets.isEmpty) {
      return;
    }

    await Future.wait(targets.map((target) async {
      final TvProgram enriched = await _metadataEnricher.enrich(target);
      if (_disposed || enriched.logoUri == target.logoUri) {
        return;
      }
      bool changed = false;
      final List<TvProgram> updated = _items.map((item) {
        if (item.sourceId == target.sourceId && item.id == target.id && item.logoUri == null) {
          changed = true;
          return enriched;
        }
        return item;
      }).toList(growable: false);
      if (changed) {
        _items = updated;
        notifyListeners();
      }
    }));
  }

  void _rebuildAppFeeds(Set<String> installedPackages) {
    final Map<String, List<TvProgram>> providerFeeds = _catalog.programsByPackage;
    final Map<String, List<TvProgram>> catalogFeeds = installedPackages.isEmpty
        ? const {}
        : _streamingCatalogsService.cachedFeedsFor(
            installedPackages,
            excludePackages: providerFeeds.keys.toSet(),
          );
    _appFeeds = Map.unmodifiable({
      ...providerFeeds,
      ...catalogFeeds,
    });
  }

  Future<void> _refreshStreamingCatalogs(Set<String> installedPackages) {
    return _pendingCatalogRefresh ??= () async {
      try {
        await _streamingCatalogsService.fetchForPackages(
          installedPackages,
          excludePackages: _catalog.programsByPackage.keys.toSet(),
        );
        if (_disposed) {
          return;
        }
        final Set<String> currentInstalled = _appsService.initialized
            ? _appsService.applications.where((app) => !app.hidden).map((app) => app.packageName).toSet()
            : const {};
        _rebuildAppFeeds(currentInstalled);
        notifyListeners();
      } catch (_) {
        // Streaming catalog fetches are best-effort and never block the launcher.
      }
    }().whenComplete(() => _pendingCatalogRefresh = null);
  }

  void next() => _moveBy(1);

  void previous() => _moveBy(-1);

  void _moveBy(int delta) {
    if (items.length < 2) {
      return;
    }
    _currentIndex = (_currentIndex + delta) % items.length;
    _restartRotation();
    notifyListeners();
    unawaited(_enrichUpcomingItems());
  }

  void _restartRotation() {
    _rotationTimer?.cancel();
    if (items.length > 1) {
      _rotationTimer = Timer.periodic(rotationInterval, (_) {
        _currentIndex = (_currentIndex + 1) % items.length;
        notifyListeners();
        unawaited(_enrichUpcomingItems());
      });
    }
  }

  Future<void> requestPermission() async {
    await _fLauncherChannel.requestTvListingsPermission();
  }

  Future<void> launch(TvProgram program) =>
      _fLauncherChannel.launchIntentUri(program.intentUri, program.launchPackageName ?? program.packageName);
}
