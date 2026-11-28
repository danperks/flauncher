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

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;

/**
 * Allows configuring the live camera and doorbell streams via ADB without typing URLs on a TV remote, e.g.:
 * adb shell am broadcast -a me.efesser.flauncher.SET_CAMERA \
 *   -n me.efesser.flauncher/.CameraConfigReceiver \
 *   --es url "rtsp://..." --es label "Front Door" --ez enabled true \
 *   --es doorbell_url "rtsp://..." --es doorbell_label "Doorbell"
 */
public class CameraConfigReceiver extends BroadcastReceiver {
    public static final String ACTION_SET_CAMERA = "me.efesser.flauncher.SET_CAMERA";
    private static final String FLUTTER_PREFS_NAME = "FlutterSharedPreferences";
    private static final String KEY_URL = "flutter.camera_url";
    private static final String KEY_LABEL = "flutter.camera_label";
    private static final String KEY_ENABLED = "flutter.camera_enabled";
    private static final String KEY_DOORBELL_URL = "flutter.doorbell_url";
    private static final String KEY_DOORBELL_LABEL = "flutter.doorbell_label";

    public interface OnCameraConfigChangedListener {
        void onCameraConfigChanged();
    }

    private static volatile OnCameraConfigChangedListener listener;

    public static void setListener(OnCameraConfigChangedListener newListener) {
        listener = newListener;
    }

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null || !ACTION_SET_CAMERA.equals(intent.getAction())) {
            return;
        }

        SharedPreferences prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE);
        SharedPreferences.Editor editor = prefs.edit();
        boolean changed = false;

        if (intent.hasExtra("url")) {
            String url = intent.getStringExtra("url");
            editor.putString(KEY_URL, url != null ? url.trim() : "");
            changed = true;
        }

        if (intent.hasExtra("label")) {
            String label = intent.getStringExtra("label");
            if (label != null) {
                editor.putString(KEY_LABEL, label.trim());
                changed = true;
            }
        }

        if (intent.hasExtra("enabled")) {
            boolean enabled;
            Object raw = intent.getExtras() != null ? intent.getExtras().get("enabled") : null;
            if (raw instanceof Boolean) {
                enabled = (Boolean) raw;
            } else if (raw instanceof String) {
                enabled = Boolean.parseBoolean((String) raw);
            } else {
                enabled = intent.getBooleanExtra("enabled", true);
            }
            editor.putBoolean(KEY_ENABLED, enabled);
            changed = true;
        }

        if (intent.hasExtra("doorbell_url")) {
            String doorbellUrl = intent.getStringExtra("doorbell_url");
            editor.putString(KEY_DOORBELL_URL, doorbellUrl != null ? doorbellUrl.trim() : "");
            changed = true;
        }

        if (intent.hasExtra("doorbell_label")) {
            String doorbellLabel = intent.getStringExtra("doorbell_label");
            if (doorbellLabel != null) {
                editor.putString(KEY_DOORBELL_LABEL, doorbellLabel.trim());
                changed = true;
            }
        }

        if (changed) {
            editor.apply();
            OnCameraConfigChangedListener current = listener;
            if (current != null) {
                current.onCameraConfigChanged();
            }
        }
    }
}
