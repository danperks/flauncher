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

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.util.Log;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.KeyEvent;
import android.view.TextureView;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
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
import androidx.media3.common.VideoSize;
import androidx.media3.common.util.UnstableApi;
import androidx.media3.exoplayer.DefaultLoadControl;
import androidx.media3.exoplayer.DefaultRenderersFactory;
import androidx.media3.exoplayer.ExoPlayer;
import androidx.media3.exoplayer.rtsp.RtspMediaSource;
import androidx.media3.exoplayer.trackselection.DefaultTrackSelector;

import java.lang.ref.WeakReference;
import java.util.HashSet;
import java.util.Set;

/**
 * Full-screen isolated RTSP camera viewer launched from the floating PiP overlay.
 * Declared with {@code taskAffinity=""}, {@code excludeFromRecents="true"}, and
 * {@code launchMode="singleInstance"} so dismissing returns directly to the
 * previous foreground TV app without disrupting its task stack.
 */
@OptIn(markerClass = UnstableApi.class)
public class FullScreenCameraActivity extends Activity {
    private static final String TAG = "FullScreenCamera";

    public static final String EXTRA_URL = "url";
    public static final String EXTRA_LABEL = "label";

    private static final long RTSP_TIMEOUT_MS = 8000L;
    private static final long RECONNECT_DELAY_MS = 2000L;
    private static final float DEFAULT_ASPECT_RATIO = 16f / 9f;

    private static final int COLOR_DOT_PLAYING = Color.parseColor("#4ADE80");
    private static final int COLOR_DOT_CONNECTING = Color.parseColor("#FBBF24");
    private static final int COLOR_DOT_ERROR = Color.parseColor("#F87171");
    private static final int COLOR_DOT_STANDBY = Color.parseColor("#9CA3AF");

    private static volatile WeakReference<FullScreenCameraActivity> activeRef = new WeakReference<>(null);

    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final Set<Integer> pressedCloseKeys = new HashSet<>();

    private FrameLayout rootLayout;
    private TextureView textureView;
    private TextView labelView;
    private TextView statusView;
    private GradientDrawable statusDotDrawable;

    @Nullable
    private ExoPlayer player;
    private String streamUrl = "";
    private String streamLabel = DoorbellPipController.DEFAULT_CAMERA_LABEL;
    private float videoAspectRatio = DEFAULT_ASPECT_RATIO;
    private boolean started = false;

    private final Runnable reconnectRunnable = () -> {
        if (started && !isFinishing() && !streamUrl.isEmpty()) {
            startPlayer(streamUrl);
        }
    };

    private final Player.Listener playerListener = new Player.Listener() {
        @Override
        public void onRenderedFirstFrame() {
            setStatusDotColor(COLOR_DOT_PLAYING);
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
        public void onVideoSizeChanged(@NonNull VideoSize videoSize) {
            if (videoSize.width > 0 && videoSize.height > 0) {
                float pixelRatio = videoSize.pixelWidthHeightRatio > 0f
                        ? videoSize.pixelWidthHeightRatio
                        : 1f;
                float ratio = (videoSize.width * pixelRatio) / videoSize.height;
                if (ratio > 0.2f && ratio < 5f) {
                    videoAspectRatio = ratio;
                    if (rootLayout != null) {
                        updateTextureLayout(rootLayout.getWidth(), rootLayout.getHeight());
                    }
                }
            }
        }

        @Override
        public void onPlayerError(@NonNull PlaybackException error) {
            Log.w(TAG, "Full-screen RTSP playback error: " + error.getErrorCodeName(), error);
            setStatusDotColor(COLOR_DOT_ERROR);
            showStatusText("Reconnecting\u2026");
            scheduleReconnect();
        }

        @Override
        public void onPlaybackStateChanged(int playbackState) {
            if (playbackState == Player.STATE_ENDED && started && !isFinishing()) {
                setStatusDotColor(COLOR_DOT_ERROR);
                showStatusText("Reconnecting\u2026");
                scheduleReconnect();
            }
        }
    };

    public static boolean isOpen() {
        FullScreenCameraActivity activity = activeRef.get();
        return activity != null && !activity.isFinishing() && !activity.isDestroyed();
    }

    public static boolean closeIfOpen() {
        FullScreenCameraActivity activity = activeRef.get();
        if (activity != null && !activity.isFinishing() && !activity.isDestroyed()) {
            activity.runOnUiThread(activity::finish);
            return true;
        }
        return false;
    }

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        activeRef = new WeakReference<>(this);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        buildUi();
        applyIntentExtras(getIntent());
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        activeRef = new WeakReference<>(this);
        pressedCloseKeys.clear();
        applyIntentExtras(intent);
        if (started) {
            startOrStandby();
        }
    }

