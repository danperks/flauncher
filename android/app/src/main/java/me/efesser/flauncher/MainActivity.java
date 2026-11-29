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

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.*;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.drawable.BitmapDrawable;
import android.graphics.drawable.Drawable;
import android.net.ConnectivityManager;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.speech.RecognizerIntent;
import android.util.Pair;

import androidx.annotation.NonNull;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.EventChannel;
import io.flutter.plugin.common.MethodChannel;

import java.io.ByteArrayOutputStream;
import java.io.Serializable;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletionService;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorCompletionService;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

public class MainActivity extends FlutterActivity
{
    private final String METHOD_CHANNEL = "me.efesser.flauncher/method";
    private final String APPS_EVENT_CHANNEL = "me.efesser.flauncher/event_apps";
    private final String NETWORK_EVENT_CHANNEL = "me.efesser.flauncher/event_network";

    private static final int VOICE_SEARCH_REQUEST_CODE = 4201;
    private static final String KATNISS_PACKAGE = "com.google.android.katniss";
    private static final int MAX_BANNER_WIDTH = 320;
    private static final int MAX_ICON_WIDTH = 256;

    private final ConcurrentHashMap<String, byte[]> bannerCache = new ConcurrentHashMap<>();
    private final ConcurrentHashMap<String, byte[]> iconCache = new ConcurrentHashMap<>();
    private ExecutorService backgroundExecutor;

