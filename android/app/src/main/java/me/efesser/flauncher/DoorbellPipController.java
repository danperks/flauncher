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
import android.content.Intent;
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

import java.util.ArrayList;
import java.util.List;

/**
 * Displays a floating top-right Picture-in-Picture (PiP) live RTSP overlay
 * (either dual-feed Camera + Doorbell stack or single-feed Doorbell card)
 * on top of any foreground TV app without stealing focus or audio focus.
 *
 * Reads RTSP stream URLs and labels dynamically from FlutterSharedPreferences
 * ({@code flutter.camera_url}, {@code flutter.camera_label},
 * {@code flutter.doorbell_url}, {@code flutter.doorbell_label}) and releases
 * all Media3 / WindowManager resources as soon as the overlay is dismissed
 * or transitions into {@link FullScreenCameraActivity}.
 */
@OptIn(markerClass = UnstableApi.class)
public class DoorbellPipController {
    private static final String TAG = "DoorbellPipController";
    private static final String FLUTTER_PREFS_NAME = "FlutterSharedPreferences";
    private static final String KEY_CAMERA_URL = "flutter.camera_url";
    private static final String KEY_CAMERA_LABEL = "flutter.camera_label";
    private static final String KEY_DOORBELL_URL = "flutter.doorbell_url";
    private static final String KEY_DOORBELL_LABEL = "flutter.doorbell_label";

    public static final int DEFAULT_DURATION_SECONDS = 20;
    public static final int DEFAULT_DUAL_PIP_DURATION_SECONDS = 30;
    public static final int MIN_DURATION_SECONDS = 5;
    public static final int MAX_DURATION_SECONDS = 120;
    public static final String DEFAULT_CAMERA_LABEL = "Front Door";
    public static final String DEFAULT_LABEL = "Doorbell";
    public static final String STANDBY_MESSAGE = "Standby \u00B7 Battery mode";

    private static final int SINGLE_CARD_WIDTH_DP = 380;
    private static final int SINGLE_CARD_HEIGHT_DP = 214;
    private static final int DUAL_CARD_WIDTH_DP = 332;
    private static final int DUAL_CARD_HEIGHT_DP = 187;
    private static final int DUAL_CARD_GAP_DP = 10;

    private static final long RTSP_TIMEOUT_MS = 8000L;
    private static final long RECONNECT_DELAY_MS = 2000L;
    private static final long ENTER_ANIM_MS = 220L;
    private static final long EXIT_ANIM_MS = 180L;

    private static final int COLOR_BORDER_SELECTED = Color.parseColor("#FFFFFFFF");
    private static final int COLOR_BORDER_UNSELECTED = Color.parseColor("#38FFFFFF");
    private static final int COLOR_DOT_LIVE = Color.parseColor("#FF453A");
    private static final int COLOR_DOT_STANDBY = Color.parseColor("#8E8E93");

    private final Context context;
    private final WindowManager windowManager;
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private final List<FeedSlot> feedSlots = new ArrayList<>(2);

    private volatile boolean showing = false;
    private boolean dismissing = false;
    private boolean dualMode = false;
    private int selectedIndex = 0;
    private int activeDurationSeconds = DEFAULT_DURATION_SECONDS;

    @Nullable
    private LinearLayout overlayRoot;

    private final Runnable autoDismissRunnable = this::dismiss;

    public DoorbellPipController(@NonNull Context context) {
        this.context = context;
        this.windowManager = (WindowManager) context.getSystemService(Context.WINDOW_SERVICE);
    }

    public static int clampDurationSeconds(int seconds) {
        return Math.max(MIN_DURATION_SECONDS, Math.min(MAX_DURATION_SECONDS, seconds));
    }

    public static String sanitizeLabel(@Nullable String label) {
        return sanitizeLabel(label, DEFAULT_LABEL);
    }

    public static String sanitizeLabel(@Nullable String label, @NonNull String fallback) {
        if (label == null) {
            return fallback;
        }
        String trimmed = label.trim();
        return trimmed.isEmpty() ? fallback : trimmed;
    }

    public boolean isShowing() {
        return showing;
    }

