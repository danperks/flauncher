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
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.Build;
import android.os.SystemClock;
import android.provider.Settings;
import android.util.Log;
import android.view.KeyEvent;
import android.view.accessibility.AccessibilityEvent;

import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

/**
 * Intercepts hardware remote Settings/Notification keys to toggle Google TV's
 * native top-right Quick Settings panel (DashboardHandler), keeps FLauncher as
 * the Home screen by intercepting KEYCODE_HOME and redirecting stock Google TV
 * Launcher HomeActivity transitions back to FLauncher, and remaps the TV
 * shortcut key (TCL shortcut 4001 / KEYCODE_GUIDE / KEYCODE_MACRO_1 /
 * KEYCODE_TV) to toggle an interactive dual-feed PiP overlay (Camera + Doorbell)
 * with Up/Down selection, Back dismiss, and OK full-screen launch.
 *
 * Also hosts the floating PiP overlay controller, its local LAN HTTP trigger
 * server (port 8765), and ADB broadcast receiver.
 */
public class QuickSettingsKeyService extends AccessibilityService {
    private static final String TAG = "QuickSettingsKeyService";
    public static final String ACTION_SHOW_DOORBELL_PIP = "me.efesser.flauncher.SHOW_DOORBELL_PIP";
    public static final String ACTION_DISMISS_DOORBELL_PIP = "me.efesser.flauncher.DISMISS_DOORBELL_PIP";
    private static final int DOORBELL_HTTP_PORT = 8765;

    /**
     * TCL vendor keycode for the physical TV/EPG shortcut button from
     * {@code shortcutkey.tkl} ({@code TCL_EPG}: HID usage {@code 0x000c005b} /
     * scanCode 240 over Bluetooth, scanCode 365 over IR). Intercepted directly
     * in {@link #onKeyEvent(KeyEvent)} so {@code AccessibilityInputFilter}
     * swallows the press before {@code InputDispatcher},
     * {@code TclShortCutKeyManager}, {@code GlobalKeyService}, or
     * {@code MagicAppSelectionActivity} ever see it.
     */
    static final int KEYCODE_TCL_SHORTCUT = 4001;

    private static final String LAUNCHERX_PACKAGE = "com.google.android.apps.tv.launcherx";
    private static final String LAUNCHERX_HOME_ACTIVITY =
            "com.google.android.apps.tv.launcherx.home.HomeActivity";
    private static final String LAUNCHERX_VANILLA_HOME_ACTIVITY =
            "com.google.android.apps.tv.launcherx.home.VanillaModeHomeActivity";
    private static final String LAUNCHERX_DASHBOARD_ACTIVITY =
            "com.google.android.apps.tv.launcherx.dashboard.DashboardHandler";
    private static final String SYSTEM_UI_PACKAGE = "com.android.systemui";
    private static final long HOME_REDIRECT_DEBOUNCE_MS = 300L;
    private static final long MAGIC_BUTTON_DEBOUNCE_MS = 500L;

    /**
     * Checks whether {@code packageName}/{@code serviceClassName} appears in Android's
     * colon-separated {@code Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES} string.
     * Supports both {@code pkg/full.ClassName} and {@code pkg/.ShortName} forms,
     * matched case-insensitively without relying on Android framework classes so JVM
     * unit tests can exercise it directly.
     */
    public static boolean isServiceEnabledInList(
            String packageName,
            String serviceClassName,
            String enabledServices) {
        if (packageName == null || packageName.isEmpty()
                || serviceClassName == null || serviceClassName.isEmpty()
                || enabledServices == null || enabledServices.isEmpty()) {
            return false;
        }
        String[] entries = enabledServices.split(":");
        for (String rawEntry : entries) {
            String entry = rawEntry.trim();
            if (entry.isEmpty()) {
                continue;
            }
            int slash = entry.indexOf('/');
            if (slash <= 0 || slash >= entry.length() - 1) {
                continue;
            }
            String entryPkg = entry.substring(0, slash).trim();
            String entryCls = entry.substring(slash + 1).trim();
            if (!entryPkg.equalsIgnoreCase(packageName)) {
                continue;
            }
            if (entryCls.equalsIgnoreCase(serviceClassName)) {
                return true;
            }
            if (entryCls.startsWith(".") && (packageName + entryCls).equalsIgnoreCase(serviceClassName)) {
                return true;
            }
        }
        return false;
    }

