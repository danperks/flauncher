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
import android.content.SharedPreferences;
import android.graphics.Color;
import android.graphics.Outline;
import android.graphics.PixelFormat;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.TextureView;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewOutlineProvider;
import android.view.WindowManager;
import android.view.animation.DecelerateInterpolator;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.annotation.OptIn;
import androidx.media3.common.AudioAttributes;
import androidx.media3.common.C;
import androidx.media3.common.MediaItem;
import androidx.media3.common.PlaybackException;
import androidx.media3.common.Player;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.DefaultLoadControl;
import androidx.media3.exoplayer.DefaultRenderersFactory;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.rtsp.RtspMediaSource;
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector;

/**
 * Displays a floating top-right Picture-in-Picture (PiP) live RTSP overlay
 * on top of any foreground TV app without stealing focus or audio focus.
 *
 * Reads the RTSP stream URL dynamically from FlutterSharedPreferences
 * (key {@code flutter.camera_url}) and releases all Media3 / WindowManager
 * resources as soon as the overlay is dismissed.
 */
@OptIn(markerClass = UnstableApi.class)
public class DoorbellPipController {
    private static final String TAG = "DoorbellPipController";
    private static final String FLUTTER_PREFS_NAME = "FlutterSharedPreferences";
    private static final String KEY_CAMERA_URL = "flutter.camera_url";

    public static final int DEFAULT_DURATION_SECONDS = 20;
    public static final int MIN_DURATION_SECONDS = 5;
    public static final int MAX_DURATION_SECONDS = 120;
    public static final String DEFAULT_LABEL = "Doorbell";

    private static final long RTSP_TIMEOUT_MS = 8000L;
    private static final long RECONNECT_DELAY_MS = 2000L;
    private static final long ENTER_ANIM_MS = 220L;
    private static final long EXIT_ANIM_MS = 180L;

