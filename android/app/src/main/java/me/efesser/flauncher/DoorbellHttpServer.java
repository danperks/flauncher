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

import android.util.Log;

import androidx.annotation.NonNull;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Lightweight embedded LAN HTTP server (port 8765) for triggering and querying
 * the Doorbell PiP overlay from local home automation systems.
 */
class DoorbellHttpServer {
    private static final String TAG = "DoorbellHttpServer";
    private static final int SOCKET_TIMEOUT_MS = 3000;
    private static final int MAX_HEADER_LINES = 64;

    interface Callback {
        boolean isCameraConfigured();
        boolean isDoorbellConfigured();
        boolean isShowing();
        void onShow(@NonNull String label, int durationSeconds);
        void onShowDualPip(int durationSeconds);
        void onDismiss();
    }

    private final int port;
    private final Callback callback;
    private volatile boolean running = false;
    private ServerSocket serverSocket;
    private Thread acceptThread;
    private ExecutorService clientExecutor;

    DoorbellHttpServer(int port, @NonNull Callback callback) {
        this.port = port;
        this.callback = callback;
    }

    synchronized void start() {
        if (running) {
            return;
        }
        try {
            ServerSocket ss = new ServerSocket();
            ss.setReuseAddress(true);
            ss.bind(new InetSocketAddress(port));
            serverSocket = ss;
            running = true;
            clientExecutor = Executors.newCachedThreadPool(r -> {
                Thread t = new Thread(r, "DoorbellHttpWorker");
                t.setDaemon(true);
                return t;
            });
            acceptThread = new Thread(this::acceptLoop, "DoorbellHttpAccept");
            acceptThread.setDaemon(true);
            acceptThread.start();
            Log.i(TAG, "Doorbell HTTP server listening on port " + port);
        } catch (IOException e) {
            Log.e(TAG, "Failed to start Doorbell HTTP server on port " + port, e);
            stop();
        }
    }

    synchronized void stop() {
        running = false;
        if (serverSocket != null) {
            try {
                serverSocket.close();
            } catch (IOException ignored) { }
            serverSocket = null;
        }
        if (clientExecutor != null) {
            clientExecutor.shutdownNow();
            clientExecutor = null;
        }
        acceptThread = null;
    }

    private void acceptLoop() {
        while (running) {
            ServerSocket ss = serverSocket;
            if (ss == null || ss.isClosed()) {
                break;
            }
            try {
                Socket client = ss.accept();
                ExecutorService executor = clientExecutor;
                if (executor != null && !executor.isShutdown()) {
                    executor.execute(() -> handleClient(client));
                } else {
                    client.close();
                }
            } catch (IOException e) {
                if (running) {
                    Log.w(TAG, "Accept error on Doorbell HTTP server", e);
                }
            }
        }
    }