    public static boolean isEnabledInSettings(Context context) {
        if (context == null) {
            return false;
        }
        try {
            int accessibilityEnabled = Settings.Secure.getInt(
                    context.getContentResolver(),
                    Settings.Secure.ACCESSIBILITY_ENABLED,
                    0);
            if (accessibilityEnabled != 1) {
                return false;
            }
            String enabledServices = Settings.Secure.getString(
                    context.getContentResolver(),
                    Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
            return isServiceEnabledInList(
                    context.getPackageName(),
                    QuickSettingsKeyService.class.getName(),
                    enabledServices);
        } catch (Exception e) {
            Log.w(TAG, "Failed to query accessibility service enabled state", e);
            return false;
        }
    }

    private long lastHomeRedirectUptimeMs = 0L;
    private long lastMagicButtonUptimeMs = 0L;
    private volatile boolean dashboardVisible = false;
    private final Set<Integer> consumedKeys = new HashSet<>();

    private DoorbellPipController doorbellPipController;
    private DoorbellHttpServer doorbellHttpServer;
    private boolean doorbellReceiverRegistered = false;

    private final BroadcastReceiver doorbellReceiver = new BroadcastReceiver() {
        @Override
        public void onReceive(Context context, Intent intent) {
            if (intent == null || doorbellPipController == null) {
                return;
            }
            String action = intent.getAction();
            if (ACTION_SHOW_DOORBELL_PIP.equals(action)) {
                String label = intent.getStringExtra("label");
                int seconds = extractSecondsExtra(intent);
                Log.i(TAG, "Broadcast SHOW_DOORBELL_PIP (seconds=" + seconds + ")");
                doorbellPipController.show(label, seconds);
            } else if (ACTION_DISMISS_DOORBELL_PIP.equals(action)) {
                Log.i(TAG, "Broadcast DISMISS_DOORBELL_PIP");
                doorbellPipController.dismiss();
            }
        }
    };

    private static int extractSecondsExtra(Intent intent) {
        if (!intent.hasExtra("seconds") || intent.getExtras() == null) {
            return DoorbellPipController.DEFAULT_DURATION_SECONDS;
        }
        Object raw = intent.getExtras().get("seconds");
        if (raw instanceof Number) {
            return DoorbellPipController.clampDurationSeconds(((Number) raw).intValue());
        }
        if (raw instanceof String) {
            return DoorbellHttpServer.parseSeconds((String) raw);
        }
        return DoorbellPipController.DEFAULT_DURATION_SECONDS;
    }

    @Override
    protected void onServiceConnected() {
        super.onServiceConnected();
        if (doorbellPipController == null) {
            doorbellPipController = new DoorbellPipController(this);
        }
        if (doorbellHttpServer == null) {
            doorbellHttpServer = new DoorbellHttpServer(DOORBELL_HTTP_PORT, new DoorbellHttpServer.Callback() {
                @Override
                public boolean isCameraConfigured() {
                    return doorbellPipController != null && doorbellPipController.isCameraConfigured();
                }

                @Override
                public boolean isDoorbellConfigured() {
                    return doorbellPipController != null && doorbellPipController.isDoorbellConfigured();
                }

                @Override
                public boolean isShowing() {
                    return doorbellPipController != null && doorbellPipController.isShowing();
                }

                @Override
                public void onShow(String label, int durationSeconds) {
                    if (doorbellPipController != null) {
                        doorbellPipController.show(label, durationSeconds);
                    }
                }

                @Override
                public void onShowDualPip(int durationSeconds) {
                    if (doorbellPipController != null) {
                        doorbellPipController.showDualPip(durationSeconds);
                    }
                }

                @Override
                public void onDismiss() {
                    if (doorbellPipController != null) {
                        doorbellPipController.dismiss();
                    }
                }
            });
        }
        doorbellHttpServer.start();
        registerDoorbellReceiver();
    }

    @Override
    public boolean onUnbind(Intent intent) {
        teardownDoorbellComponents();
        return super.onUnbind(intent);
    }

    @Override
    public void onDestroy() {
        teardownDoorbellComponents();
        super.onDestroy();
    }

    private void registerDoorbellReceiver() {
        if (doorbellReceiverRegistered) {
            return;
        }
        IntentFilter filter = new IntentFilter();
        filter.addAction(ACTION_SHOW_DOORBELL_PIP);
        filter.addAction(ACTION_DISMISS_DOORBELL_PIP);
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                registerReceiver(doorbellReceiver, filter, Context.RECEIVER_EXPORTED);
            } else {
                registerReceiver(doorbellReceiver, filter);
            }
            doorbellReceiverRegistered = true;
        } catch (Exception e) {
            Log.e(TAG, "Failed to register doorbell broadcast receiver", e);
        }
    }

    private void teardownDoorbellComponents() {
        consumedKeys.clear();
        if (doorbellReceiverRegistered) {
            try {
                unregisterReceiver(doorbellReceiver);
            } catch (IllegalArgumentException ignored) { }
            doorbellReceiverRegistered = false;
        }
        if (doorbellHttpServer != null) {
            doorbellHttpServer.stop();
            doorbellHttpServer = null;
        }
        if (doorbellPipController != null) {
            doorbellPipController.destroy();
            doorbellPipController = null;
        }
    }

    private static boolean isQuickSettingsKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_SETTINGS
                || keyCode == KeyEvent.KEYCODE_NOTIFICATION;
    }

    static boolean isTvShortcutKey(int keyCode) {
        return keyCode == KEYCODE_TCL_SHORTCUT
                || keyCode == KeyEvent.KEYCODE_GUIDE
                || keyCode == KeyEvent.KEYCODE_MACRO_1
                || keyCode == KeyEvent.KEYCODE_TV;
    }

    private static boolean isPipNavKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_DPAD_UP
                || keyCode == KeyEvent.KEYCODE_DPAD_DOWN
                || keyCode == KeyEvent.KEYCODE_BACK
                || keyCode == KeyEvent.KEYCODE_ESCAPE
                || keyCode == KeyEvent.KEYCODE_DPAD_CENTER
                || keyCode == KeyEvent.KEYCODE_ENTER
                || keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER
                || keyCode == KeyEvent.KEYCODE_BUTTON_A;
    }

    private static boolean isLauncherXHomeActivity(CharSequence cls) {
        return cls != null && (LAUNCHERX_HOME_ACTIVITY.contentEquals(cls)
                || LAUNCHERX_VANILLA_HOME_ACTIVITY.contentEquals(cls));
    }

    private static boolean isMagicButtonActivity(CharSequence cls) {
        return cls != null && cls.toString().toLowerCase(Locale.US).contains("magicbutton");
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

        boolean isLauncherX = LAUNCHERX_PACKAGE.contentEquals(pkg);
        dashboardVisible = isLauncherX
                && cls != null
                && LAUNCHERX_DASHBOARD_ACTIVITY.contentEquals(cls);

        if (!isLauncherX) {
            return;
        }

        // Safety fallback only: TV/EPG shortcut keys (4001, KEYCODE_GUIDE,
        // KEYCODE_MACRO_1, KEYCODE_TV) are intercepted directly in onKeyEvent()
        // before TclShortCutKeyManager or launcherx can start MagicAppSelectionActivity.
        if (isMagicButtonActivity(cls)) {
            long now = SystemClock.uptimeMillis();
            if (now - lastMagicButtonUptimeMs < MAGIC_BUTTON_DEBOUNCE_MS) {
                return;
            }
            lastMagicButtonUptimeMs = now;
            Log.i(TAG, "Fallback: intercepting Google TV MagicButton UI (" + cls + ") -> dual PiP");
            performGlobalAction(GLOBAL_ACTION_BACK);
            if (doorbellPipController != null) {
                doorbellPipController.showDualPip(DoorbellPipController.DEFAULT_DUAL_PIP_DURATION_SECONDS);
            }
            return;
        }

        if (!isLauncherXHomeActivity(cls)) {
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
        // No-op: service filters Quick Settings/Home/TV/PiP keys and launcherx Home/MagicButton transitions.
    }

    @Override
    protected boolean onKeyEvent(KeyEvent event) {
        if (event == null) {
            return false;
        }
        return handleKeyEvent(event.getKeyCode(), event.getAction(), event.getRepeatCount());
    }

    boolean handleKeyEvent(int keyCode, int action, int repeatCount) {
        if (isQuickSettingsKey(keyCode)) {
            if (action == KeyEvent.ACTION_DOWN && repeatCount == 0) {
                Log.i(TAG, "Toggling Google TV Quick Settings for keyCode=" + keyCode);
                toggleGoogleQuickSettings();
            }
            return true;
        }

        if (keyCode == KeyEvent.KEYCODE_HOME) {
            if (action == KeyEvent.ACTION_DOWN && repeatCount == 0) {
                Log.i(TAG, "Intercepting KEYCODE_HOME -> FLauncher MainActivity");
                launchFLauncherHome();
            }
            return true;
        }

        if (isTvShortcutKey(keyCode)) {
            if (action == KeyEvent.ACTION_DOWN) {
                consumedKeys.add(keyCode);
                if (repeatCount == 0) {
                    handleTvButtonToggle(keyCode);
                }
            } else if (action == KeyEvent.ACTION_UP) {
                consumedKeys.remove(keyCode);
            }
            return true;
        }

        // Always consume matching ACTION_UP (and repeats) for any key consumed on ACTION_DOWN
        // so no orphan key-up ever leaks into foreground apps like Stremio.
        if (action == KeyEvent.ACTION_UP && consumedKeys.remove(keyCode)) {
            return true;
        }
        if (action == KeyEvent.ACTION_DOWN && consumedKeys.contains(keyCode) && repeatCount > 0) {
            return true;
        }

        if (doorbellPipController != null && doorbellPipController.isShowing() && isPipNavKey(keyCode)) {
            if (action == KeyEvent.ACTION_DOWN) {
                consumedKeys.add(keyCode);
                if (repeatCount == 0) {
                    handlePipNavKey(keyCode);
                }
                return true;
            }
        }

        return false;
    }

    void handleTvButtonToggle(int keyCode) {
        if (FullScreenCameraActivity.isOpen()) {
            Log.i(TAG, "TV key (" + keyCode + ") closing FullScreenCameraActivity");
            FullScreenCameraActivity.closeIfOpen();
            return;
        }
        if (doorbellPipController == null) {
            return;
        }
        if (doorbellPipController.isShowing()) {
            Log.i(TAG, "TV key (" + keyCode + ") dismissing PiP overlay");
            doorbellPipController.dismiss();
        } else {
            Log.i(TAG, "TV key (" + keyCode + ") opening dual-feed PiP (30s)");
            doorbellPipController.showDualPip(DoorbellPipController.DEFAULT_DUAL_PIP_DURATION_SECONDS);
        }
    }

    private void handlePipNavKey(int keyCode) {
        if (doorbellPipController == null) {
            return;
        }
        switch (keyCode) {
            case KeyEvent.KEYCODE_DPAD_UP:
                doorbellPipController.moveSelection(-1);
                break;
            case KeyEvent.KEYCODE_DPAD_DOWN:
                doorbellPipController.moveSelection(1);
                break;
            case KeyEvent.KEYCODE_BACK:
            case KeyEvent.KEYCODE_ESCAPE:
                Log.i(TAG, "Intercepting Back/Escape to dismiss PiP overlay");
                doorbellPipController.dismiss();
                break;
            case KeyEvent.KEYCODE_DPAD_CENTER:
            case KeyEvent.KEYCODE_ENTER:
            case KeyEvent.KEYCODE_NUMPAD_ENTER:
            case KeyEvent.KEYCODE_BUTTON_A:
                Log.i(TAG, "Intercepting OK/Enter to open selected PiP feed full-screen");
                doorbellPipController.openSelectedFullscreen();
                break;
            default:
                break;
        }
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
        FullScreenCameraActivity.closeIfOpen();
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
