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

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.view.Surface;

import androidx.annotation.NonNull;
import androidx.annotation.OptIn;
import androidx.media3.common.C;
import androidx.media3.common.MediaItem;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.VideoSize;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.DefaultLoadControl;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.rtsp.RtspMediaSource;
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector;

import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.TextureRegistry;

/**
 * Manages native Media3 RTSP ExoPlayer sessions rendering directly into Flutter
 * SurfaceTextures so rounded corners, glass overlays, and hardware decoding work
 * cleanly without SurfaceView Z-order issues or VirtualDisplay black frames.
 */
@OptIn(markerClass = UnstableApi.class)
public class RtspPlayerManager implements MethodChannel.MethodCallHandler {
    public static final String CHANNEL_NAME = "me.efesser.flauncher/rtsp_player";
    private static final long INITIAL_RECONNECT_DELAY_MS = 2000L;
    private static final long MAX_RECONNECT_DELAY_MS = 10000L;
    private static final long RTSP_TIMEOUT_MS = 8000L;

    private final Context context;
    private final TextureRegistry textureRegistry;
    private final MethodChannel channel;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final Map<Long, RtspSession> sessions = new ConcurrentHashMap<>();
    private volatile boolean hostPaused = false;

    public RtspPlayerManager(Context context, BinaryMessenger messenger, TextureRegistry textureRegistry) {
        this.context = context;
        this.textureRegistry = textureRegistry;
        this.channel = new MethodChannel(messenger, CHANNEL_NAME);
        this.channel.setMethodCallHandler(this);
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        switch (call.method) {
            case "create" -> {
                String url = call.argument("url");
                Boolean paused = call.argument("paused");
                TextureRegistry.SurfaceTextureEntry entry = textureRegistry.createSurfaceTexture();
                long textureId = entry.id();
                RtspSession session = new RtspSession(
                        textureId,
                        entry,
                        url != null ? url.trim() : "",
                        paused != null && paused
                );
                sessions.put(textureId, session);
                session.updatePlaybackState();
                result.success(textureId);
            }
            case "setPaused" -> {
                Number idNum = call.argument("textureId");
                Boolean paused = call.argument("paused");
                if (idNum != null) {
                    RtspSession session = sessions.get(idNum.longValue());
                    if (session != null) {
                        session.setFlutterPaused(paused != null && paused);
                    }
                }
                result.success(null);
            }
            case "setUrl" -> {
                Number idNum = call.argument("textureId");
                String url = call.argument("url");
                if (idNum != null) {
                    RtspSession session = sessions.get(idNum.longValue());
                    if (session != null) {
                        session.setUrl(url != null ? url.trim() : "");
                    }
                }
                result.success(null);
            }
            case "dispose" -> {
                Number idNum = call.argument("textureId");
                if (idNum != null) {
                    RtspSession session = sessions.remove(idNum.longValue());
                    if (session != null) {
                        session.dispose();
                    }
                }
                result.success(null);
            }
            default -> result.notImplemented();
        }
    }

    public void setHostPaused(boolean paused) {
        if (hostPaused == paused) {
            return;
        }
        hostPaused = paused;
        mainHandler.post(() -> {
            for (RtspSession session : sessions.values()) {
                session.updatePlaybackState();
            }
        });
    }

    public void disposeAll() {
        channel.setMethodCallHandler(null);
        for (RtspSession session : sessions.values()) {
            session.dispose();
        }
        sessions.clear();
    }

    private void notifyState(long textureId, String state) {
        mainHandler.post(() -> {
            if (sessions.containsKey(textureId)) {
                Map<String, Object> args = new HashMap<>();
                args.put("textureId", textureId);
                args.put("state", state);
                try {
                    channel.invokeMethod("onStateChanged", args);
                } catch (Exception ignored) { }
            }
        });
    }

    private void notifyVideoSize(long textureId, int width, int height) {
        mainHandler.post(() -> {
            if (sessions.containsKey(textureId)) {
                Map<String, Object> args = new HashMap<>();
                args.put("textureId", textureId);
                args.put("width", width);
                args.put("height", height);
                try {
                    channel.invokeMethod("onVideoSizeChanged", args);
                } catch (Exception ignored) { }
            }
        });
    }

    private class RtspSession {
        private final long textureId;
        private final TextureRegistry.SurfaceTextureEntry textureEntry;
        private final Surface surface;

        private ExoPlayer player;
        private String streamUrl;
        private boolean flutterPaused;
        private boolean disposed = false;
        private long reconnectDelayMs = INITIAL_RECONNECT_DELAY_MS;

        private final Runnable reconnectRunnable = () -> {
            if (!disposed && !isEffectivelyPaused() && !streamUrl.isEmpty()) {
                startStream();
            }
        };