    public boolean isCameraConfigured() {
        return !readCameraUrl().isEmpty();
    }

    public boolean isDoorbellConfigured() {
        return !readDoorbellUrl().isEmpty();
    }

    @NonNull
    private SharedPreferences getFlutterPrefs() {
        return context.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE);
    }

    @NonNull
    private String readCameraUrl() {
        String url = getFlutterPrefs().getString(KEY_CAMERA_URL, "");
        return url != null ? url.trim() : "";
    }

    @NonNull
    private String readCameraLabel() {
        return sanitizeLabel(getFlutterPrefs().getString(KEY_CAMERA_LABEL, null), DEFAULT_CAMERA_LABEL);
    }

    @NonNull
    private String readDoorbellUrl() {
        String url = getFlutterPrefs().getString(KEY_DOORBELL_URL, "");
        return url != null ? url.trim() : "";
    }

    @NonNull
    private String readDoorbellLabel() {
        return sanitizeLabel(getFlutterPrefs().getString(KEY_DOORBELL_LABEL, null), DEFAULT_LABEL);
    }

    /**
     * Backward-compatible doorbell trigger ({@code POST /doorbell?seconds=20}).
     * If {@code flutter.doorbell_url} is configured, opens the dual-feed stack
     * with the Doorbell card focused; otherwise falls back to the single
     * {@code flutter.camera_url} card.
     */
    public void show(@Nullable String label, int durationSeconds) {
        final int clampedSeconds = clampDurationSeconds(durationSeconds);
        runOnMain(() -> showDoorbellOnMain(label, clampedSeconds));
    }

    /**
     * Shows the stacked dual-feed PiP (Camera on top, Doorbell on bottom) with
     * Up/Down selection and OK full-screen launch, defaulting to 30 seconds.
     */
    public void showDualPip(int durationSeconds) {
        final int clampedSeconds = clampDurationSeconds(durationSeconds);
        runOnMain(() -> showDualOnMain(null, 0, clampedSeconds));
    }

    /**
     * Moves selection between visible PiP cards and resets the auto-dismiss timer.
     */
    public void moveSelection(int delta) {
        runOnMain(() -> moveSelectionOnMain(delta));
    }

    /**
     * Immediately tears down PiP ExoPlayers and overlay, then launches
     * {@link FullScreenCameraActivity} for the currently selected feed.
     */
    public void openSelectedFullscreen() {
        runOnMain(this::openSelectedFullscreenOnMain);
    }

    /**
     * Smoothly fades out and tears down the PiP overlay and ExoPlayers on the main thread.
     */
    public void dismiss() {
        runOnMain(this::dismissOnMain);
    }

    /**
     * Immediately removes any overlay and releases all ExoPlayers (used on service teardown).
     */
    public void destroy() {
        runOnMain(this::teardownImmediateOnMain);
    }

    private void showDoorbellOnMain(@Nullable String overrideLabel, int durationSeconds) {
        String doorbellUrl = readDoorbellUrl();
        if (!doorbellUrl.isEmpty()) {
            showDualOnMain(overrideLabel, 1, durationSeconds);
            return;
        }

        String cameraUrl = readCameraUrl();
        if (cameraUrl.isEmpty()) {
            Log.w(TAG, "Cannot show Doorbell PiP: flutter.camera_url and flutter.doorbell_url are not configured");
            return;
        }

        String resolvedLabel = sanitizeLabel(overrideLabel, DEFAULT_LABEL);
        List<FeedSpec> specs = new ArrayList<>(1);
        specs.add(new FeedSpec(resolvedLabel, cameraUrl));
        presentOverlayOnMain(specs, false, 0, durationSeconds);
    }

    private void showDualOnMain(@Nullable String doorbellOverrideLabel, int initialFocusIndex, int durationSeconds) {
        String cameraLabel = readCameraLabel();
        String cameraUrl = readCameraUrl();
        String doorbellLabel = (doorbellOverrideLabel != null && !doorbellOverrideLabel.trim().isEmpty())
                ? doorbellOverrideLabel.trim()
                : readDoorbellLabel();
        String doorbellUrl = readDoorbellUrl();

        List<FeedSpec> specs = new ArrayList<>(2);
        specs.add(new FeedSpec(cameraLabel, cameraUrl));
        specs.add(new FeedSpec(doorbellLabel, doorbellUrl));
        presentOverlayOnMain(specs, true, initialFocusIndex, durationSeconds);
    }

    private void presentOverlayOnMain(
            @NonNull List<FeedSpec> specs,
            boolean isDual,
            int initialFocusIndex,
            int durationSeconds
    ) {
        if (windowManager == null) {
            Log.e(TAG, "Cannot show PiP overlay: WindowManager unavailable");
            return;
        }

        activeDurationSeconds = durationSeconds;
        int clampedFocus = Math.max(0, Math.min(specs.size() - 1, initialFocusIndex));

        // If already visible in the same layout mode and not fading out, update in place.
        if (showing && !dismissing && overlayRoot != null && dualMode == isDual && feedSlots.size() == specs.size()) {
            for (int i = 0; i < specs.size(); i++) {
                FeedSpec spec = specs.get(i);
                feedSlots.get(i).updateFeed(spec.label, spec.url);
            }
            selectedIndex = clampedFocus;
            updateSelectionVisuals();
            scheduleAutoDismiss(durationSeconds);
            return;
        }

        if (overlayRoot != null) {
            teardownImmediateOnMain();
        }

        dismissing = false;
        dualMode = isDual;
        selectedIndex = clampedFocus;

        LinearLayout root = buildOverlayContainer(specs, isDual);
        WindowManager.LayoutParams params = buildLayoutParams();

        if (!addOverlayView(root, params)) {
            for (FeedSlot slot : feedSlots) {
                slot.releasePlayer();
            }
            feedSlots.clear();
            return;
        }

        overlayRoot = root;
        showing = true;
        updateSelectionVisuals();

        root.setAlpha(0f);
        root.setTranslationX(dp(24));
        root.animate()
                .alpha(1f)
                .translationX(0f)
                .setDuration(ENTER_ANIM_MS)
                .setInterpolator(new DecelerateInterpolator())
                .start();

        for (FeedSlot slot : feedSlots) {
            slot.startIfConfigured();
        }
        scheduleAutoDismiss(durationSeconds);
    }

    private void moveSelectionOnMain(int delta) {
        if (!showing || dismissing || feedSlots.isEmpty()) {
            return;
        }
        if (feedSlots.size() > 1 && delta != 0) {
            int next = Math.max(0, Math.min(feedSlots.size() - 1, selectedIndex + delta));
            if (next != selectedIndex) {
                selectedIndex = next;
                updateSelectionVisuals();
            }
        }
        scheduleAutoDismiss(activeDurationSeconds);
    }

    private void openSelectedFullscreenOnMain() {
        if (!showing || dismissing || feedSlots.isEmpty()) {
            return;
        }
        int idx = Math.max(0, Math.min(feedSlots.size() - 1, selectedIndex));
        FeedSlot selected = feedSlots.get(idx);
        String url = selected.url;
        String label = selected.label;

        // Release PiP ExoPlayers synchronously BEFORE launching FullScreenCameraActivity
        // so hardware decoders and RTSP sessions are freed first.
        teardownImmediateOnMain();

        Intent intent = new Intent(context, FullScreenCameraActivity.class);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        intent.putExtra(FullScreenCameraActivity.EXTRA_URL, url);
        intent.putExtra(FullScreenCameraActivity.EXTRA_LABEL, label);
        try {
            context.startActivity(intent);
        } catch (Exception e) {
            Log.e(TAG, "Failed to launch FullScreenCameraActivity", e);
        }
    }

    private void dismissOnMain() {
        mainHandler.removeCallbacks(autoDismissRunnable);

        if (!showing && overlayRoot == null) {
            return;
        }

        showing = false;
        if (dismissing) {
            return;
        }

        final LinearLayout root = overlayRoot;
        if (root == null) {
            releaseAllPlayers();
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
        showing = false;
        dismissing = false;
        dualMode = false;
        selectedIndex = 0;

        releaseAllPlayers();
        feedSlots.clear();

        if (overlayRoot != null) {
            overlayRoot.animate().cancel();
            try {
                if (windowManager != null) {
                    windowManager.removeViewImmediate(overlayRoot);
                }
            } catch (Exception e) {
                Log.w(TAG, "Error removing PiP overlay view", e);
            }
            overlayRoot = null;
        }
    }

    private void releaseAllPlayers() {
        for (FeedSlot slot : feedSlots) {
            slot.releasePlayer();
        }
    }

    private void updateSelectionVisuals() {
        for (int i = 0; i < feedSlots.size(); i++) {
            feedSlots.get(i).setSelected(i == selectedIndex);
        }
    }

    private void scheduleAutoDismiss(int durationSeconds) {
        mainHandler.removeCallbacks(autoDismissRunnable);
        mainHandler.postDelayed(autoDismissRunnable, durationSeconds * 1000L);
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
                WindowManager.LayoutParams.WRAP_CONTENT,
                WindowManager.LayoutParams.WRAP_CONTENT,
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
    private LinearLayout buildOverlayContainer(@NonNull List<FeedSpec> specs, boolean isDual) {
        LinearLayout container = new LinearLayout(context);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setGravity(Gravity.END);

        int cardW = dp(isDual ? DUAL_CARD_WIDTH_DP : SINGLE_CARD_WIDTH_DP);
        int cardH = dp(isDual ? DUAL_CARD_HEIGHT_DP : SINGLE_CARD_HEIGHT_DP);
        int gapPx = dp(DUAL_CARD_GAP_DP);

        for (int i = 0; i < specs.size(); i++) {
            FeedSpec spec = specs.get(i);
            FeedSlot slot = new FeedSlot(spec.label, spec.url, cardW, cardH);
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(cardW, cardH);
            if (i > 0) {
                lp.topMargin = gapPx;
            }
            container.addView(slot.cardView, lp);
            feedSlots.add(slot);
        }

        // Sleek footer hint pill below the card(s)
        TextView footerHint = new TextView(context);
        footerHint.setText(isDual
                ? "\u2195 Switch  \u00B7  OK \u00B7 Full screen  \u00B7  Back \u00B7 Close"
                : "OK \u00B7 Full screen  \u00B7  Back \u00B7 Close");
        footerHint.setTextColor(Color.parseColor("#D9FFFFFF"));
        footerHint.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11f);
        footerHint.setSingleLine(true);
        footerHint.setPadding(dp(12), dp(5), dp(12), dp(5));
        GradientDrawable hintBg = new GradientDrawable();
        hintBg.setColor(Color.parseColor("#CC0B0D10"));
        hintBg.setCornerRadius(dpFloat(999f));
        hintBg.setStroke(Math.max(1, dp(1)), Color.parseColor("#33FFFFFF"));
        footerHint.setBackground(hintBg);
        LinearLayout.LayoutParams hintLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT
        );
        hintLp.topMargin = dp(8);
        container.addView(footerHint, hintLp);

        return container;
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

    private static final class FeedSpec {
        final String label;
        final String url;

        FeedSpec(@NonNull String label, @NonNull String url) {
            this.label = label;
            this.url = url;
        }
    }

    private final class FeedSlot {
        final FrameLayout cardView;
        final TextureView textureView;
        final TextView labelView;
        final TextView statusView;
        final GradientDrawable dotDrawable;
        final GradientDrawable borderDrawable;
        final TextView selectedHintView;

        String label;
        String url;
        @Nullable
        ExoPlayer player;

        final Runnable reconnectRunnable = () -> {
            if (showing && !dismissing && !url.isEmpty()) {
                startPlayer(url);
            }
        };

        final Player.Listener playerListener = new Player.Listener() {
            @Override
            public void onRenderedFirstFrame() {
                if (statusView.getVisibility() == View.VISIBLE) {
                    statusView.animate()
                            .alpha(0f)
                            .setDuration(180L)
                            .withEndAction(() -> statusView.setVisibility(View.GONE))
                            .start();
                }
            }

            @Override
            public void onPlayerError(@NonNull PlaybackException error) {
                Log.w(TAG, "RTSP playback error (" + label + "): " + error.getErrorCodeName(), error);
                showStatus("Reconnecting\u2026");
                scheduleReconnect();
            }

            @Override
            public void onPlaybackStateChanged(int playbackState) {
                if (playbackState == Player.STATE_ENDED && showing && !dismissing) {
                    scheduleReconnect();
                }
            }
        };

        FeedSlot(@NonNull String initialLabel, @NonNull String initialUrl, int widthPx, int heightPx) {
            this.label = initialLabel;
            this.url = initialUrl;

            final float cornerRadiusPx = dpFloat(16f);

            cardView = new FrameLayout(context);
            GradientDrawable cardBg = new GradientDrawable();
            cardBg.setColor(Color.parseColor("#E6101216"));
            cardBg.setCornerRadius(cornerRadiusPx);
            cardView.setBackground(cardBg);
            cardView.setElevation(dpFloat(14f));
            cardView.setOutlineProvider(new ViewOutlineProvider() {
                @Override
                public void getOutline(View view, Outline outline) {
                    outline.setRoundRect(0, 0, view.getWidth(), view.getHeight(), cornerRadiusPx);
                }
            });
            cardView.setClipToOutline(true);

            // Full-bleed video surface
            textureView = new TextureView(context);
            textureView.setLayoutParams(new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
            ));
            cardView.addView(textureView);

            // Centered status indicator ("Connecting…" / "Reconnecting…" / "Standby · Battery mode")
            statusView = new TextView(context);
            statusView.setTextColor(Color.parseColor("#CCFFFFFF"));
            statusView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f);
            statusView.setGravity(Gravity.CENTER);
            statusView.setPadding(dp(12), 0, dp(12), 0);
            FrameLayout.LayoutParams statusParams = new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    Gravity.CENTER
            );
            statusView.setLayoutParams(statusParams);
            cardView.addView(statusView);

            // Top-left live pill badge
            LinearLayout pill = new LinearLayout(context);
            pill.setOrientation(LinearLayout.HORIZONTAL);
            pill.setGravity(Gravity.CENTER_VERTICAL);
            pill.setPadding(dp(9), dp(4), dp(10), dp(4));
            GradientDrawable pillBg = new GradientDrawable();
            pillBg.setColor(Color.parseColor("#B30B0D10"));
            pillBg.setCornerRadius(dpFloat(999f));
            pill.setBackground(pillBg);
            FrameLayout.LayoutParams pillParams = new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    Gravity.TOP | Gravity.START
            );
            pillParams.setMargins(dp(9), dp(9), dp(9), dp(9));
            pill.setLayoutParams(pillParams);

            View liveDot = new View(context);
            dotDrawable = new GradientDrawable();
            dotDrawable.setShape(GradientDrawable.OVAL);
            dotDrawable.setColor(initialUrl.isEmpty() ? COLOR_DOT_STANDBY : COLOR_DOT_LIVE);
            liveDot.setBackground(dotDrawable);
            LinearLayout.LayoutParams dotParams = new LinearLayout.LayoutParams(dp(7), dp(7));
            dotParams.setMarginEnd(dp(6));
            liveDot.setLayoutParams(dotParams);
            pill.addView(liveDot);

            labelView = new TextView(context);
            labelView.setText(initialLabel);
            labelView.setTextColor(Color.WHITE);
            labelView.setTypeface(Typeface.DEFAULT_BOLD);
            labelView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f);
            labelView.setSingleLine(true);
            labelView.setEllipsize(TextUtils.TruncateAt.END);
            labelView.setMaxWidth(Math.max(dp(140), widthPx - dp(64)));
            pill.addView(labelView);

            cardView.addView(pill);

            // Bottom-right focus badge on the selected card
            selectedHintView = new TextView(context);
            selectedHintView.setText("OK \u00B7 Full screen");
            selectedHintView.setTextColor(Color.WHITE);
            selectedHintView.setTypeface(Typeface.DEFAULT_BOLD);
            selectedHintView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 10.5f);
            selectedHintView.setPadding(dp(8), dp(3), dp(8), dp(3));
            GradientDrawable selectedBadgeBg = new GradientDrawable();
            selectedBadgeBg.setColor(Color.parseColor("#CC0B0D10"));
            selectedBadgeBg.setCornerRadius(dpFloat(999f));
            selectedHintView.setBackground(selectedBadgeBg);
            FrameLayout.LayoutParams badgeParams = new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    Gravity.BOTTOM | Gravity.END
            );
            badgeParams.setMargins(dp(9), dp(9), dp(9), dp(9));
            selectedHintView.setLayoutParams(badgeParams);
            selectedHintView.setVisibility(View.GONE);
            cardView.addView(selectedHintView);

            // Border overlay so focus ring stays crisp over live video
            View borderOverlay = new View(context);
            borderDrawable = new GradientDrawable();
            borderDrawable.setColor(Color.TRANSPARENT);
            borderDrawable.setCornerRadius(cornerRadiusPx);
            borderDrawable.setStroke(Math.max(1, Math.round(dpFloat(1.2f))), COLOR_BORDER_UNSELECTED);
            borderOverlay.setBackground(borderDrawable);
            borderOverlay.setLayoutParams(new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT
            ));
            cardView.addView(borderOverlay);

            applyIdleOrConnectingUi();
        }

        void setSelected(boolean selected) {
            int strokePx = selected
                    ? Math.max(2, Math.round(dpFloat(2.5f)))
                    : Math.max(1, Math.round(dpFloat(1.2f)));
            borderDrawable.setStroke(strokePx, selected ? COLOR_BORDER_SELECTED : COLOR_BORDER_UNSELECTED);
            selectedHintView.setVisibility(selected ? View.VISIBLE : View.GONE);
        }

        void updateFeed(@NonNull String newLabel, @NonNull String newUrl) {
            this.label = newLabel;
            labelView.setText(newLabel);
            if (!newUrl.equals(this.url)) {
                this.url = newUrl;
                releasePlayer();
                applyIdleOrConnectingUi();
                startIfConfigured();
            }
        }

        void startIfConfigured() {
            if (url.isEmpty()) {
                applyIdleOrConnectingUi();
                return;
            }
            startPlayer(url);
        }

        private void applyIdleOrConnectingUi() {
            if (url.isEmpty()) {
                dotDrawable.setColor(COLOR_DOT_STANDBY);
                textureView.setVisibility(View.INVISIBLE);
                showStatus(STANDBY_MESSAGE);
            } else {
                dotDrawable.setColor(COLOR_DOT_LIVE);
                textureView.setVisibility(View.VISIBLE);
                showStatus("Connecting\u2026");
            }
        }

        private void showStatus(@NonNull String message) {
            statusView.animate().cancel();
            statusView.setText(message);
            statusView.setAlpha(1f);
            statusView.setVisibility(View.VISIBLE);
        }

        private void scheduleReconnect() {
            if (!showing || dismissing || url.isEmpty()) {
                return;
            }
            mainHandler.removeCallbacks(reconnectRunnable);
            mainHandler.postDelayed(reconnectRunnable, RECONNECT_DELAY_MS);
        }

        private void startPlayer(@NonNull String streamUrl) {
            mainHandler.removeCallbacks(reconnectRunnable);
            releasePlayer();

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

                RtspMediaSource mediaSource = rtspFactory.createMediaSource(MediaItem.fromUri(streamUrl));
                exoPlayer.setMediaSource(mediaSource);
                exoPlayer.setPlayWhenReady(true);
                exoPlayer.prepare();
                player = exoPlayer;
            } catch (Exception e) {
                Log.e(TAG, "Failed to start RTSP ExoPlayer (" + label + ")", e);
                showStatus("Reconnecting\u2026");
                scheduleReconnect();
            }
        }

        void releasePlayer() {
            mainHandler.removeCallbacks(reconnectRunnable);
            if (player != null) {
                try {
                    player.removeListener(playerListener);
                    player.clearVideoTextureView(textureView);
                    player.stop();
                    player.release();
                } catch (Exception e) {
                    Log.w(TAG, "Error releasing ExoPlayer (" + label + ")", e);
                }
                player = null;
            }
        }
    }
}
