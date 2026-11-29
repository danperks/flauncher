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

import 'package:flauncher/actions.dart';
import 'package:flauncher/providers/apps_service.dart';
import 'package:flauncher/providers/launcher_state.dart';
import 'package:flauncher/providers/settings_service.dart';
import 'package:flauncher/widgets/settings/back_button_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FakeAppsService extends ChangeNotifier implements AppsService {
  bool defaultLauncher;
  int isDefaultLauncherCalls = 0;
  int startAmbientModeCalls = 0;

  _FakeAppsService({this.defaultLauncher = false});

  @override
  Future<bool> isDefaultLauncher() async {
    isDefaultLauncherCalls++;
    return defaultLauncher;
  }

  @override
  Future<void> startAmbientMode() async {
    startAmbientModeCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CountingLauncherState extends LauncherState {
  int handleBackNavigationCalls = 0;

  @override
  void handleBackNavigation(BuildContext context) {
    handleBackNavigationCalls++;
    super.handleBackNavigation(context);
  }
}

Future<({
  SettingsService settings,
  _FakeAppsService apps,
  _CountingLauncherState launcherState,
  BuildContext Function() getContext,
  List<MethodCall> platformCalls,
})> _pumpHarness(
  WidgetTester tester, {
  bool isDefaultLauncher = false,
  String backButtonAction = BACK_BUTTON_ACTION_NOTHING,
}) async {
  SharedPreferencesStorePlatform.instance = InMemorySharedPreferencesStore.empty();
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  final settings = SettingsService(prefs);
  await settings.setBackButtonAction(backButtonAction);

  final apps = _FakeAppsService(defaultLauncher: isDefaultLauncher);
  final launcherState = _CountingLauncherState();

  final platformCalls = <MethodCall>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    platformCalls.add(call);
    return null;
  });
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
  });

  late BuildContext capturedContext;

  const backIntents = PrioritizedIntents(orderedIntents: [
    DismissIntent(),
    BackIntent(),
  ]);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<AppsService>.value(value: apps),
        ChangeNotifierProvider<SettingsService>.value(value: settings),
        ChangeNotifierProvider<LauncherState>.value(value: launcherState),
      ],
      child: Builder(
        builder: (outerContext) => MaterialApp(
          shortcuts: {
            ...WidgetsApp.defaultShortcuts,
            const SingleActivator(LogicalKeyboardKey.escape): backIntents,
            const SingleActivator(LogicalKeyboardKey.gameButtonB): backIntents,
          },
          actions: {
            ...WidgetsApp.defaultActions,
            BackIntent: BackAction(outerContext),
          },
          home: Builder(
            builder: (innerContext) {
              capturedContext = innerContext;
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (didPop, _) {
                  if (!didPop) {
                    innerContext.read<LauncherState>().handleBackNavigation(innerContext);
                  }
                },
                child: const Focus(
                  autofocus: true,
                  child: SizedBox.expand(),
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pump();

  return (
    settings: settings,
    apps: apps,
    launcherState: launcherState,
    getContext: () => capturedContext,
    platformCalls: platformCalls,
  );
}

void main() {
  group("LauncherState.handleBackNavigation", () {
    testWidgets("never calls SystemNavigator.pop even when isDefaultLauncher is false", (tester) async {
      final env = await _pumpHarness(
        tester,
        isDefaultLauncher: false,
        backButtonAction: BACK_BUTTON_ACTION_NOTHING,
      );

      expect(env.launcherState.isDefaultLauncher, isFalse);
      expect(env.launcherState.launcherVisible, isTrue);

      env.launcherState.handleBackNavigation(env.getContext());
      await tester.pump();

      expect(
        env.platformCalls.where((c) => c.method == "SystemNavigator.pop"),
        isEmpty,
      );
      expect(env.launcherState.launcherVisible, isTrue);
      expect(env.apps.isDefaultLauncherCalls, 1);
      expect(env.apps.startAmbientModeCalls, 0);
    });

    testWidgets("BACK_BUTTON_ACTION_NOTHING is a no-op on visible launcher", (tester) async {
      final env = await _pumpHarness(
        tester,
        isDefaultLauncher: false,
        backButtonAction: BACK_BUTTON_ACTION_NOTHING,
      );

      env.launcherState.handleBackNavigation(env.getContext());
      await tester.pump();

      expect(env.launcherState.launcherVisible, isTrue);
      expect(env.apps.startAmbientModeCalls, 0);
      expect(
        env.platformCalls.where((c) => c.method == "SystemNavigator.pop"),
        isEmpty,
      );
    });

    testWidgets("BACK_BUTTON_ACTION_CLOCK hides launcher and second Back restores launcherVisible", (tester) async {
      final env = await _pumpHarness(
        tester,
        isDefaultLauncher: false,
        backButtonAction: BACK_BUTTON_ACTION_CLOCK,
      );

      expect(env.launcherState.launcherVisible, isTrue);

      // First Back toggles into clock view
      env.launcherState.handleBackNavigation(env.getContext());
      await tester.pump();
      expect(env.launcherState.launcherVisible, isFalse);

      // Second Back restores launcher visibility
      env.launcherState.handleBackNavigation(env.getContext());
      await tester.pump();
      expect(env.launcherState.launcherVisible, isTrue);
      expect(env.apps.startAmbientModeCalls, 0);
      expect(
        env.platformCalls.where((c) => c.method == "SystemNavigator.pop"),
        isEmpty,
      );
    });

    testWidgets("Back always restores launcherVisible when hidden even if action is SCREENSAVER or NOTHING", (tester) async {
      final env = await _pumpHarness(
        tester,
        isDefaultLauncher: false,
        backButtonAction: BACK_BUTTON_ACTION_SCREENSAVER,
      );

      env.launcherState.toggleLauncherVisibility();
      expect(env.launcherState.launcherVisible, isFalse);

      env.launcherState.handleBackNavigation(env.getContext());
      await tester.pump();

      expect(env.launcherState.launcherVisible, isTrue);
      expect(env.apps.startAmbientModeCalls, 0);
    });

    testWidgets("BACK_BUTTON_ACTION_SCREENSAVER invokes appsService.startAmbientMode", (tester) async {
      final env = await _pumpHarness(
        tester,
        isDefaultLauncher: false,
        backButtonAction: BACK_BUTTON_ACTION_SCREENSAVER,
      );

      env.launcherState.handleBackNavigation(env.getContext());
      await tester.pump();

      expect(env.apps.startAmbientModeCalls, 1);
      expect(env.launcherState.launcherVisible, isTrue);
      expect(
        env.platformCalls.where((c) => c.method == "SystemNavigator.pop"),
        isEmpty,
      );
    });

    testWidgets("Escape, gameButtonB, and binding.handlePopRoute each invoke handleBackNavigation once without SystemNavigator.pop", (tester) async {
      final env = await _pumpHarness(
        tester,
        isDefaultLauncher: false,
        backButtonAction: BACK_BUTTON_ACTION_CLOCK,
      );

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 1);
      expect(env.launcherState.launcherVisible, isFalse);

      await tester.sendKeyEvent(LogicalKeyboardKey.gameButtonB);
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 2);
      expect(env.launcherState.launcherVisible, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 3);
      expect(env.launcherState.launcherVisible, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(env.launcherState.handleBackNavigationCalls, 4);
      expect(env.launcherState.launcherVisible, isTrue);

      expect(
        env.platformCalls.where((c) => c.method == "SystemNavigator.pop"),
        isEmpty,
      );
    });
  });
}