        private final Player.Listener playerListener = new Player.Listener() {
            @Override
            public void onVideoSizeChanged(@NonNull VideoSize videoSize) {
                if (videoSize.width > 0 && videoSize.height > 0) {
                    int displayWidth = Math.round(videoSize.width * videoSize.pixelWidthHeightRatio);
                    notifyVideoSize(textureId, displayWidth, videoSize.height);
                }
            }

            @Override
            public void onRenderedFirstFrame() {
                reconnectDelayMs = INITIAL_RECONNECT_DELAY_MS;
                notifyState(textureId, "playing");
            }

            @Override
            public void onPlayerError(@NonNull PlaybackException error) {
                notifyState(textureId, "error");
                scheduleReconnect();
            }

            @Override
            public void onPlaybackStateChanged(int playbackState) {
                if (playbackState == Player.STATE_ENDED && !disposed && !isEffectivelyPaused()) {
                    notifyState(textureId, "connecting");
                    scheduleReconnect();
                }
            }
        };

        RtspSession(long textureId, TextureRegistry.SurfaceTextureEntry textureEntry, String url, boolean paused) {
            this.textureId = textureId;
            this.textureEntry = textureEntry;
            this.surface = new Surface(textureEntry.surfaceTexture());
            this.streamUrl = url;
            this.flutterPaused = paused;
        }

        boolean isEffectivelyPaused() {
            return flutterPaused || hostPaused;
        }

        void setFlutterPaused(boolean paused) {
            if (flutterPaused == paused) {
                return;
            }
            flutterPaused = paused;
            updatePlaybackState();
        }

        void setUrl(String newUrl) {
            if (newUrl.equals(streamUrl)) {
                return;
            }
            streamUrl = newUrl;
            reconnectDelayMs = INITIAL_RECONNECT_DELAY_MS;
            stopStream();
            if (!isEffectivelyPaused() && !streamUrl.isEmpty()) {
                startStream();
            }
        }

        void updatePlaybackState() {
            if (disposed) {
                return;
            }
            if (isEffectivelyPaused() || streamUrl.isEmpty()) {
                stopStream();
            } else if (player == null) {
                startStream();
            }
        }

        private void startStream() {
            if (disposed || streamUrl.isEmpty()) {
                return;
            }
            mainHandler.removeCallbacks(reconnectRunnable);
            releasePlayer();
            notifyState(textureId, "connecting");

            try {
                DefaultLoadControl loadControl = new DefaultLoadControl.Builder()
                        .setBufferDurationsMs(500, 1500, 250, 500)
                        .build();

                // Camera previews are muted; disable the audio track so IP cameras with
                // non-standard/stalled RTSP AAC audio tracks cannot block ExoPlayer in
                // STATE_BUFFERING after rendering the first video frame.
                DefaultTrackSelector trackSelector = new DefaultTrackSelector(context);
                trackSelector.setParameters(
                        trackSelector.buildUponParameters()
                                .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
                );

                ExoPlayer exoPlayer = new ExoPlayer.Builder(context)
                        .setTrackSelector(trackSelector)
                        .setLoadControl(loadControl)
                        .build();
                exoPlayer.setVolume(0f);
                exoPlayer.addListener(playerListener);
                exoPlayer.setVideoSurface(surface);

                RtspMediaSource.Factory rtspFactory = new RtspMediaSource.Factory()
                        .setForceUseRtpTcp(true)
                        .setSocketFactory(new RtspSdpNormalizingSocketFactory())
                        .setTimeoutMs(RTSP_TIMEOUT_MS);

                RtspMediaSource mediaSource = rtspFactory.createMediaSource(MediaItem.fromUri(streamUrl));
                exoPlayer.setMediaSource(mediaSource);
                exoPlayer.setPlayWhenReady(true);
                exoPlayer.prepare();
                player = exoPlayer;
            } catch (Exception e) {
                notifyState(textureId, "error");
                scheduleReconnect();
            }
        }

        private void stopStream() {
            mainHandler.removeCallbacks(reconnectRunnable);
            releasePlayer();
        }

        private void releasePlayer() {
            if (player != null) {
                player.removeListener(playerListener);
                player.clearVideoSurface(surface);
                player.stop();
                player.release();
                player = null;
            }
        }

        private void scheduleReconnect() {
            if (disposed || isEffectivelyPaused() || streamUrl.isEmpty()) {
                return;
            }
            mainHandler.removeCallbacks(reconnectRunnable);
            long delay = reconnectDelayMs;
            reconnectDelayMs = Math.min(reconnectDelayMs * 2L, MAX_RECONNECT_DELAY_MS);
            mainHandler.postDelayed(reconnectRunnable, delay);
        }

        void dispose() {
            disposed = true;
            mainHandler.removeCallbacks(reconnectRunnable);
            releasePlayer();
            surface.release();
            textureEntry.release();
        }
    }
}
