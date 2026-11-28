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
import android.provider.Settings;
import android.util.Log;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityEvent;

/**
 * Intercepts the hardware remote Settings key (KEYCODE_SETTINGS or
 * KEYCODE_NOTIFICATION on TCL UK remotes) and toggles TCL's native Quick Panel
 * popup (Brightness, Picture Mode, Sound Mode, etc.) while stock Google TV
 * Launcher is disabled.
 */
public class QuickSettingsKeyService extends AccessibilityService {
    private static final String TAG = "QuickSettingsKeyService";
    private static final String QUICK_PANEL_PACKAGE = "com.tcl.suspension";
    private static final String QUICK_PANEL_ACTION = "com.tcl.suspension.action.main";
    private static final String SYSTEM_UI_PACKAGE = "com.android.systemui";

    private volatile boolean quickPanelVisible = false;

    private static boolean isQuickSettingsKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_SETTINGS
                || keyCode == KeyEvent.KEYCODE_NOTIFICATION;
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        if (event == null || event.getEventType() != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED) {
            return;
        }
        CharSequence pkg = event.getPackageName();
        if (pkg == null || SYSTEM_UI_PACKAGE.contentEquals(pkg)) {
            return;
        }
        quickPanelVisible = QUICK_PANEL_PACKAGE.contentEquals(pkg);
    }

    @Override
    public void onInterrupt() {
        // No-op: service only filters Quick Settings keys.
    }

    @Override
    protected boolean onKeyEvent(KeyEvent event) {
        if (event == null || !isQuickSettingsKey(event.getKeyCode())) {
            return false;
        }

        if (event.getAction() == KeyEvent.ACTION_DOWN && event.getRepeatCount() == 0) {
            Log.i(TAG, "Toggling TCL Quick Panel for keyCode=" + event.getKeyCode());
            if (quickPanelVisible) {
                quickPanelVisible = false;
                performGlobalAction(GLOBAL_ACTION_BACK);
            } else {
                launchQuickPanel();
            }
        }
        return true;
    }

    private void launchQuickPanel() {
        Intent quickPanel = new Intent(QUICK_PANEL_ACTION)
                .setPackage(QUICK_PANEL_PACKAGE)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        try {
            startActivity(quickPanel);
        } catch (Exception e) {
            Log.w(TAG, "Failed to launch TCL Quick Panel, falling back to Android Settings", e);
            try {
                startActivity(new Intent(Settings.ACTION_SETTINGS)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            } catch (Exception fallbackError) {
                Log.e(TAG, "Failed to launch fallback Android Settings", fallbackError);
            }
        }
    }
}