    private MethodChannel methodChannel;
    private MethodChannel.Result pendingVoiceSearchResult;
    private RtspPlayerManager rtspPlayerManager;
    private MediaSessionHelper mediaSessionHelper;
    private CameraConfigReceiver dynamicCameraConfigReceiver;

    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine)
    {
        super.configureFlutterEngine(flutterEngine);

        backgroundExecutor = Executors.newFixedThreadPool(4);

        BinaryMessenger messenger = flutterEngine.getDartExecutor().getBinaryMessenger();

        rtspPlayerManager = new RtspPlayerManager(this, messenger, flutterEngine.getRenderer());
        mediaSessionHelper = new MediaSessionHelper(this, messenger);

        methodChannel = new MethodChannel(messenger, METHOD_CHANNEL);
        methodChannel.setMethodCallHandler((call, result) -> {
            switch (call.method)
            {
                case "getApplications" -> runInBackground(result, this::getApplications);
                case "getApplicationBanner" -> runInBackground(result, () -> getApplicationBanner(call.arguments()));
                case "getApplicationIcon" -> runInBackground(result, () -> getApplicationIcon(call.arguments()));
                case "applicationExists" -> result.success(applicationExists(call.arguments()));
                case "launchActivityFromAction" -> result.success(launchActivityFromAction(call.arguments()));
                case "launchApp" -> result.success(launchApp(call.arguments()));
                case "openSettings" -> result.success(openSettings());
                case "openAppInfo" -> result.success(openAppInfo(call.arguments()));
                case "uninstallApp" -> result.success(uninstallApp(call.arguments()));
                case "isDefaultLauncher" -> result.success(isDefaultLauncher());
                case "checkForGetContentAvailability" -> result.success(checkForGetContentAvailability());
                case "startAmbientMode" -> result.success(startAmbientMode());
                case "getActiveNetworkInformation" -> result.success(getActiveNetworkInformation());
                case "hasTvListingsPermission" -> result.success(hasTvListingsPermission());
                case "requestTvListingsPermission" -> result.success(requestTvListingsPermission());
                case "getTvChannels" -> runInBackground(result, () -> TvProviderUtils.getChannels(this));
                case "getTvPreviewPrograms" -> runInBackground(result, () -> TvProviderUtils.getPreviewPrograms(this));
                case "getTvWatchNextPrograms" -> runInBackground(result, () -> TvProviderUtils.getWatchNextPrograms(this));
                case "getUriBytes" -> runInBackground(result, () -> TvProviderUtils.readUriBytes(this, call.arguments()));
                case "launchIntentUri" -> result.success(launchIntentUri(call.argument("intentUri"), call.argument("packageName")));
                case "startVoiceSearch" -> startVoiceSearch(result);
                default -> throw new IllegalArgumentException();
            }
        });

        new EventChannel(messenger, APPS_EVENT_CHANNEL).setStreamHandler(
                new LauncherAppsEventStreamHandler(this));

        new EventChannel(messenger, NETWORK_EVENT_CHANNEL).setStreamHandler(
                new NetworkEventStreamHandler(this));

        CameraConfigReceiver.setListener(() -> runOnUiThread(() -> {
            if (methodChannel != null) {
                methodChannel.invokeMethod("onCameraConfigChanged", null);
            }
        }));

        dynamicCameraConfigReceiver = new CameraConfigReceiver();
        IntentFilter cameraFilter = new IntentFilter(CameraConfigReceiver.ACTION_SET_CAMERA);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(dynamicCameraConfigReceiver, cameraFilter, Context.RECEIVER_EXPORTED);
        } else {
            registerReceiver(dynamicCameraConfigReceiver, cameraFilter);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (rtspPlayerManager != null) {
            rtspPlayerManager.setHostPaused(false);
        }
        if (mediaSessionHelper != null) {
            mediaSessionHelper.refresh();
        }
    }

    @Override
    protected void onPause() {
        if (rtspPlayerManager != null) {
            rtspPlayerManager.setHostPaused(true);
        }
        super.onPause();
    }

    @Override
    protected void onStop() {
        if (rtspPlayerManager != null) {
            rtspPlayerManager.setHostPaused(true);
        }
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        pendingVoiceSearchResult = null;
        CameraConfigReceiver.setListener(null);
        if (rtspPlayerManager != null) {
            rtspPlayerManager.disposeAll();
            rtspPlayerManager = null;
        }
        if (mediaSessionHelper != null) {
            mediaSessionHelper.dispose();
            mediaSessionHelper = null;
        }
        if (dynamicCameraConfigReceiver != null) {
            try {
                unregisterReceiver(dynamicCameraConfigReceiver);
            } catch (IllegalArgumentException ignored) { }
            dynamicCameraConfigReceiver = null;
        }
        if (backgroundExecutor != null) {
            backgroundExecutor.shutdownNow();
            backgroundExecutor = null;
        }
        bannerCache.clear();
        iconCache.clear();
        super.onDestroy();
    }

    private List<Map<String, Serializable>> getApplications() {
        ExecutorService executor = Executors.newFixedThreadPool(4);
        CompletionService<Pair<Boolean, List<ResolveInfo>>> queryIntentActivitiesCompletionService =
                new ExecutorCompletionService<>(executor);
        queryIntentActivitiesCompletionService.submit(() ->
                Pair.create(false, queryIntentActivities(false)));
        queryIntentActivitiesCompletionService.submit(() ->
                Pair.create(true, queryIntentActivities(true)));
        List<ResolveInfo> tvActivitiesInfo = null;
        List<ResolveInfo> nonTvActivitiesInfo = null;

        int completed = 0;
        while (completed < 2) {
            try {
                var activitiesInfo = queryIntentActivitiesCompletionService.take().get();

                if (!activitiesInfo.first) {
                    tvActivitiesInfo = activitiesInfo.second;
                }
                else {
                    nonTvActivitiesInfo = activitiesInfo.second;
                }
            } catch (InterruptedException | ExecutionException ignored) { }
            finally {
                completed += 1;
            }
        }

        CompletionService<Map<String, Serializable>> completionService = new ExecutorCompletionService<>(executor);

        List<Map<String, Serializable>> applications = new ArrayList<>(
                tvActivitiesInfo.size() + nonTvActivitiesInfo.size());

        boolean settingsPresent = false;
        int appCount = 0;
        for (ResolveInfo tvActivityInfo : tvActivitiesInfo) {
            if (!settingsPresent) {
                settingsPresent = tvActivityInfo.activityInfo.packageName.equals("com.android.tv.settings");
            }

            completionService.submit(() -> buildAppMap(tvActivityInfo.activityInfo, false, null));
            appCount += 1;
        }

        for (ResolveInfo nonTvActivityInfo : nonTvActivitiesInfo) {
            boolean nonDuplicate = true;

            if (!settingsPresent) {
                settingsPresent = nonTvActivityInfo.activityInfo.packageName.equals("com.android.settings");
            }

            for (ResolveInfo tvActivityInfo : tvActivitiesInfo) {
                if (tvActivityInfo.activityInfo.packageName.equals(nonTvActivityInfo.activityInfo.packageName)) {
                    nonDuplicate = false;
                    break;
                }
            }

            if (nonDuplicate) {
                appCount += 1;
                completionService.submit(() -> buildAppMap(nonTvActivityInfo.activityInfo, true, null));
            }
        }

        while (appCount > 0) {
            try {
                Future<Map<String, Serializable>> appMap = completionService.take();
                applications.add(appMap.get());
            } catch (InterruptedException | ExecutionException ignored) {
            } finally {
                appCount -= 1;
            }
        }

        executor.shutdown();

        if (!settingsPresent) {
            PackageManager packageManager = getPackageManager();
            Intent settingsIntent = new Intent(Settings.ACTION_SETTINGS);
            ActivityInfo activityInfo = settingsIntent.resolveActivityInfo(packageManager, 0);

            if (activityInfo != null) {
                applications.add(buildAppMap(activityInfo, false, Settings.ACTION_SETTINGS));
            }
        }

        return applications;
    }

    public Map<String, Serializable> getApplication(String packageName) {
        Map<String, Serializable> map = Map.of();
        PackageManager packageManager = getPackageManager();
        Intent intent = packageManager.getLeanbackLaunchIntentForPackage(packageName);

        if (intent == null) {
            intent = packageManager.getLaunchIntentForPackage(packageName);
        }

        if (intent != null) {
            ActivityInfo activityInfo = intent.resolveActivityInfo(getPackageManager(), 0);

            if (activityInfo != null) {
                map = buildAppMap(activityInfo, false, null);
            }
        }

        return map;
    }

    public void invalidatePackageImageCache(String packageName) {
        if (packageName != null) {
            bannerCache.remove(packageName);
            iconCache.remove(packageName);
        }
    }

    private byte[] getApplicationBanner(String packageName) {
        if (packageName == null) {
            return new byte[0];
        }
        byte[] cached = bannerCache.get(packageName);
        if (cached != null) {
            return cached;
        }

        byte[] imageBytes = new byte[0];

        PackageManager packageManager = getPackageManager();
        try {
            ApplicationInfo info = packageManager.getApplicationInfo(packageName, 0);
            Drawable drawable = info.loadBanner(packageManager);

            if (drawable != null) {
                imageBytes = drawableToByteArray(drawable, MAX_BANNER_WIDTH);
            }
        } catch (PackageManager.NameNotFoundException ignored) { }

        bannerCache.put(packageName, imageBytes);
        return imageBytes;
    }

    private byte[] getApplicationIcon(String packageName) {
        if (packageName == null) {
            return new byte[0];
        }
        byte[] cached = iconCache.get(packageName);
        if (cached != null) {
            return cached;
        }

        byte[] imageBytes = new byte[0];

        PackageManager packageManager = getPackageManager();
        try {
            ApplicationInfo info = packageManager.getApplicationInfo(packageName, 0);
            Drawable drawable = info.loadIcon(packageManager);

            if (drawable != null) {
                imageBytes = drawableToByteArray(drawable, MAX_ICON_WIDTH);
            }
        } catch (PackageManager.NameNotFoundException ignored) { }

        iconCache.put(packageName, imageBytes);
        return imageBytes;
    }

    private boolean applicationExists(String packageName) {
        int flags;

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            flags = PackageManager.MATCH_UNINSTALLED_PACKAGES;
        } else {
            flags = PackageManager.GET_UNINSTALLED_PACKAGES;
        }

        try {
            getPackageManager().getApplicationInfo(packageName, flags);
            return true;
        } catch (PackageManager.NameNotFoundException ignored) {
            return false;
        }
    }

    private List<ResolveInfo> queryIntentActivities(boolean sideloaded) {
        String category;
        if (sideloaded) {
            category = Intent.CATEGORY_LAUNCHER;
        }
        else {
            category = Intent.CATEGORY_LEANBACK_LAUNCHER;
        }

        // NOTE: Would be nice to query the applications that match *either* of the above categories
        // but from the addCategory function documentation, it says that it will "use activities
        // that provide *all* the requested categories"
        Intent intent = new Intent(Intent.ACTION_MAIN)
                .addCategory(category);

        return getPackageManager()
                .queryIntentActivities(intent, 0);
    }

    private Map<String, Serializable> buildAppMap(ActivityInfo activityInfo, boolean sideloaded, String action) {
        PackageManager packageManager = getPackageManager();

        String  applicationName = activityInfo.loadLabel(packageManager).toString(),
                applicationVersionName = "";
        try {
            applicationVersionName = packageManager.getPackageInfo(activityInfo.packageName, 0).versionName;
        }
        catch (PackageManager.NameNotFoundException ignored) { }

        Map<String, Serializable> appMap = new HashMap<>();
        appMap.put("name", applicationName);
        appMap.put("packageName", activityInfo.packageName);
        appMap.put("version", applicationVersionName);
        appMap.put("sideloaded", sideloaded);

        if (action != null) {
            appMap.put("action", action);
        }
        return appMap;
    }

    private boolean launchActivityFromAction(String action) {
        return tryStartActivity(new Intent(action));
    }

    private boolean launchApp(String packageName) {
        PackageManager packageManager = getPackageManager();
        Intent intent = packageManager.getLeanbackLaunchIntentForPackage(packageName);

        if (intent == null) {
            intent = packageManager.getLaunchIntentForPackage(packageName);
        }

        return tryStartActivity(intent);
    }

    private boolean openSettings() {
        return launchActivityFromAction(Settings.ACTION_SETTINGS);
    }

    private boolean openAppInfo(String packageName) {
        Intent intent = new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                .setData(Uri.fromParts("package", packageName, null));

        return tryStartActivity(intent);
    }

    private boolean uninstallApp(String packageName) {
        Intent intent = new Intent(Intent.ACTION_DELETE)
                .setData(Uri.fromParts("package", packageName, null));

        return tryStartActivity(intent);
    }

    private boolean checkForGetContentAvailability() {
        List<ResolveInfo> intentActivities = getPackageManager().queryIntentActivities(
                new Intent(Intent.ACTION_GET_CONTENT, null).setTypeAndNormalize("image/*"),
                0);

        return !intentActivities.isEmpty();
    }

    private boolean isDefaultLauncher() {
        Intent intent = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME);
        ResolveInfo defaultLauncher = getPackageManager().resolveActivity(intent, 0);

        if (defaultLauncher != null
                && defaultLauncher.activityInfo != null
                && getPackageName().equals(defaultLauncher.activityInfo.packageName)) {
            return true;
        }

        return QuickSettingsKeyService.isEnabledInSettings(this);
    }

    private boolean startAmbientMode()
    {
        Intent intent = new Intent(Intent.ACTION_MAIN)
                .setClassName("com.android.systemui", "com.android.systemui.Somnambulator");

        return tryStartActivity(intent);
    }

    private Map<String, Object> getActiveNetworkInformation()
    {
        ConnectivityManager connectivityManager = (ConnectivityManager) getSystemService(Context.CONNECTIVITY_SERVICE);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            return NetworkUtils.getNetworkInformation(this, connectivityManager.getActiveNetwork());
        }
        else {
            //noinspection deprecation
            return NetworkUtils.getNetworkInformation(this, connectivityManager.getActiveNetworkInfo());
        }
    }

    private boolean hasTvListingsPermission()
    {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return true;
        }
        return checkSelfPermission(TvProviderUtils.READ_TV_LISTINGS) == PackageManager.PERMISSION_GRANTED;
    }

    private boolean requestTvListingsPermission()
    {
        if (hasTvListingsPermission()) {
            return true;
        }
        requestPermissions(new String[] { TvProviderUtils.READ_TV_LISTINGS }, 0);
        return false;
    }

    private boolean launchIntentUri(String intentUri, String packageName)
    {
        Intent intent = intentUri != null ? TvProviderUtils.parseIntentUri(intentUri) : null;
        if (intent != null) {
            // Plain web links (e.g. ITVX) must open in the publishing app rather than a browser.
            if (intent.getPackage() == null && intent.getComponent() == null && packageName != null) {
                Intent packageIntent = new Intent(intent).setPackage(packageName);
                if (tryStartActivity(packageIntent)) {
                    return true;
                }
            }
            if (tryStartActivity(intent)) {
                return true;
            }
        }
        return packageName != null && launchApp(packageName);
    }

    private void startVoiceSearch(MethodChannel.Result result)
    {
        if (pendingVoiceSearchResult != null) {
            pendingVoiceSearchResult.success(null);
            pendingVoiceSearchResult = null;
        }

        Intent intent = new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH);
        intent.putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM);
        intent.putExtra(RecognizerIntent.EXTRA_PROMPT, "Search Stremio");
        intent.putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1);

        PackageManager pm = getPackageManager();
        intent.setPackage(KATNISS_PACKAGE);
        if (pm.resolveActivity(intent, 0) == null) {
            intent.setPackage(null);
            if (pm.resolveActivity(intent, 0) == null) {
                result.success(null);
                return;
            }
        }

        pendingVoiceSearchResult = result;
        try {
            startActivityForResult(intent, VOICE_SEARCH_REQUEST_CODE);
        } catch (Exception ignored) {
            pendingVoiceSearchResult = null;
            result.success(null);
        }
    }

    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data)
    {
        if (requestCode == VOICE_SEARCH_REQUEST_CODE) {
            MethodChannel.Result callback = pendingVoiceSearchResult;
            pendingVoiceSearchResult = null;
            if (callback != null) {
                String spoken = null;
                if (resultCode == Activity.RESULT_OK && data != null) {
                    ArrayList<String> matches = data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
                    if (matches != null && !matches.isEmpty()) {
                        String first = matches.get(0);
                        if (first != null && !first.trim().isEmpty()) {
                            spoken = first.trim();
                        }
                    }
                }
                callback.success(spoken);
            }
            return;
        }
        super.onActivityResult(requestCode, resultCode, data);
    }

    private <T> void runInBackground(MethodChannel.Result result, java.util.concurrent.Callable<T> callable)
    {
        Runnable task = () -> {
            try {
                T value = callable.call();
                runOnUiThread(() -> result.success(value));
            } catch (Exception e) {
                runOnUiThread(() -> result.error("ERROR", e.getMessage(), null));
            }
        };
        ExecutorService executor = backgroundExecutor;
        if (executor != null && !executor.isShutdown()) {
            executor.execute(task);
        } else {
            new Thread(task).start();
        }
    }

    private boolean tryStartActivity(Intent intent)
    {
        boolean success = true;

        try {
            startActivity(intent);
        }
        catch (Exception ignored) {
            success = false;
        }

        return success;
    }

    private byte[] drawableToByteArray(Drawable drawable, int maxWidth) {
        int intrinsicWidth = drawable.getIntrinsicWidth();
        int intrinsicHeight = drawable.getIntrinsicHeight();
        if (intrinsicWidth <= 0 || intrinsicHeight <= 0) {
            return new byte[0];
        }

        int targetWidth = intrinsicWidth;
        int targetHeight = intrinsicHeight;
        if (targetWidth > maxWidth) {
            targetHeight = Math.max(1, Math.round(intrinsicHeight * (maxWidth / (float) intrinsicWidth)));
            targetWidth = maxWidth;
        }

        Bitmap bitmap;
        boolean recycleBitmap = false;
        if (drawable instanceof BitmapDrawable bitmapDrawable && bitmapDrawable.getBitmap() != null) {
            Bitmap source = bitmapDrawable.getBitmap();
            if (source.getWidth() > maxWidth) {
                int scaledHeight = Math.max(1, Math.round(source.getHeight() * (maxWidth / (float) source.getWidth())));
                bitmap = Bitmap.createScaledBitmap(source, maxWidth, scaledHeight, true);
                recycleBitmap = (bitmap != source);
            } else {
                bitmap = source;
            }
        }
        else {
            bitmap = drawableToBitmap(drawable, targetWidth, targetHeight);
            recycleBitmap = true;
        }

        ByteArrayOutputStream stream = new ByteArrayOutputStream();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            bitmap.compress(Bitmap.CompressFormat.WEBP_LOSSY, 85, stream);
        } else {
            //noinspection deprecation
            bitmap.compress(Bitmap.CompressFormat.WEBP, 85, stream);
        }
        if (recycleBitmap) {
            bitmap.recycle();
        }
        return stream.toByteArray();
    }

    Bitmap drawableToBitmap(Drawable drawable, int width, int height) {
        Bitmap bitmap = Bitmap.createBitmap(
                width,
                height,
                Bitmap.Config.ARGB_8888);

        Canvas canvas = new Canvas(bitmap);
        drawable.setBounds(0, 0, canvas.getWidth(), canvas.getHeight());
        drawable.draw(canvas);
        return bitmap;
    }
}
