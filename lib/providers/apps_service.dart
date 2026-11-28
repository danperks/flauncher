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
import 'dart:collection';
import 'package:collection/collection.dart' as collection;

import 'package:drift/drift.dart';
import 'package:flauncher/database.dart';
import 'package:flauncher/flauncher_channel.dart';
import 'package:flutter/foundation.dart' hide Category;
import 'package:tuple/tuple.dart';

import '../models/app.dart';
import '../models/category.dart';

class AppsService extends ChangeNotifier
{
  static const String dockCategoryName = "Favorites";
  static const List<String> defaultDockPackages = [
    "com.stremio.one",
    "com.google.android.youtube.tv",
    "com.netflix.ninja",
    "bbc.iplayer.android",
    "air.ITVMobilePlayer",
    "com.disney.disneyplus",
    "com.amazon.amazonvideo.livingroom",
    "com.spotify.tv.android",
  ];

  final FLauncherChannel _fLauncherChannel;
  final FLauncherDatabase _database;

  bool _initialized = false;
  bool _disposed = false;

  List<LauncherSection> _launcherSections = List.empty(growable: true);
  Map<String, App> _applications = Map();
  Map<int, Category> _categoriesById = Map();
  final Map<String, Future<Uint8List>> _bannerCache = {};
  final Map<String, Future<Uint8List>> _iconCache = {};

  bool get initialized => _initialized;

  List<App> get applications => UnmodifiableListView(_applications.values.sortedBy((application) => application.name));

  List<LauncherSection> get launcherSections => List.unmodifiable(_launcherSections);
  List<Category> get categories => _categoriesById.values
      .map((category) => category.unmodifiable())
      .toList(growable: false);

  /// The category shown in the home dock: "Favorites" when present, otherwise the first category.
  Category? get dockCategory {
    final Iterable<Category> sectionCategories = _launcherSections.whereType<Category>();
    return sectionCategories.firstWhereOrNull((category) => category.name == dockCategoryName)
        ?? sectionCategories.firstOrNull;
  }