    private final Context context;
    private final WindowManager windowManager;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());

    private volatile boolean showing = false;
    private boolean dismissing = false;

    @Nullable
    private FrameLayout overlayRoot;
    @Nullable
    private TextureView textureView;
    @Nullable
    private TextView labelView;
    @Nullable
    private TextView statusView;
    @Nullable
    private ExoPlayer player;
    @Nullable
    private String activeUrl;

    private final Runnable autoDismissRunnable = this::dismiss;
    private final Runnable reconnectRunnable = () -> {
        if (showing && !dismissing && activeUrl != null && !activeUrl.isEmpty()) {
            startPlayer(activeUrl);
        }
    };

    private final Player.Listener playerListener = new Player.Listener() {
        @Override
        public void onRenderedFirstFrame() {
            if (statusView != null && statusView.getVisibility() == View.VISIBLE) {
                statusView.animate()
                        .alpha(0f)
                        .setDuration(180L)
                        .withEndAction(() -> {
                            if (statusView != null) {
                                statusView.setVisibility(View.GONE);
                            }
                        })
                        .start();
            }
        }

        @Override
        public void onPlayerError(@NonNull PlaybackException error) {
            Log.w(TAG, "Doorbell RTSP playback error: " + error.getErrorCodeName(), error);
            if (statusView != null) {
                statusView.animate().cancel();
                statusView.setText("Reconnecting\u2026");
                statusView.setAlpha(1f);
                statusView.setVisibility(View.VISIBLE);
            }
            scheduleReconnect();
        }

        @Override
        public void onPlaybackStateChanged(int playbackState) {
            if (playbackState == Player.STATE_ENDED && showing && !dismissing) {
                scheduleReconnect();
            }
        }
    };

    public DoorbellPipController(@NonNull Context context) {
        this.context = context;
        this.windowManager = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
    }

    public static int clampDurationSeconds(int seconds) {
        return Math.max(MIN_DURATION_SECONDS, Math.min(MAX_DURATION_SECONDS, seconds));
    }

    public static String sanitizeLabel(@Nullable String label) {
        if (label == null) {
            return DEFAULT_LABEL;
        }
        String trimmed = label.trim();
        return trimmed.isEmpty() ? DEFAULT_LABEL : trimmed;
    }

    public boolean isShowing() {
        return showing;
    }

    public boolean isCameraConfigured() {
        return !readCameraUrl().isEmpty();
    }

    @NonNull
    private String readCameraUrl() {
        SharedPreferences prefs = context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE);
        String url = prefs.getString(KEY_CAMERA_URL, "");
        return url != null ? url.trim() : "";
    }

    /**
     * Shows the PiP overlay on the main thread, or resets its auto-dismiss timer
     * if it is already visible.
     */
    public void show(@Nullable String label, int durationSeconds) {
        final String resolvedLabel = sanitizeLabel(label);
        final int clampedSeconds = clampDurationSeconds(durationSeconds);
        runOnMain(() -> showOnMain(resolvedLabel, clampedSeconds));
    }

    /**
     * Smoothly fades out and tears down the PiP overlay and ExoPlayer on the main thread.
     */
    public void dismiss() {
        runOnMain(this::dismissOnMain);
    }

    /**
     * Immediately removes any overlay and releases ExoPlayer (used on service teardown).
     */
    public void destroy() {
        runOnMain(this::teardownImmediateOnMain);
    }

    private void showOnMain(@NonNull String label, int durationSeconds) {
        String url = readCameraUrl();
        if (url.isEmpty()) {
            Log.w(TAG, "Cannot show Doorbell PiP: flutter.camera_url is not configured");
            return;
        }
        if (windowManager == null) {
            Log.e(TAG, "Cannot show Doorbell PiP: WindowManager unavailable");
            return;
        }

        // If already visible and not fading out, update label and reset timer without recreating player.
        if (showing && !dismissing && overlayRoot != null) {
            if (labelView != null) {
                labelView.setText(label);
            }
            scheduleAutoDismiss(durationSeconds);
            if (!url.equals(activeUrl)) {
                activeUrl = url;
                startPlayer(url);
            }
            return;
        }

        // If a fade-out animation is in progress, clean it up synchronously first.
        if (overlayRoot != null) {
            teardownImmediateOnMain();
        }

        activeUrl = url;
        dismissing = false;

        FrameLayout card = buildOverlayView(label);
        WindowManager.LayoutParams params = buildLayoutParams();

        if (!addOverlayView(card, params)) {
            activeUrl = null;
            return;
        }

        overlayRoot = card;
        showing = true;

        card.setAlpha(0f);
        card.setTranslationX(dp(24));
        card.animate()
                .alpha(1f)
                .translationX(0f)
                .setDuration(ENTER_ANIM_MS)
                .setInterpolator(new DecelerateInterpolator())
                .start();

        startPlayer(url);
        scheduleAutoDismiss(durationSeconds);
    }

    private void dismissOnMain() {
        mainHandler.removeCallbacks(autoDismissRunnable);
        mainHandler.removeCallbacks(reconnectRunnable);

        if (!showing && overlayRoot == null) {
            return;
        }

        showing = false;
        if (dismissing) {
            return;
        }

        final FrameLayout root = overlayRoot;
        if (root == null) {
            releasePlayer();
            return;
        }

        dismissing = true;
        root.animate().cancel();
        root.animate()
                .alpha(0f)
                .setDuration(EXIT_ANIM_MS)
                .withEndAction(() -> {
                    if (overlayRoot == root) {
                        teardownImmediateOnMain();
                    }
                })
                .start();
    }

    private void teardownImmediateOnMain() {
        mainHandler.removeCallbacks(autoDismissRunnable);
        mainHandler.removeCallbacks(reconnectRunnable);
        showing = false;
        dismissing = false;
        activeUrl = null;

        releasePlayer();

        if (overlayRoot != null) {
            overlayRoot.animate().cancel();
            try {
                if (windowManager != null) {
                    windowManager.removeViewImmediate(overlayRoot);
                }
            } catch (Exception e) {
                Log.w(TAG, "Error removing Doorbell PiP overlay view", e);
            }
            overlayRoot = null;
        }
        textureView = null;
        labelView = null;
        statusView = null;
    }

    private void scheduleAutoDismiss(int durationSeconds) {
        mainHandler.removeCallbacks(autoDismissRunnable);
        mainHandler.postDelayed(autoDismissRunnable, durationSeconds * 1000L);
    }

    private void scheduleReconnect() {
        if (!showing || dismissing || activeUrl == null || activeUrl.isEmpty()) {
            return;
        }
        mainHandler.removeCallbacks(reconnectRunnable);
        mainHandler.postDelayed(reconnectRunnable, RECONNECT_DELAY_MS);
    }

    private void startPlayer(@NonNull String url) {
        mainHandler.removeCallbacks(reconnectRunnable);
        releasePlayer();

        if (textureView == null) {
            return;
        }

        try {
            DefaultRenderersFactory renderersFactory = new DefaultRenderersFactory(context)
                    .setEnableDecoderFallback(true);

            DefaultLoadControl loadControl = new DefaultLoadControl.Builder()
                    .setBufferDurationsMs(500, 1500, 250, 500)
                    .build();

            DefaultTrackSelector trackSelector = new DefaultTrackSelector(context);
            trackSelector.setParameters(
                    trackSelector.buildUponParameters()
                            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
            );

            ExoPlayer exoPlayer = new ExoPlayer.Builder(context, renderersFactory)
                    .setTrackSelector(trackSelector)
                    .setLoadControl(loadControl)
                    .setAudioAttributes(AudioAttributes.DEFAULT, /* handleAudioFocus= */ false)
                    .build();
            exoPlayer.setVolume(0f);
            exoPlayer.addListener(playerListener);
            exoPlayer.setVideoTextureView(textureView);

            RtspMediaSource.Factory rtspFactory = new RtspMediaSource.Factory()
                    .setForceUseRtpTcp(true)
                    .setSocketFactory(new RtspSdpNormalizingSocketFactory())
                    .setTimeoutMs(RTSP_TIMEOUT_MS);

            RtspMediaSource mediaSource = rtspFactory.createMediaSource(MediaItem.fromUri(url));
            exoPlayer.setMediaSource(mediaSource);
            exoPlayer.setPlayWhenReady(true);
            exoPlayer.prepare();
            player = exoPlayer;
        } catch (Exception e) {
            Log.e(TAG, "Failed to start Doorbell RTSP ExoPlayer", e);
            scheduleReconnect();
        }
    }

    private void releasePlayer() {
        if (player != null) {
            try {
                player.removeListener(playerListener);
                if (textureView != null) {
                    player.clearVideoTextureView(textureView);
                }
                player.stop();
                player.release();
            } catch (Exception e) {
                Log.w(TAG, "Error releasing Doorbell ExoPlayer", e);
            }
            player = null;
        }
    }

    private boolean addOverlayView(@NonNull View view, @NonNull WindowManager.LayoutParams params) {
        try {
            windowManager.addView(view, params);
            return true;
        } catch (Exception primaryError) {
            Log.w(TAG, "Primary overlay addView failed (type=" + params.type + "), falling back", primaryError);
            int fallbackType = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
                    ? WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
                    : WindowManager.LayoutParams.TYPE_PHONE;
            if (params.type == fallbackType) {
                return false;
            }
            params.type = fallbackType;
            try {
                windowManager.addView(view, params);
                return true;
            } catch (Exception fallbackError) {
                Log.e(TAG, "Fallback overlay addView failed", fallbackError);
                return false;
            }
        }
    }

    @NonNull
    private WindowManager.LayoutParams buildLayoutParams() {
        int windowType;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP_MR1) {
            windowType = WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY;
        } else {
            windowType = WindowManager.LayoutParams.TYPE_PHONE;
        }

        int flags = WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE
                | WindowManager.LayoutParams.FLAG_NOT_TOUCH_MODAL
                | WindowManager.LayoutParams.FLAG_LAYOUT_IN_SCREEN
                | WindowManager.LayoutParams.FLAG_HARDWARE_ACCELERATED;

        WindowManager.LayoutParams params = new WindowManager.LayoutParams(
                dp(380),
                dp(214),
                windowType,
                flags,
                PixelFormat.TRANSLUCENT
        );
        params.gravity = Gravity.TOP | Gravity.END;
        params.x = dp(28);
        params.y = dp(28);
        return params;
    }

    @NonNull
    private FrameLayout buildOverlayView(@NonNull String label) {
        final float cornerRadiusPx = dpFloat(18f);
        final int strokeWidthPx = Math.max(1, Math.round(dpFloat(1.5f)));

        FrameLayout root = new FrameLayout(context);
        GradientDrawable cardBg = new GradientDrawable();
        cardBg.setColor(Color.parseColor("#E6101216"));
        cardBg.setCornerRadius(cornerRadiusPx);
        cardBg.setStroke(strokeWidthPx, Color.parseColor("#40FFFFFF"));
        root.setBackground(cardBg);
        root.setElevation(dpFloat(16f));
        root.setOutlineProvider(new ViewOutlineProvider() {
            @Override
            public void getOutline(View view, Outline outline) {
                outline.setRoundRect(0, 0, view.getWidth(), view.getHeight(), cornerRadiusPx);
            }
        });
        root.setClipToOutline(true);

        // Full-bleed video surface
        TextureView videoView = new TextureView(context);
        videoView.setLayoutParams(new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
        root.addView(videoView);
        textureView = videoView;

        // Centered "Connecting…" status indicator
        TextView connectingText = new TextView(context);
        connectingText.setText("Connecting\u2026");
        connectingText.setTextColor(Color.parseColor("#CCFFFFFF"));
        connectingText.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        FrameLayout.LayoutParams statusParams = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER
        );
        connectingText.setLayoutParams(statusParams);
        root.addView(connectingText);
        statusView = connectingText;

        // Top-left live pill badge
        LinearLayout pill = new LinearLayout(context);
        pill.setOrientation(LinearLayout.HORIZONTAL);
        pill.setGravity(Gravity.CENTER_VERTICAL);
        pill.setPadding(dp(10), dp(5), dp(10), dp(5));
        GradientDrawable pillBg = new GradientDrawable();
        pillBg.setColor(Color.parseColor("#B30B0D10"));
        pillBg.setCornerRadius(dpFloat(999f));
        pill.setBackground(pillBg);
        FrameLayout.LayoutParams pillParams = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.START
        );
        pillParams.setMargins(dp(10), dp(10), dp(10), dp(10));
        pill.setLayoutParams(pillParams);

        // Red live dot
        View liveDot = new View(context);
        GradientDrawable dotBg = new GradientDrawable();
        dotBg.setShape(GradientDrawable.OVAL);
        dotBg.setColor(Color.parseColor("#FF453A"));
        liveDot.setBackground(dotBg);
        LinearLayout.LayoutParams dotParams = new LinearLayout.LayoutParams(dp(8), dp(8));
        dotParams.setMarginEnd(dp(6));
        liveDot.setLayoutParams(dotParams);
        pill.addView(liveDot);

        // Label text ("Doorbell")
        TextView titleView = new TextView(context);
        titleView.setText(label);
        titleView.setTextColor(Color.WHITE);
        titleView.setTypeface(Typeface.DEFAULT_BOLD);
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        titleView.setSingleLine(true);
        titleView.setEllipsize(TextUtils.TruncateAt.END);
        titleView.setMaxWidth(dp(170));
        pill.addView(titleView);
        labelView = titleView;

        // Subtle dismiss hint
        TextView hintView = new TextView(context);
        hintView.setText(" \u00B7 Back to close");
        hintView.setTextColor(Color.parseColor("#B3FFFFFF"));
        hintView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
        hintView.setSingleLine(true);
        pill.addView(hintView);

        root.addView(pill);

        // Subtle rounded border overlay so the 1.5dp rim stays visible over live video
        View borderOverlay = new View(context);
        GradientDrawable borderDrawable = new GradientDrawable();
        borderDrawable.setColor(Color.TRANSPARENT);
        borderDrawable.setCornerRadius(cornerRadiusPx);
        borderDrawable.setStroke(strokeWidthPx, Color.parseColor("#40FFFFFF"));
        borderOverlay.setBackground(borderDrawable);
        borderOverlay.setLayoutParams(new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
        root.addView(borderOverlay);

        return root;
    }

    private void runOnMain(@NonNull Runnable action) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            action.run();
        } else {
            mainHandler.post(action);
        }
    }

    private int dp(int value) {
        return Math.round(dpFloat(value));
    }

    private float dpFloat(float value) {
        return value * context.getResources().getDisplayMetrics().density;
    }
}