    @Override
    protected void onStart() {
        super.onStart();
        started = true;
        startOrStandby();
    }

    @Override
    protected void onStop() {
        started = false;
        pressedCloseKeys.clear();
        mainHandler.removeCallbacks(reconnectRunnable);
        releasePlayer();
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        started = false;
        mainHandler.removeCallbacks(reconnectRunnable);
        releasePlayer();
        if (activeRef.get() == this) {
            activeRef = new WeakReference<>(null);
        }
        super.onDestroy();
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent event) {
        if (event != null) {
            int keyCode = event.getKeyCode();
            if (isCloseKey(keyCode)) {
                int action = event.getAction();
                if (action == KeyEvent.ACTION_DOWN) {
                    if (event.getRepeatCount() == 0) {
                        pressedCloseKeys.add(keyCode);
                    }
                    return true;
                } else if (action == KeyEvent.ACTION_UP) {
                    if (pressedCloseKeys.remove(keyCode)) {
                        finish();
                    }
                    return true;
                }
                return true;
            }
        }
        return super.dispatchKeyEvent(event);
    }

    private static boolean isCloseKey(int keyCode) {
        return keyCode == KeyEvent.KEYCODE_BACK
                || keyCode == KeyEvent.KEYCODE_ESCAPE
                || keyCode == KeyEvent.KEYCODE_DPAD_CENTER
                || keyCode == KeyEvent.KEYCODE_ENTER
                || keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER
                || keyCode == KeyEvent.KEYCODE_BUTTON_A
                || keyCode == KeyEvent.KEYCODE_BUTTON_B
                || keyCode == KeyEvent.KEYCODE_MACRO_1
                || keyCode == KeyEvent.KEYCODE_TV;
    }

    private void applyIntentExtras(@Nullable Intent intent) {
        String rawUrl = intent != null ? intent.getStringExtra(EXTRA_URL) : null;
        String rawLabel = intent != null ? intent.getStringExtra(EXTRA_LABEL) : null;

        streamUrl = rawUrl != null ? rawUrl.trim() : "";
        String trimmedLabel = rawLabel != null ? rawLabel.trim() : "";
        streamLabel = trimmedLabel.isEmpty() ? DoorbellPipController.DEFAULT_CAMERA_LABEL : trimmedLabel;
        videoAspectRatio = DEFAULT_ASPECT_RATIO;

        if (labelView != null) {
            labelView.setText(streamLabel);
        }
        if (rootLayout != null) {
            updateTextureLayout(rootLayout.getWidth(), rootLayout.getHeight());
        }
    }

    private void startOrStandby() {
        mainHandler.removeCallbacks(reconnectRunnable);
        releasePlayer();

        if (streamUrl.isEmpty()) {
            if (textureView != null) {
                textureView.setVisibility(View.INVISIBLE);
            }
            setStatusDotColor(COLOR_DOT_STANDBY);
            showStatusText(DoorbellPipController.STANDBY_MESSAGE);
            return;
        }

        if (textureView != null) {
            textureView.setVisibility(View.VISIBLE);
        }
        setStatusDotColor(COLOR_DOT_CONNECTING);
        showStatusText("Connecting\u2026");
        startPlayer(streamUrl);
    }

