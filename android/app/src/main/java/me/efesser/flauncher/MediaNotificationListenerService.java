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

import android.service.notification.NotificationListenerService;

/**
 * Minimal NotificationListenerService required by Android's MediaSessionManager
 * to observe active MediaSessions across apps (Spotify, YouTube Music, etc.).
 */
public class MediaNotificationListenerService extends NotificationListenerService {
    private static volatile Runnable connectionListener;

    public static void setConnectionListener(Runnable listener) {
        connectionListener = listener;
    }

    @Override
    public void onListenerConnected() {
        super.onListenerConnected();
        Runnable listener = connectionListener;
        if (listener != null) {
            listener.run();
        }
    }

    @Override
    public void onListenerDisconnected() {
        super.onListenerDisconnected();
        Runnable listener = connectionListener;
        if (listener != null) {
            listener.run();
        }
    }
}
