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

import android.app.PendingIntent;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.media.MediaDescription;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.ByteArrayOutputStream;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Observes active Android MediaSessions via {@link MediaSessionManager} and bridges live
 * metadata, playback state, artwork, and transport controls to Flutter.
 */
public class MediaSessionHelper implements MethodChannel.MethodCallHandler {
    public static final String CHANNEL_NAME = "me.efesser.flauncher/media_session";
    private static final int MAX_ART_DIMENSION = 256;
    private static final int ART_JPEG_QUALITY = 85;

    private final Context context;
    private final ComponentName listenerComponent;
    @Nullable
    private final MediaSessionManager sessionManager;
    private final MethodChannel channel;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    private final List<ObservedController> observedControllers = new ArrayList<>();
    @Nullable
    private MediaController activeController;
    private boolean sessionsListenerRegistered = false;
    private boolean permitted = false;
    private boolean disposed = false;

    @Nullable
    private String cachedArtKey;
    @Nullable
    private byte[] cachedArtBytes;

    private final MediaSessionManager.OnActiveSessionsChangedListener sessionsChangedListener =
            controllers -> mainHandler.post(() -> {
                if (disposed) {
                    return;
                }
                permitted = true;
                updateControllers(controllers);
            });

    public MediaSessionHelper(Context context, BinaryMessenger messenger) {
        this.context = context.getApplicationContext();
        this.listenerComponent = new ComponentName(this.context, MediaNotificationListenerService.class);
        this.sessionManager = (MediaSessionManager) this.context.getSystemService(Context.MEDIA_SESSION_SERVICE);
        this.channel = new MethodChannel(messenger, CHANNEL_NAME);
        this.channel.setMethodCallHandler(this);

        MediaNotificationListenerService.setConnectionListener(() -> mainHandler.post(this::refresh));
        refresh();
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "getState" -> {
                if (!permitted || !sessionsListenerRegistered) {
                    refreshInternal(false);
                }
                result.success(buildStatePayload());
            }
            case "playPause" -> result.success(playPause());
            case "skipToNext" -> result.success(skipToNext());
            case "skipToPrevious" -> result.success(skipToPrevious());
            case "openApp" -> result.success(openApp());
            default -> result.notImplemented();
        }
    }

    public void refresh() {
        mainHandler.post(() -> refreshInternal(true));
    }

    private void refreshInternal(boolean notify) {
        if (disposed || sessionManager == null) {
            return;
        }
        try {
            if (!sessionsListenerRegistered) {
                sessionManager.addOnActiveSessionsChangedListener(
                        sessionsChangedListener,
                        listenerComponent,
                        mainHandler
                );
                sessionsListenerRegistered = true;
            }
            List<MediaController> controllers = sessionManager.getActiveSessions(listenerComponent);
            permitted = true;
            updateControllers(controllers, notify);
        } catch (SecurityException e) {
            permitted = false;
            sessionsListenerRegistered = false;
            clearObservedControllers();
            activeController = null;
            if (notify) {
                pushState();
            }
        }
    }

    private void updateControllers(@Nullable List<MediaController> controllers) {
        updateControllers(controllers, true);
    }

    private void updateControllers(@Nullable List<MediaController> controllers, boolean notify) {
        clearObservedControllers();
        if (controllers != null) {
            for (MediaController controller : controllers) {
                if (controller == null) {
                    continue;
                }
                MediaController.Callback callback = new MediaController.Callback() {
                    @Override
                    public void onPlaybackStateChanged(@Nullable PlaybackState state) {
                        reselectAndPush();
                    }

                    @Override
                    public void onMetadataChanged(@Nullable MediaMetadata metadata) {
                        reselectAndPush();
                    }

                    @Override
                    public void onSessionDestroyed() {
                        removeObservedController(controller);
                        reselectAndPush();
                    }
                };
                try {
                    controller.registerCallback(callback, mainHandler);
                    observedControllers.add(new ObservedController(controller, callback));
                } catch (Exception ignored) { }
            }
        }
        activeController = selectBestController();
        if (notify) {
            pushState();
        }
    }

    private void removeObservedController(MediaController target) {
        for (int i = observedControllers.size() - 1; i >= 0; i--) {
            ObservedController observed = observedControllers.get(i);
            if (observed.controller == target) {
                try {
                    observed.controller.unregisterCallback(observed.callback);
                } catch (Exception ignored) { }
                observedControllers.remove(i);
            }
        }
    }

    private void clearObservedControllers() {
        for (ObservedController observed : observedControllers) {
            try {
                observed.controller.unregisterCallback(observed.callback);
            } catch (Exception ignored) { }
        }
        observedControllers.clear();
    }

    private void reselectAndPush() {
        if (disposed) {
            return;
        }
        activeController = selectBestController();
        pushState();
    }

    @Nullable
    private MediaController selectBestController() {
        MediaController best = null;
        int bestPriority = 0;

        for (ObservedController observed : observedControllers) {
            MediaController controller = observed.controller;
            int priority = controllerPriority(controller);
            if (priority > bestPriority) {
                bestPriority = priority;
                best = controller;
            }
        }
        return best;
    }

    private int controllerPriority(@Nullable MediaController controller) {
        if (controller == null) {
            return 0;
        }
        PlaybackState state = controller.getPlaybackState();
        if (state == null) {
            return 0;
        }
        int playbackState = state.getState();
        int priority;
        if (playbackState == PlaybackState.STATE_PLAYING) {
            priority = 3;
        } else if (playbackState == PlaybackState.STATE_BUFFERING
                || playbackState == PlaybackState.STATE_CONNECTING
                || playbackState == PlaybackState.STATE_FAST_FORWARDING
                || playbackState == PlaybackState.STATE_REWINDING
                || playbackState == PlaybackState.STATE_SKIPPING_TO_NEXT
                || playbackState == PlaybackState.STATE_SKIPPING_TO_PREVIOUS
                || playbackState == PlaybackState.STATE_SKIPPING_TO_QUEUE_ITEM) {
            priority = 2;
        } else if (playbackState == PlaybackState.STATE_PAUSED) {
            priority = 1;
        } else {
            return 0;
        }

        String title = extractTitle(controller.getMetadata());
        if (title == null || title.isEmpty()) {
            return 0;
        }
        return priority;
    }

    private void pushState() {
        if (disposed) {
            return;
        }
        Map<String, Object> payload = buildStatePayload();
        mainHandler.post(() -> {
            if (!disposed) {
                try {
                    channel.invokeMethod("onSessionChanged", payload);
                } catch (Exception ignored) { }
            }
        });
    }

    private Map<String, Object> buildStatePayload() {
        Map<String, Object> result = new HashMap<>();
        result.put("permitted", permitted);
        result.put("session", activeController != null ? buildSessionMap(activeController) : null);
        return result;
    }

    @Nullable
    private Map<String, Object> buildSessionMap(MediaController controller) {
        MediaMetadata metadata = controller.getMetadata();
        PlaybackState state = controller.getPlaybackState();
        if (metadata == null || state == null) {
            return null;
        }

        String title = extractTitle(metadata);
        if (title == null || title.isEmpty()) {
            return null;
        }

        String packageName = controller.getPackageName() != null ? controller.getPackageName() : "";
        String appName = resolveAppName(packageName);
        String artist = extractArtist(metadata);
        String album = extractAlbum(metadata);
        long durationMs = Math.max(0L, metadata.getLong(MediaMetadata.METADATA_KEY_DURATION));
        long positionMs = Math.max(0L, state.getPosition());
        double speed = state.getPlaybackSpeed();
        long lastUpdateElapsedMs = state.getLastPositionUpdateTime();
        long capturedElapsedMs = SystemClock.elapsedRealtime();
        boolean isPlaying = state.getState() == PlaybackState.STATE_PLAYING;

        String artUri = extractArtUri(metadata);
        byte[] artBytes = null;
        if (artUri == null || (!artUri.startsWith("http://") && !artUri.startsWith("https://"))) {
            String artKey = packageName + "|" + title + "|" + album;
            artBytes = extractArtBytes(metadata, artKey);
        }

        Map<String, Object> map = new HashMap<>();
        map.put("packageName", packageName);
        map.put("appName", appName);
        map.put("title", title);
        map.put("artist", artist != null ? artist : "");
        map.put("album", album != null ? album : "");
        map.put("durationMs", durationMs);
        map.put("positionMs", positionMs);
        map.put("speed", speed);
        map.put("lastUpdateElapsedMs", lastUpdateElapsedMs);
        map.put("capturedElapsedMs", capturedElapsedMs);
        map.put("isPlaying", isPlaying);
        if (artUri != null) {
            map.put("artUri", artUri);
        }
        if (artBytes != null && artBytes.length > 0) {
            map.put("artBytes", artBytes);
        }
        return map;
    }

    @Nullable
    private String extractTitle(@Nullable MediaMetadata metadata) {
        if (metadata == null) {
            return null;
        }
        String value = firstNonEmpty(
                metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE),
                metadata.getString(MediaMetadata.METADATA_KEY_TITLE)
        );
        if (value != null) {
            return value;
        }
        MediaDescription desc = metadata.getDescription();
        return desc != null && desc.getTitle() != null ? trimOrNull(desc.getTitle().toString()) : null;
    }

    @Nullable
    private String extractArtist(@Nullable MediaMetadata metadata) {
        String value = firstNonEmpty(
                metadata.getString(MediaMetadata.METADATA_KEY_ARTIST),
                metadata.getString(MediaMetadata.METADATA_KEY_ALBUM_ARTIST),
                metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
        );
        if (value != null) {
            return value;
        }
        MediaDescription desc = metadata.getDescription();
        return desc != null && desc.getSubtitle() != null ? trimOrNull(desc.getSubtitle().toString()) : null;
    }

    @Nullable
    private String extractAlbum(@Nullable MediaMetadata metadata) {
        return firstNonEmpty(
                metadata.getString(MediaMetadata.METADATA_KEY_ALBUM),
                metadata.getString(MediaMetadata.METADATA_KEY_DISPLAY_DESCRIPTION)
        );
    }

    @Nullable
    private String extractArtUri(MediaMetadata metadata) {
        String[] keys = new String[] {
                MediaMetadata.METADATA_KEY_ALBUM_ART_URI,
                MediaMetadata.METADATA_KEY_ART_URI,
                MediaMetadata.METADATA_KEY_DISPLAY_ICON_URI,
        };
        for (String key : keys) {
            String candidate = trimOrNull(metadata.getString(key));
            if (candidate != null && isSupportedArtUri(candidate)) {
                return candidate;
            }
        }
        return null;
    }

    private boolean isSupportedArtUri(String uri) {
        return uri.startsWith("http://")
                || uri.startsWith("https://")
                || uri.startsWith("content://")
                || uri.startsWith("android.resource://");
    }

    @Nullable
    private byte[] extractArtBytes(MediaMetadata metadata, String cacheKey) {
        Bitmap bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART);
        if (bitmap == null) {
            bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ART);
        }
        if (bitmap == null) {
            bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON);
        }
        if (bitmap == null || bitmap.isRecycled() || bitmap.getWidth() <= 0 || bitmap.getHeight() <= 0) {
            return null;
        }
        if (cacheKey.equals(cachedArtKey) && cachedArtBytes != null) {
            return cachedArtBytes;
        }
        byte[] encoded = encodeBitmapJpeg(bitmap);
        if (encoded != null) {
            cachedArtKey = cacheKey;
            cachedArtBytes = encoded;
        }
        return encoded;
    }

    @Nullable
    private byte[] encodeBitmapJpeg(Bitmap source) {
        Bitmap target = source;
        boolean createdScaled = false;
        try {
            int width = source.getWidth();
            int height = source.getHeight();
            int maxDim = Math.max(width, height);
            if (maxDim > MAX_ART_DIMENSION) {
                float scale = (float) MAX_ART_DIMENSION / maxDim;
                int scaledW = Math.max(1, Math.round(width * scale));
                int scaledH = Math.max(1, Math.round(height * scale));
                target = Bitmap.createScaledBitmap(source, scaledW, scaledH, true);
                createdScaled = target != source;
            }
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            target.compress(Bitmap.CompressFormat.JPEG, ART_JPEG_QUALITY, out);
            return out.toByteArray();
        } catch (Exception ignored) {
            return null;
        } finally {
            if (createdScaled && target != null && !target.isRecycled()) {
                target.recycle();
            }
        }
    }

    private String resolveAppName(String packageName) {
        if (packageName.isEmpty()) {
            return "";
        }
        PackageManager pm = context.getPackageManager();
        try {
            ApplicationInfo info = pm.getApplicationInfo(packageName, 0);
            CharSequence label = pm.getApplicationLabel(info);
            if (label != null && label.length() > 0) {
                return label.toString();
            }
        } catch (PackageManager.NameNotFoundException ignored) { }
        return packageName;
    }

    private boolean playPause() {
        MediaController controller = activeController;
        if (controller == null) {
            return false;
        }
        PlaybackState state = controller.getPlaybackState();
        MediaController.TransportControls controls = controller.getTransportControls();
        if (state != null && state.getState() == PlaybackState.STATE_PLAYING) {
            controls.pause();
        } else {
            controls.play();
        }
        return true;
    }

    private boolean skipToNext() {
        MediaController controller = activeController;
        if (controller == null) {
            return false;
        }
        controller.getTransportControls().skipToNext();
        return true;
    }

    private boolean skipToPrevious() {
        MediaController controller = activeController;
        if (controller == null) {
            return false;
        }
        controller.getTransportControls().skipToPrevious();
        return true;
    }

    private boolean openApp() {
        MediaController controller = activeController;
        if (controller == null) {
            return false;
        }
        PendingIntent sessionActivity = controller.getSessionActivity();
        if (sessionActivity != null) {
            try {
                sessionActivity.send();
                return true;
            } catch (PendingIntent.CanceledException ignored) { }
        }
        String packageName = controller.getPackageName();
        if (packageName == null || packageName.isEmpty()) {
            return false;
        }
        Intent intent = buildResumeLaunchIntent(context.getPackageManager(), packageName);
        if (intent == null) {
            return false;
        }
        try {
            context.startActivity(intent);
            return true;
        } catch (Exception ignored) {
            return false;
        }
    }

    @Nullable
    static Intent buildResumeLaunchIntent(PackageManager pm, String packageName) {
        Intent resolved = pm.getLeanbackLaunchIntentForPackage(packageName);
        if (resolved == null) {
            resolved = pm.getLaunchIntentForPackage(packageName);
        }
        if (resolved == null) {
            return null;
        }
        Intent intent = new Intent(Intent.ACTION_MAIN);
        if (resolved.getCategories() != null) {
            for (String category : resolved.getCategories()) {
                intent.addCategory(category);
            }
        }
        intent.setPackage(packageName);
        ComponentName component = resolved.getComponent();
        if (component != null) {
            intent.setComponent(component);
        }
        // NEW_TASK + RESET_TASK_IF_NEEDED resumes existing tasks while keeping any
        // separate PlayerActivity on top; SINGLE_TOP delivers to an existing top
        // MainActivity (e.g. Stremio launched via ACTION_VIEW deep link) instead of
        // spawning a duplicate MainActivity menu instance over active playback.
        intent.setFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK
                        | Intent.FLAG_ACTIVITY_SINGLE_TOP
                        | Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED
        );
        return intent;
    }

    public void dispose() {
        disposed = true;
        MediaNotificationListenerService.setConnectionListener(null);
        channel.setMethodCallHandler(null);
        if (sessionManager != null && sessionsListenerRegistered) {
            try {
                sessionManager.removeOnActiveSessionsChangedListener(sessionsChangedListener);
            } catch (Exception ignored) { }
            sessionsListenerRegistered = false;
        }
        clearObservedControllers();
        activeController = null;
    }

    @Nullable
    private static String firstNonEmpty(@Nullable String... values) {
        for (String value : values) {
            String trimmed = trimOrNull(value);
            if (trimmed != null) {
                return trimmed;
            }
        }
        return null;
    }

    @Nullable
    private static String trimOrNull(@Nullable String value) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private record ObservedController(MediaController controller, MediaController.Callback callback) { }
}
