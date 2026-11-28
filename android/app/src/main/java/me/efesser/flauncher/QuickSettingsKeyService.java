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

package me.efesser.flauncher;

import android.accessibilityservice.AccessibilityService;
import android.content.Intent;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.Log;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityEvent;

/**
 * Intercepts hardware remote Settings/Notification keys to toggle Google TV's
 * native top-right Quick Settings panel (DashboardHandler) while keeping
 * FLauncher as the Home screen by intercepting KEYCODE_HOME and redirecting
 * stock Google TV Launcher HomeActivity transitions back to FLauncher.
 */
public class QuickSettingsKeyService extends AccessibilityService {
    private static final String TAG = "QuickSettingsKeyService";
    private static final String LAUNCHERX_PACKAGE = "com.google.android.apps.tv.launcherx";
    private static final String LAUNCHERX_HOME_ACTIVITY =
            "com.google.android.apps.tv.launcherx.home.HomeActivity";
    private static final String LAUNCHERX_VANILLA_HOME_ACTIVITY =
            "com.google.android.apps.tv.launcherx.home.VanillaModeHomeActivity";
    private static final String LAUNCHERX_DASHBOARD_ACTIVITY =
            "com.google.android.apps.tv.launcherx.dashboard.DashboardHandler";
    private static final String SYSTEM_UI_PACKAGE = "com.android.systemui";
    private static final long HOME_REDIRECT_DEBOUNCE_MS = 300L;

    private long lastHomeRedirectUptimeMs = 0L;
    private volatile boolean dashboardVisible = false;

    private static boolean isQuickSettingsKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_SETTINGS
                || keyCode == KeyEvent.KEYCODE_NOTIFICATION;
    }

    private static boolean isLauncherXHomeActivity(CharSequence cls) {
        return cls != null && (LAUNCHERX_HOME_ACTIVITY.contentEquals(cls)
                || LAUNCHERX_VANILLA_HOME_ACTIVITY.contentEquals(cls));
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        if (event == null || event.getEventType() != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            return;
        }
        CharSequence pkg = event.getPackageName();
        CharSequence cls = event.getClassName();
        if (pkg == null || SYSTEM_UI_PACKAGE.contentEquals(pkg)) {
            return;
        }

        dashboardVisible = LAUNCHERX_PACKAGE.contentEquals(pkg)
                && cls != null
                && LAUNCHERX_DASHBOARD_ACTIVITY.contentEquals(cls);

        if (!LAUNCHERX_PACKAGE.contentEquals(pkg) || !isLauncherXHomeActivity(cls)) {
            return;
        }

        long now = SystemClock.uptimeMillis();
        if (now - lastHomeRedirectUptimeMs < HOME_REDIRECT_DEBOUNCE_MS) {
            return;
        }
        lastHomeRedirectUptimeMs = now;
        dashboardVisible = false;
        Log.i(TAG, "Redirecting Google TV Home (" + cls + ") back to FLauncher");
        launchFLauncherHome();
    }

    @Override
    public void onInterrupt() {
        // No-op: service only filters Quick Settings/Home keys and launcherx Home transitions.
    }

    @Override
    protected boolean onKeyEvent(KeyEvent event) {
        if (event == null) {
            return false;
        }

        int keyCode = event.getKeyCode();
        if (isQuickSettingsKey(keyCode)) {
            if (event.getAction() == KeyEvent.ACTION_DOWN && event.getRepeatCount() == 0) {
                Log.i(TAG, "Toggling Google TV Quick Settings for keyCode=" + keyCode);
                toggleGoogleQuickSettings();
            }
            return true;
        }

        if (keyCode == KeyEvent.KEYCODE_HOME) {
            if (event.getAction() == KeyEvent.ACTION_DOWN && event.getRepeatCount() == 0) {
                Log.i(TAG, "Intercepting KEYCODE_HOME -> FLauncher MainActivity");
                launchFLauncherHome();
            }
            return true;
        }

        return false;
    }

    private void toggleGoogleQuickSettings() {
        if (dashboardVisible) {
            dashboardVisible = false;
            Log.i(TAG, "Dismissing Google TV Quick Settings via GLOBAL_ACTION_BACK");
            performGlobalAction(GLOBAL_ACTION_BACK);
            return;
        }

        boolean ok = performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS);
        Log.i(TAG, "performGlobalAction(GLOBAL_ACTION_NOTIFICATIONS) -> " + ok);
        if (!ok) {
            Log.w(TAG, "GLOBAL_ACTION_NOTIFICATIONS failed, falling back to Android Settings");
            try {
                startActivity(new Intent(Settings.ACTION_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            } catch (Exception fallbackError) {
                Log.e(TAG, "Failed to launch fallback Android Settings", fallbackError);
            }
        }
    }

    private void launchFLauncherHome() {
        Intent home = new Intent(this, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK
                        | Intent.FLAG_ACTIVITY_SINGLE_TOP
                        | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        try {
            startActivity(home);
        } catch (Exception e) {
            Log.e(TAG, "Failed to launch FLauncher MainActivity", e);
        }
    }
}