  AppsService(this._fLauncherChannel, this._database) {
    _init();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _init() async {
    final results = await Future.wait([
      _database.getApplications(),
      _database.getAppsCategories(),
      _database.getCategories(),
      _database.getLauncherSpacers(),
    ]);
    if (_disposed) {
      return;
    }

    final List<App> appsFromDatabase = results[0] as List<App>;
    final List<AppCategory> appsCategories = results[1] as List<AppCategory>;
    final List<Category> categories = results[2] as List<Category>;
    final List<LauncherSpacer> spacers = results[3] as List<LauncherSpacer>;

    if (!_database.wasCreated && appsFromDatabase.isNotEmpty) {
      _applyDatabaseState(
        appsFromDatabase: appsFromDatabase,
        appsCategories: appsCategories,
        categories: categories,
        spacers: spacers,
      );
      _registerAppsChangedListener();
      _initialized = true;
      notifyListeners();
      unawaited(_reconcileSystemApps());
      return;
    }

    await _reconcileSystemApps(forceApply: true, notifyIfChanged: false);
    if (_disposed) {
      return;
    }
    if (_database.wasCreated) {
      await _initDefaultCategories();
    }
    if (_disposed) {
      return;
    }
    _registerAppsChangedListener();
    _initialized = true;
    notifyListeners();
  }

  void _registerAppsChangedListener() {
    _fLauncherChannel.addAppsChangedListener((event) async {
      if (_disposed) {
        return;
      }
      switch (event["action"]) {
        case "PACKAGE_ADDED":
        case "PACKAGE_CHANGED":
          Map<dynamic, dynamic> applicationInfo = event['activityInfo'];
          await _database.persistApps([_buildAppCompanion(applicationInfo)]);

          App application = App.fromSystem(applicationInfo);
          _evictAppImageCache(application.packageName);
          _applications[application.packageName] = application;
          break;
        case "PACKAGES_AVAILABLE":
          List<dynamic> applicationsInfo = event["activitiesInfo"];
          await _database.persistApps((applicationsInfo).map(_buildAppCompanion));

          for (Map<dynamic, dynamic> applicationInfo in applicationsInfo) {
            App application = App.fromSystem(applicationInfo);
            _evictAppImageCache(application.packageName);
            _applications[application.packageName] = application;
          }
          break;
        case "PACKAGE_REMOVED":
          String packageName = event['packageName'];
          await _database.deleteApps([packageName]);
          _evictAppImageCache(packageName);

          App? application = _applications.remove(packageName);

          if (application != null) {
            for (int categoryId in application.categoryOrders.keys) {
              if (_categoriesById.containsKey(categoryId)) {
                Category category = _categoriesById[categoryId]!;
                category.applications.remove(application);
              }
            }
          }
          break;
      }

      if (!_disposed) {
        notifyListeners();
      }
    });
  }

  void _evictAppImageCache(String packageName) {
    _bannerCache.remove(packageName);
    _iconCache.remove(packageName);
  }

  AppsCompanion _buildAppCompanion(dynamic data) {
    String? version = data["version"];
    if (version == null) {
      version = "";
    }

    return AppsCompanion(
        packageName: Value(data["packageName"]),
        name: Value(data["name"]),
        version: Value(version),
        hidden: const Value.absent()
      );
  }

  Future<void> _initDefaultCategories() {
    final tvApplications = _applications.values.where((application) => application.sideloaded == false);
    final nonTvApplications = _applications.values.where((application) => application.sideloaded == true);

    return _database.transaction(() async {
      if (tvApplications.isNotEmpty) {
        int categoryId = await addCategory("TV Applications",
            type: CategoryType.grid, shouldNotifyListeners: false
        );

        Category tvAppsCategory = _categoriesById[categoryId]!;
        for (final app in tvApplications) {
          await addToCategory(app, tvAppsCategory, shouldNotifyListeners: false);
        }
      }
      if (nonTvApplications.isNotEmpty) {
        int categoryId = await addCategory("Non-TV Applications",
          shouldNotifyListeners: false,
        );
        Category nonTvAppsCategory = _categoriesById[categoryId]!;
        for (final app in nonTvApplications) {
          await addToCategory(app, nonTvAppsCategory, shouldNotifyListeners: false);
        }
      }

      final dockApplications = defaultDockPackages
          .map((packageName) => _applications[packageName])
          .whereType<App>();
      if (dockApplications.isNotEmpty) {
        int categoryId = await addCategory(dockCategoryName, shouldNotifyListeners: false);
        Category dockCategory = _categoriesById[categoryId]!;
        for (final app in dockApplications) {
          await addToCategory(app, dockCategory, shouldNotifyListeners: false);
        }
      }
    });
  }

  void _applyDatabaseState({
    required List<App> appsFromDatabase,
    required List<AppCategory> appsCategories,
    required List<Category> categories,
    required List<LauncherSpacer> spacers,
    Map<String, Map>? systemAppsByPackage,
  }) {
    _categoriesById = Map.fromEntries(categories.map((category) => MapEntry(category.id, category)));
    _applications = Map.fromEntries(appsFromDatabase.map((application) => MapEntry(application.packageName, application)));

    _launcherSections.clear();
    _launcherSections.addAll(categories);
    _launcherSections.addAll(spacers);
    _launcherSections.sort((ls0, ls1) => ls0.order.compareTo(ls1.order));

    for (App application in _applications.values) {
      Map? applicationFromSystem = systemAppsByPackage?[application.packageName];

      if (applicationFromSystem != null) {
        if (applicationFromSystem.containsKey('action')) {
          application.action = applicationFromSystem['action'];
        }
        if (applicationFromSystem.containsKey('sideloaded')) {
          application.sideloaded = applicationFromSystem['sideloaded'];
        }
      }

      if (appsCategories.isNotEmpty && !application.hidden) {
        Iterable<AppCategory> currentApplicationCategories = appsCategories
            .where((appCategory) => appCategory.appPackageName == application.packageName);

        for (AppCategory appCategory in currentApplicationCategories) {
          if (_categoriesById.containsKey(appCategory.categoryId)) {
            Category category = _categoriesById[appCategory.categoryId]!;
            application.categoryOrders[category.id] = appCategory.order;
            category.applications.add(application);
          }
        }
      }
    }

    for (Category category in _categoriesById.values) {
      sortCategory(category);
    }
  }

  Future<void> _reconcileSystemApps({
    bool forceApply = false,
    bool notifyIfChanged = true,
  }) async {
    final List<Map<dynamic, dynamic>> appsFromSystem = await _fLauncherChannel.getApplications();
    if (_disposed) {
      return;
    }

    final Map<String, Tuple2<Map, AppsCompanion>> appsFromSystemByPackageName = Map.fromEntries(
      appsFromSystem.map(
        (appFromSystem) => MapEntry(
          appFromSystem['packageName'] as String,
          Tuple2(appFromSystem, _buildAppCompanion(appFromSystem)),
        ),
      ),
    );

    final List<App> appsFromDatabase = await _database.getApplications();
    if (_disposed) {
      return;
    }
    final Map<String, App> appsFromDbByPackage = {
      for (final App app in appsFromDatabase) app.packageName: app,
    };

    final Iterable<App> appsRemovedFromSystem = appsFromDatabase
        .where((app) => !appsFromSystemByPackageName.containsKey(app.packageName));

    final List<String> uninstalledApplications = [];
    for (App app in appsRemovedFromSystem) {
      String packageName = app.packageName;
      bool appExists = await _fLauncherChannel.applicationExists(packageName);
      if (_disposed) {
        return;
      }
      if (!appExists) {
        uninstalledApplications.add(packageName);
      }
    }

    final List<AppsCompanion> appsToPersist = [];
    final List<String> updatedPackages = [];
    for (final entry in appsFromSystemByPackageName.entries) {
      final App? existing = appsFromDbByPackage[entry.key];
      final AppsCompanion companion = entry.value.item2;
      if (existing == null ||
          existing.name != companion.name.value ||
          existing.version != companion.version.value) {
        appsToPersist.add(companion);
        if (existing != null) {
          updatedPackages.add(entry.key);
        }
      }
    }

    final bool dbChanged = appsToPersist.isNotEmpty || uninstalledApplications.isNotEmpty;
    if (dbChanged) {
      await _database.transaction(() async {
        if (appsToPersist.isNotEmpty) {
          await _database.persistApps(appsToPersist);
        }
        if (uninstalledApplications.isNotEmpty) {
          await _database.deleteApps(uninstalledApplications);
        }
      });
      for (final pkg in updatedPackages) {
        _evictAppImageCache(pkg);
      }
      for (final pkg in uninstalledApplications) {
        _evictAppImageCache(pkg);
      }
    }

    final Map<String, Map> systemAppsByPackage = {
      for (final entry in appsFromSystemByPackageName.entries) entry.key: entry.value.item1,
    };

    if (dbChanged || forceApply) {
      final results = await Future.wait([
        _database.getApplications(),
        _database.getAppsCategories(),
        _database.getCategories(),
        _database.getLauncherSpacers(),
      ]);
      if (_disposed) {
        return;
      }
      _applyDatabaseState(
        appsFromDatabase: results[0] as List<App>,
        appsCategories: results[1] as List<AppCategory>,
        categories: results[2] as List<Category>,
        spacers: results[3] as List<LauncherSpacer>,
        systemAppsByPackage: systemAppsByPackage,
      );
      if (notifyIfChanged && !_disposed) {
        notifyListeners();
      }
    } else {
      for (final App application in _applications.values) {
        final Map? applicationFromSystem = systemAppsByPackage[application.packageName];
        if (applicationFromSystem != null) {
          if (applicationFromSystem.containsKey('action')) {
            application.action = applicationFromSystem['action'];
          }
          if (applicationFromSystem.containsKey('sideloaded')) {
            application.sideloaded = applicationFromSystem['sideloaded'];
          }
        }
      }
    }
  }

  void sortCategory(Category category) {
    if (category.sort == CategorySort.alphabetical) {
      category.applications.sortBy(
              (application) => application.name);
    }
    else {
      category.applications.sortBy<num>(
              (application) => application.categoryOrders[category.id]!);
    }
  }

  Future<Uint8List> getAppBanner(String packageName) {
    return _bannerCache.putIfAbsent(
      packageName,
      () => _fLauncherChannel.getApplicationBanner(packageName).onError((error, stackTrace) {
        _bannerCache.remove(packageName);
        Error.throwWithStackTrace(error!, stackTrace);
      }),
    );
  }

  Future<Uint8List> getAppIcon(String packageName) {
    return _iconCache.putIfAbsent(
      packageName,
      () => _fLauncherChannel.getApplicationIcon(packageName).onError((error, stackTrace) {
        _iconCache.remove(packageName);
        Error.throwWithStackTrace(error!, stackTrace);
      }),
    );
  }

  Future<void> launchApp(App app) {
    Future<void> future;
    if (app.action == null) {
      future = _fLauncherChannel.launchApp(app.packageName);
    }
    else {
      future = _fLauncherChannel.launchActivityFromAction(app.action!);
    }

    return future;
  }

  Future<void> openAppInfo(App app) => _fLauncherChannel.openAppInfo(app.packageName);

  Future<void> uninstallApp(App app) => _fLauncherChannel.uninstallApp(app.packageName);

  Future<void> openSettings() => _fLauncherChannel.openSettings();

  Future<bool> isDefaultLauncher() => _fLauncherChannel.isDefaultLauncher();

  Future<void> startAmbientMode() => _fLauncherChannel.startAmbientMode();

  Future<void> addToCategory(App app, Category category, {bool shouldNotifyListeners = true}) async {
    int index = await _database.nextAppCategoryOrder(category.id) ?? 0;
    await _database.insertAppsCategories([
      AppsCategoriesCompanion.insert(
        categoryId: category.id,
        appPackageName: app.packageName,
        order: index,
      )
    ]);

    if (_categoriesById.containsKey(category.id)) {
      Category categoryFound = _categoriesById[category.id]!;
      app.categoryOrders[categoryFound.id] = index;
      categoryFound.applications.add(app);

      if (shouldNotifyListeners) {
        sortCategory(categoryFound);
        notifyListeners();
      }
    }
  }

  Future<void> removeFromCategory(App application, Category category) async {
    await _database.deleteAppCategory(category.id, application.packageName);
    if (_categoriesById.containsKey(category.id)) {
      Category categoryFound = _categoriesById[category.id]!;
      application.categoryOrders.remove(categoryFound.id);
      categoryFound.applications.remove(application);

      notifyListeners();
    }
  }

  Future<void> saveApplicationOrderInCategory(Category category) async {
    if (!_categoriesById.containsKey(category.id)) {
      return;
    }
    
    Category categoryFound = _categoriesById[category.id]!;
    List<App> applications = categoryFound.applications;
    List<AppsCategoriesCompanion> orderedAppCategories = [];

    for (int i = 0; i < applications.length; ++i) {
      orderedAppCategories.add(AppsCategoriesCompanion(
        categoryId: Value(categoryFound.id),
        appPackageName: Value(applications[i].packageName),
        order: Value(i),
      ));
    }
    await _database.replaceAppsCategories(orderedAppCategories);
    notifyListeners();
  }

  void reorderApplication(Category category, int oldIndex, int newIndex) {
    if (!_categoriesById.containsKey(category.id)) {
      return;
    }
    Category categoryFound = _categoriesById[category.id]!;
    List<App> applications = categoryFound.applications;
    App application = applications.removeAt(oldIndex);
    applications.insert(newIndex, application);

    notifyListeners();
  }

  Future<int> addCategory(String categoryName, {
    CategorySort sort = Category.Sort,
    CategoryType type = Category.Type,
    int columnsCount = Category.ColumnsCount,
    int rowHeight = Category.RowHeight,
    bool shouldNotifyListeners = true
  }) async {
    List<CategoriesCompanion> orderedCategories = [];
    int categoryOrder = 1, newCategoryId = -1;
    for (Category category in _categoriesById.values) {
      orderedCategories.add(CategoriesCompanion(id: Value(category.id), order: Value(categoryOrder++)));
    }

    try {
      newCategoryId = await _database.transaction(() async {
        int newCategoryId = await _database.insertCategory(CategoriesCompanion.insert(name: categoryName, order: 0));
        await _database.updateCategories(orderedCategories);

        return newCategoryId;
      });

      Map<int, Category> newCategories = Map();
      Category newCategory = Category(
          id: newCategoryId,
          name: categoryName,
          sort: sort,
          type: type,
          columnsCount: columnsCount,
          rowHeight: rowHeight,
          order: 0
      );
      newCategories[newCategoryId] = newCategory;

      categoryOrder = 1;
      for (Category category in _categoriesById.values) {
        newCategories[category.id] = category;
        category.order = categoryOrder++;
      }

      _categoriesById = newCategories;
      _launcherSections.add(newCategory);

      if (shouldNotifyListeners) {
        notifyListeners();
      }

    }
    catch (ex) { }

    return newCategoryId;
  }

  Future<void> updateCategory(
    int categoryId,
    String name,
    CategorySort sort,
    CategoryType type,
    int columnsCount,
    int rowHeight, {
    bool shouldNotifyListeners = true
    }) async
  {
    Category? category = _categoriesById[categoryId];
    assert(category != null);

    await _database.updateCategory(categoryId, CategoriesCompanion(
      name: Value(name),
      sort: Value(sort),
      type: Value(type),
      columnsCount: Value(columnsCount),
      rowHeight: Value(rowHeight)
    ));

    CategorySort oldSort = category!.sort;

    category.name = name;
    category.sort = sort;
    category.type = type;
    category.columnsCount = columnsCount;
    category.rowHeight = rowHeight;

    if (oldSort != sort) {
      sortCategory(category);
    }

    if (shouldNotifyListeners) {
      notifyListeners();
    }
  }

  Future<void> addSpacer(int height) async
  {
    int order = launcherSections.length;
    int spacerId = await _database.insertSpacer(
        LauncherSpacersCompanion.insert(height: height, order: order)
    );

    _launcherSections.add(LauncherSpacer(
      id: spacerId,
      height: height,
      order: order
    ));

    notifyListeners();
  }

  Future<void> updateSpacerHeight(LauncherSpacer spacer, int height) async
  {
    await _database.updateSpacer(spacer.id, LauncherSpacersCompanion(
      height: Value(height)
    ));

    spacer.height = height;
    notifyListeners();
  }

  Future<void> renameCategory(Category category, String categoryName) async {
    await _database.updateCategory(category.id, CategoriesCompanion(name: Value(categoryName)));

    if (_categoriesById.containsKey(category.id)) {
      Category categoryFound = _categoriesById[category.id]!;
      categoryFound.name = categoryName;
      notifyListeners();
    }
  }

  Future<void> deleteSection(int index) async
  {
    assert(index < _launcherSections.length);

    LauncherSection section = _launcherSections[index];
    if (section is Category) {
      await _database.deleteCategory(section.id);
      _categoriesById.remove(section.id);
    }
    else {
      await _database.deleteSpacer(section.id);
    }
    
    _launcherSections.removeAt(index);

    notifyListeners();
  }

  Future<void> moveSection(int oldIndex, int newIndex) async {
    List<LauncherSection> newSectionsList = List.of(_launcherSections);
    LauncherSection sectionToMove = newSectionsList.removeAt(oldIndex);
    newSectionsList.insert(newIndex, sectionToMove);

    List<CategoriesCompanion> orderedCategories = [];
    List<LauncherSpacersCompanion> orderedSpacers = [];
    for (int i = 0; i < newSectionsList.length; ++i) {
      LauncherSection section = newSectionsList[i];

      if (section is Category) {
        orderedCategories.add(CategoriesCompanion(id: Value(section.id), order: Value(i)));
      }
      else {
        orderedSpacers.add(LauncherSpacersCompanion(id: Value(section.id), order: Value(i)));
      }
    }

    await Future.wait([
      _database.updateCategories(orderedCategories),
      _database.updateSpacers(orderedSpacers)
    ]);

    _launcherSections = newSectionsList;
    notifyListeners();
  }

  Future<void> hideApplication(App application) async {
    await _database.updateApp(application.packageName, const AppsCompanion(hidden: Value(true)));

    if (_applications.containsKey(application.packageName)) {
      App applicationFound = _applications[application.packageName]!;
      applicationFound.hidden = true;

      for (int categoryId in applicationFound.categoryOrders.keys) {
        if (_categoriesById.containsKey(categoryId)) {
          Category category = _categoriesById[categoryId]!;
          category.applications.removeWhere((application0) => application0.packageName == application.packageName);
        }
      }

      notifyListeners();
    }
  }

  Future<void> showApplication(App application) async {
    await _database.updateApp(application.packageName, const AppsCompanion(hidden: Value(false)));

    if (_applications.containsKey(application.packageName)) {
      App applicationFound = _applications[application.packageName]!;
      applicationFound.hidden = false;

      for (int categoryId in application.categoryOrders.keys) {
        if (_categoriesById.containsKey(categoryId)) {
          Category category = _categoriesById[categoryId]!;
          category.applications.add(application);
          sortCategory(category);
        }
      }

      notifyListeners();
    }
  }

  Future<void> setCategoryType(Category category, CategoryType type, {bool shouldNotifyListeners = true}) async {
    await _database.updateCategory(category.id, CategoriesCompanion(type: Value(type)));

    if (_categoriesById.containsKey(category.id)) {
      Category categoryFound = _categoriesById[category.id]!;
      categoryFound.type = type;

      if (shouldNotifyListeners) {
        notifyListeners();
      }
    }
  }

  Future<void> setCategorySort(Category category, CategorySort sort) async {
    await _database.updateCategory(category.id, CategoriesCompanion(sort: Value(sort)));
    if (_categoriesById.containsKey(category.id)) {
      Category categoryFound = _categoriesById[category.id]!;
      categoryFound.sort = sort;
      sortCategory(categoryFound);

      notifyListeners();
    }

  }

  Future<void> setCategoryColumnsCount(Category category, int columnsCount) async {
    await _database.updateCategory(category.id, CategoriesCompanion(columnsCount: Value(columnsCount)));

    if (_categoriesById.containsKey(category.id)) {
      Category categoryFound = _categoriesById[category.id]!;
      categoryFound.columnsCount = columnsCount;

      notifyListeners();
    }
  }

  Future<void> setCategoryRowHeight(Category category, int rowHeight) async {
    await _database.updateCategory(category.id, CategoriesCompanion(rowHeight: Value(rowHeight)));

    if (_categoriesById.containsKey(category.id)) {
      Category categoryFound = _categoriesById[category.id]!;
      categoryFound.rowHeight = rowHeight;
      notifyListeners();
    }
  }
}
