/*
 * FLauncher
 * Copyright (C) 2021  Oscar Rojas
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

import android.content.ContentResolver;
import android.content.Context;
import android.content.Intent;
import android.database.Cursor;
import android.net.Uri;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.Serializable;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Reads the Android TV provider (preview channels, preview programs and Watch Next).
 *
 * Without ACCESS_ALL_EPG_DATA (signature|privileged), TvProvider only returns rows owned by the
 * caller, or rows with searchable=1 when the caller holds the READ_TV_LISTINGS runtime permission.
 * Selections are rejected in that mode, so every query below is unfiltered.
 */
public class TvProviderUtils {
    static final String TAG = "FLauncherTv";
    static final String READ_TV_LISTINGS = "android.permission.READ_TV_LISTINGS";

    private static final Uri CHANNELS_URI = Uri.parse("content://android.media.tv/channel");
    private static final Uri PREVIEW_PROGRAMS_URI = Uri.parse("content://android.media.tv/preview_program");
    private static final Uri WATCH_NEXT_PROGRAMS_URI = Uri.parse("content://android.media.tv/watch_next_program");

    public static List<Map<String, Serializable>> getChannels(Context context) {
        List<Map<String, Serializable>> channels = query(context, CHANNELS_URI);
        for (Map<String, Serializable> channel : channels) {
            Serializable id = channel.get("_id");
            if (id != null) {
                channel.put("logo_uri", CHANNELS_URI.buildUpon().appendPath(id.toString()).appendPath("logo").toString());
            }
        }
        return channels;
    }

    public static List<Map<String, Serializable>> getPreviewPrograms(Context context) {
        return query(context, PREVIEW_PROGRAMS_URI);
    }

    public static List<Map<String, Serializable>> getWatchNextPrograms(Context context) {
        return query(context, WATCH_NEXT_PROGRAMS_URI);
    }

    private static List<Map<String, Serializable>> query(Context context, Uri uri) {
        List<Map<String, Serializable>> rows = new ArrayList<>();

        try (Cursor cursor = context.getContentResolver().query(uri, null, null, null, null)) {
            if (cursor == null) {
                return rows;
            }

            String[] columns = cursor.getColumnNames();
            while (cursor.moveToNext()) {
                Map<String, Serializable> row = new HashMap<>();
                for (int i = 0; i < columns.length; i++) {
                    switch (cursor.getType(i)) {
                        case Cursor.FIELD_TYPE_INTEGER -> row.put(columns[i], cursor.getLong(i));
                        case Cursor.FIELD_TYPE_FLOAT -> row.put(columns[i], cursor.getDouble(i));
                        case Cursor.FIELD_TYPE_STRING -> row.put(columns[i], cursor.getString(i));
                        default -> { }
                    }
                }
                rows.add(row);
            }
        } catch (Exception e) {
            Log.w(TAG, "Failed to query " + uri, e);
        }

        Log.i(TAG, "Queried " + uri + ": " + rows.size() + " rows");
        // Enable with `adb shell setprop log.tag.FLauncherTv DEBUG`.
        if (Log.isLoggable(TAG, Log.DEBUG)) {
            for (Map<String, Serializable> row : rows) {
                Log.d(TAG, uri.getLastPathSegment() + " " + row);
            }
        }
        return rows;
    }

    public static byte[] readUriBytes(Context context, String uriString) {
        ContentResolver resolver = context.getContentResolver();
        try (InputStream stream = resolver.openInputStream(Uri.parse(uriString))) {
            if (stream == null) {
                return new byte[0];
            }

            ByteArrayOutputStream output = new ByteArrayOutputStream();
            byte[] buffer = new byte[16384];
            int read;
            while ((read = stream.read(buffer)) != -1) {
                output.write(buffer, 0, read);
            }
            return output.toByteArray();
        } catch (Exception e) {
            Log.w(TAG, "Failed to read " + uriString, e);
            return new byte[0];
        }
    }

    public static Intent parseIntentUri(String uriString) {
        try {
            return Intent.parseUri(uriString, Intent.URI_INTENT_SCHEME)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        } catch (Exception e) {
            Log.w(TAG, "Invalid intent uri " + uriString, e);
            return null;
        }
    }
}
