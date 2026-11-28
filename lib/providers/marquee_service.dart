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
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/providers/streaming_catalogs_service.dart';
import 'package:flutter/widgets.dart';

class MarqueeService extends ChangeNotifier with WidgetsBindingObserver {
  static const Duration rotationInterval = Duration(seconds: 12);
  static const Duration _refreshInterval = Duration(minutes: 10);

  final FLauncherChannel _fLauncherChannel;
  final SettingsService _settingsService;
  final AppsService _appsService;
  final StreamingCatalogsService _streamingCatalogsService;

  MarqueeCatalog _providerCatalog = MarqueeCatalog.empty;
  MarqueeCatalog _catalog = MarqueeCatalog.empty;
  Map<String, List<TvProgram>> _appFeeds = const {};
  List<TvProgram> _items = const [];
  bool _loaded = false;
  bool _hasPermission = true;
  bool _permissionRequested = false;
  bool _disposed = false;
  int _currentIndex = 0;
  Timer? _rotationTimer;
  Timer? _refreshTimer;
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
  ]) : _streamingCatalogsService = streamingCatalogsService ?? StreamingCatalogsService() {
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
    _items = _catalog.programsForMarquee(
      disabledSourceIds: _settingsService.marqueeDisabledSources,
      enabledSourceIds: _settingsService.marqueeEnabledSources,
    );

    _rebuildAppFeeds(installedPackages);

    if (_appsService.initialized &&
        _streamingCatalogsService.needsRefresh(
          installedPackages,
          excludePackages: _catalog.programsByPackage.keys.toSet(),
        )) {
      unawaited(_refreshStreamingCatalogs(installedPackages));
    }

    final int previousIndex = previous == null
        ? -1
        : _items.indexWhere((item) => item.sourceId == previous.sourceId && item.id == previous.id);
    _currentIndex = previousIndex == -1 ? 0 : previousIndex;

    _restartRotation();
    notifyListeners();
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
  }

  void _restartRotation() {
    _rotationTimer?.cancel();
    if (items.length > 1) {
      _rotationTimer = Timer.periodic(rotationInterval, (_) {
        _currentIndex = (_currentIndex + 1) % items.length;
        notifyListeners();
      });
    }
  }

  Future<void> requestPermission() async {
    await _fLauncherChannel.requestTvListingsPermission();
  }

  Future<void> launch(TvProgram program) =>
      _fLauncherChannel.launchIntentUri(program.intentUri, program.launchPackageName ?? program.packageName);
}