    private void handleClient(@NonNull Socket socket) {
        try (Socket s = socket) {
            s.setSoTimeout(SOCKET_TIMEOUT_MS);
            BufferedReader reader = new BufferedReader(
                    new InputStreamReader(s.getInputStream(), StandardCharsets.US_ASCII)
            );
            String requestLine = reader.readLine();
            if (requestLine == null || requestLine.isEmpty()) {
                return;
            }

            // Drain remaining request headers so keep-alive / curl clients don't see RST.
            int headerCount = 0;
            String line;
            while (headerCount < MAX_HEADER_LINES && (line = reader.readLine()) != null && !line.isEmpty()) {
                headerCount++;
            }

            String[] parts = requestLine.split(" ");
            if (parts.length < 2) {
                writeJsonResponse(s.getOutputStream(), 400, "Bad Request", "{\"ok\":false,\"error\":\"bad_request\"}");
                return;
            }

            String method = parts[0].toUpperCase(Locale.US);
            String rawTarget = parts[1];
            String path = rawTarget;
            String query = "";
            int qIdx = rawTarget.indexOf('?');
            if (qIdx >= 0) {
                path = rawTarget.substring(0, qIdx);
                query = rawTarget.substring(qIdx + 1);
            }

            if ("GET".equals(method) && "/health".equals(path)) {
                String body = "{\"ok\":true,\"cameraConfigured\":" + callback.isCameraConfigured()
                        + ",\"doorbellConfigured\":" + callback.isDoorbellConfigured()
                        + ",\"showing\":" + callback.isShowing() + "}";
                writeJsonResponse(s.getOutputStream(), 200, "OK", body);
                return;
            }

            if (("POST".equals(method) || "GET".equals(method)) && "/pip".equals(path)) {
                Map<String, String> params = parseQueryParams(query);
                int seconds = parseSeconds(params.get("seconds"), DoorbellPipController.DEFAULT_DUAL_PIP_DURATION_SECONDS);
                callback.onShowDualPip(seconds);
                String body = "{\"ok\":true,\"action\":\"pip\",\"seconds\":" + seconds + "}";
                writeJsonResponse(s.getOutputStream(), 200, "OK", body);
                return;
            }

            if (("POST".equals(method) || "GET".equals(method)) && "/doorbell".equals(path)) {
                Map<String, String> params = parseQueryParams(query);
                int seconds = parseSeconds(params.get("seconds"));
                String label = params.get("label");
                callback.onShow(label != null ? label : "", seconds);
                String body = "{\"ok\":true,\"action\":\"show\",\"seconds\":" + seconds + "}";
                writeJsonResponse(s.getOutputStream(), 200, "OK", body);
                return;
            }

            if (("POST".equals(method) || "GET".equals(method)) && "/doorbell/dismiss".equals(path)) {
                callback.onDismiss();
                writeJsonResponse(s.getOutputStream(), 200, "OK", "{\"ok\":true,\"action\":\"dismiss\"}");
                return;
            }

            writeJsonResponse(s.getOutputStream(), 404, "Not Found", "{\"ok\":false,\"error\":\"not_found\"}");
        } catch (IOException e) {
            Log.d(TAG, "Client connection closed: " + e.getMessage());
        }
    }

    static int parseSeconds(String rawSeconds) {
        return parseSeconds(rawSeconds, DoorbellPipController.DEFAULT_DURATION_SECONDS);
    }

    static int parseSeconds(String rawSeconds, int defaultSeconds) {
        if (rawSeconds == null || rawSeconds.trim().isEmpty()) {
            return defaultSeconds;
        }
        try {
            int parsed = Integer.parseInt(rawSeconds.trim());
            return DoorbellPipController.clampDurationSeconds(parsed);
        } catch (NumberFormatException ignored) {
            return defaultSeconds;
        }
    }

    @NonNull
    static Map<String, String> parseQueryParams(@NonNull String query) {
        Map<String, String> params = new HashMap<>();
        if (query.isEmpty()) {
            return params;
        }
        for (String pair : query.split("&")) {
            if (pair.isEmpty()) {
                continue;
            }
            int eq = pair.indexOf('=');
            String key;
            String val;
            if (eq >= 0) {
                key = decodeComponent(pair.substring(0, eq));
                val = decodeComponent(pair.substring(eq + 1));
            } else {
                key = decodeComponent(pair);
                val = "";
            }
            if (!key.isEmpty()) {
                params.put(key, val);
            }
        }
        return params;
    }

    @NonNull
    private static String decodeComponent(@NonNull String raw) {
        try {
            return URLDecoder.decode(raw, "UTF-8");
        } catch (Exception ignored) {
            return raw;
        }
    }

    private static void writeJsonResponse(
            @NonNull OutputStream out,
            int statusCode,
            @NonNull String statusText,
            @NonNull String jsonBody
    ) throws IOException {
        byte[] bodyBytes = jsonBody.getBytes(StandardCharsets.UTF_8);
        String headers = "HTTP/1.1 " + statusCode + " " + statusText + "\r\n"
                + "Content-Type: application/json; charset=utf-8\r\n"
                + "Content-Length: " + bodyBytes.length + "\r\n"
                + "Connection: close\r\n"
                + "\r\n";
        out.write(headers.getBytes(StandardCharsets.US_ASCII));
        out.write(bodyBytes);
        out.flush();
    }
}