    private void scheduleReconnect() {
        if (!started || isFinishing() || streamUrl.isEmpty()) {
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
            DefaultRenderersFactory renderersFactory = new DefaultRenderersFactory(this)
                    .setEnableDecoderFallback(true);

            DefaultLoadControl loadControl = new DefaultLoadControl.Builder()
                    .setBufferDurationsMs(500, 1500, 250, 500)
                    .build();

            DefaultTrackSelector trackSelector = new DefaultTrackSelector(this);
            trackSelector.setParameters(
                    trackSelector.buildUponParameters()
                            .setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, true)
            );

            ExoPlayer exoPlayer = new ExoPlayer.Builder(this, renderersFactory)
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
            Log.e(TAG, "Failed to start full-screen RTSP ExoPlayer", e);
            setStatusDotColor(COLOR_DOT_ERROR);
            showStatusText("Reconnecting\u2026");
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
                Log.w(TAG, "Error releasing full-screen ExoPlayer", e);
            }
            player = null;
        }
    }

    private void buildUi() {
        rootLayout = new FrameLayout(this);
        rootLayout.setBackgroundColor(Color.BLACK);
        rootLayout.setLayoutParams(new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT
        ));
        rootLayout.setOnClickListener(v -> finish());
        rootLayout.addOnLayoutChangeListener((v, left, top, right, bottom, ol, ot, or, ob) ->
                updateTextureLayout(right - left, bottom - top));

        // 16:9-fit centered video TextureView
        textureView = new TextureView(this);
        FrameLayout.LayoutParams texParams = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
                Gravity.CENTER
        );
        textureView.setLayoutParams(texParams);
        rootLayout.addView(textureView);

        // Centered connecting / reconnecting / standby indicator
        statusView = new TextView(this);
        statusView.setText("Connecting\u2026");
        statusView.setTextColor(Color.parseColor("#CCFFFFFF"));
        statusView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f);
        statusView.setGravity(Gravity.CENTER);
        FrameLayout.LayoutParams statusParams = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER
        );
        statusView.setLayoutParams(statusParams);
        rootLayout.addView(statusView);

        // Top-left status dot + label pill
        LinearLayout topPill = new LinearLayout(this);
        topPill.setOrientation(LinearLayout.HORIZONTAL);
        topPill.setGravity(Gravity.CENTER_VERTICAL);
        topPill.setPadding(dp(12), dp(6), dp(14), dp(6));
        GradientDrawable topPillBg = new GradientDrawable();
        topPillBg.setColor(Color.parseColor("#B30B0D10"));
        topPillBg.setCornerRadius(dpFloat(999f));
        topPillBg.setStroke(Math.max(1, dp(1)), Color.parseColor("#2EFFFFFF"));
        topPill.setBackground(topPillBg);
        FrameLayout.LayoutParams topPillParams = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP | Gravity.START
        );
        topPillParams.setMargins(dp(28), dp(24), dp(28), dp(24));
        topPill.setLayoutParams(topPillParams);

        View dotView = new View(this);
        statusDotDrawable = new GradientDrawable();
        statusDotDrawable.setShape(GradientDrawable.OVAL);
        statusDotDrawable.setColor(COLOR_DOT_CONNECTING);
        dotView.setBackground(statusDotDrawable);
        LinearLayout.LayoutParams dotParams = new LinearLayout.LayoutParams(dp(9), dp(9));
        dotParams.setMarginEnd(dp(8));
        dotView.setLayoutParams(dotParams);
        topPill.addView(dotView);

        labelView = new TextView(this);
        labelView.setText(streamLabel);
        labelView.setTextColor(Color.WHITE);
        labelView.setTypeface(Typeface.DEFAULT_BOLD);
        labelView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15f);
        labelView.setSingleLine(true);
        labelView.setEllipsize(TextUtils.TruncateAt.END);
        labelView.setMaxWidth(dp(360));
        topPill.addView(labelView);
        rootLayout.addView(topPill);

        // Bottom close hint pill
        TextView hintPill = new TextView(this);
        hintPill.setText("Press Back or OK to close");
        hintPill.setTextColor(Color.parseColor("#CCFFFFFF"));
        hintPill.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        hintPill.setPadding(dp(16), dp(7), dp(16), dp(7));
        GradientDrawable hintBg = new GradientDrawable();
        hintBg.setColor(Color.parseColor("#8C000000"));
        hintBg.setCornerRadius(dpFloat(999f));
        hintBg.setStroke(Math.max(1, dp(1)), Color.parseColor("#24FFFFFF"));
        hintPill.setBackground(hintBg);
        FrameLayout.LayoutParams hintParams = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL
        );
        hintParams.setMargins(dp(20), dp(20), dp(20), dp(22));
        hintPill.setLayoutParams(hintParams);
        rootLayout.addView(hintPill);

        setContentView(rootLayout);
    }

    private void updateTextureLayout(int containerW, int containerH) {
        if (textureView == null || containerW <= 0 || containerH <= 0) {
            return;
        }
        float containerAspect = (float) containerW / (float) containerH;
        int targetW;
        int targetH;
        if (containerAspect > videoAspectRatio) {
            targetH = containerH;
            targetW = Math.max(1, Math.round(containerH * videoAspectRatio));
        } else {
            targetW = containerW;
            targetH = Math.max(1, Math.round(containerW / videoAspectRatio));
        }
        ViewGroup.LayoutParams lp = textureView.getLayoutParams();
        if (lp.width != targetW || lp.height != targetH) {
            lp.width = targetW;
            lp.height = targetH;
            textureView.setLayoutParams(lp);
        }
    }

    private void showStatusText(@NonNull String text) {
        if (statusView == null) {
            return;
        }
        statusView.animate().cancel();
        statusView.setText(text);
        statusView.setAlpha(1f);
        statusView.setVisibility(View.VISIBLE);
    }

    private void setStatusDotColor(int color) {
        if (statusDotDrawable != null) {
            statusDotDrawable.setColor(color);
        }
    }

    private int dp(int value) {
        return Math.round(dpFloat(value));
    }

    private float dpFloat(float value) {
        return value * getResources().getDisplayMetrics().density;
    }
}
