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

import java.io.ByteArrayOutputStream;
import java.io.FilterInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.Socket;
import java.net.SocketAddress;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import javax.net.SocketFactory;

/**
 * Wraps RTSP TCP sockets so DESCRIBE SDP responses from IP cameras that omit
 * H.264 {@code a=fmtp} / {@code sprop-parameter-sets} (sending SPS/PPS in-band)
 * receive a fallback {@code a=fmtp} attribute accepted by Media3's RtspMediaTrack.
 * Once the SDP is delivered, all subsequent RTSP/RTP bytes pass straight through.
 */
public class RtspSdpNormalizingSocketFactory extends SocketFactory {
    private static final String FALLBACK_H264_SPROP = "Z0IAKeKQFge2BqwYBBuHiRFQ,aM48gA==";
    private static final Pattern RTPMAP_H264_PATTERN =
            Pattern.compile("^a=rtpmap:(\\d+)\\s+H264/\\d+.*$", Pattern.CASE_INSENSITIVE);
    private static final Pattern FMTP_PATTERN =
            Pattern.compile("^a=fmtp:(\\d+)\\s+(.*)$", Pattern.CASE_INSENSITIVE);

    private final SocketFactory delegate = SocketFactory.getDefault();

    @Override
    public Socket createSocket() throws IOException {
        return new SdpNormalizingSocket(delegate.createSocket());
    }

    @Override
    public Socket createSocket(String host, int port) throws IOException {
        return new SdpNormalizingSocket(delegate.createSocket(host, port));
    }

    @Override
    public Socket createSocket(String host, int port, InetAddress localHost, int localPort) throws IOException {
        return new SdpNormalizingSocket(delegate.createSocket(host, port, localHost, localPort));
    }

    @Override
    public Socket createSocket(InetAddress host, int port) throws IOException {
        return new SdpNormalizingSocket(delegate.createSocket(host, port));
    }

    @Override
    public Socket createSocket(InetAddress address, int port, InetAddress localAddress, int localPort) throws IOException {
        return new SdpNormalizingSocket(delegate.createSocket(address, port, localAddress, localPort));
    }

    static String normalizeSdp(String sdp) {
        String lineEnding = sdp.contains("\r\n") ? "\r\n" : "\n";
        String[] rawLines = sdp.split("\\r?\\n", -1);
        List<String> lines = new ArrayList<>(rawLines.length);
        for (String l : rawLines) {
            lines.add(l);
        }

        // Track payload types that declare H264 and whether they already have fmtp with sprop-parameter-sets.
        Map<String, Integer> h264RtpmapLineIndex = new HashMap<>();
        Map<String, Integer> fmtpLineIndex = new HashMap<>();
        boolean inVideoSection = false;

        for (int i = 0; i < lines.size(); i++) {
            String line = lines.get(i).trim();
            if (line.startsWith("m=")) {
                inVideoSection = line.startsWith("m=video ");
            }
            if (!inVideoSection) {
                continue;
            }
            Matcher rtpmapMatcher = RTPMAP_H264_PATTERN.matcher(line);
            if (rtpmapMatcher.matches()) {
                h264RtpmapLineIndex.put(rtpmapMatcher.group(1), i);
                continue;
            }
            Matcher fmtpMatcher = FMTP_PATTERN.matcher(line);
            if (fmtpMatcher.matches()) {
                fmtpLineIndex.put(fmtpMatcher.group(1), i);
            }
        }

        if (h264RtpmapLineIndex.isEmpty()) {
            return sdp;
        }

        boolean modified = false;
        // Apply edits from bottom to top so line indices remain valid.
        List<Map.Entry<String, Integer>> entries = new ArrayList<>(h264RtpmapLineIndex.entrySet());
        entries.sort((a, b) -> Integer.compare(b.getValue(), a.getValue()));

        for (Map.Entry<String, Integer> entry : entries) {
            String pt = entry.getKey();
            int rtpmapIdx = entry.getValue();
            Integer existingFmtpIdx = fmtpLineIndex.get(pt);
            if (existingFmtpIdx == null) {
                lines.add(rtpmapIdx + 1, "a=fmtp:" + pt + " packetization-mode=1;sprop-parameter-sets=" + FALLBACK_H264_SPROP);
                modified = true;
            } else {
                String existing = lines.get(existingFmtpIdx);
                if (!existing.toLowerCase(Locale.US).contains("sprop-parameter-sets")) {
                    String separator = existing.endsWith(";") ? "" : ";";
                    lines.set(existingFmtpIdx, existing + separator + "sprop-parameter-sets=" + FALLBACK_H264_SPROP);
                    modified = true;
                }
            }
        }

        if (!modified) {
            return sdp;
        }

        StringBuilder out = new StringBuilder(sdp.length() + 128);
        for (int i = 0; i < lines.size(); i++) {
            out.append(lines.get(i));
            if (i < lines.size() - 1) {
                out.append(lineEnding);
            }
        }
        return out.toString();
    }

    private static class SdpNormalizingSocket extends Socket {
        private final Socket wrapped;
        private InputStream wrappedInput;

        SdpNormalizingSocket(Socket wrapped) {
            this.wrapped = wrapped;
        }

        @Override
        public void connect(SocketAddress endpoint) throws IOException {
            wrapped.connect(endpoint);
        }

        @Override
        public void connect(SocketAddress endpoint, int timeout) throws IOException {
            wrapped.connect(endpoint, timeout);
        }

        @Override
        public synchronized InputStream getInputStream() throws IOException {
            if (wrappedInput == null) {
                wrappedInput = new SdpNormalizingInputStream(wrapped.getInputStream());
            }
            return wrappedInput;
        }

        @Override
        public OutputStream getOutputStream() throws IOException {
            return wrapped.getOutputStream();
        }

        @Override
        public synchronized void close() throws IOException {
            wrapped.close();
        }

        @Override
        public boolean isClosed() {
            return wrapped.isClosed();
        }

        @Override
        public boolean isConnected() {
            return wrapped.isConnected();
        }

        @Override
        public void setSoTimeout(int timeout) throws java.net.SocketException {
            wrapped.setSoTimeout(timeout);
        }

        @Override
        public int getSoTimeout() throws java.net.SocketException {
            return wrapped.getSoTimeout();
        }

        @Override
        public void setTcpNoDelay(boolean on) throws java.net.SocketException {
            wrapped.setTcpNoDelay(on);
        }

        @Override
        public InetAddress getInetAddress() {
            return wrapped.getInetAddress();
        }

        @Override
        public int getPort() {
            return wrapped.getPort();
        }
    }

    private static class SdpNormalizingInputStream extends FilterInputStream {
        private byte[] pending;
        private int pendingOffset;
        private boolean passthrough = false;

        SdpNormalizingInputStream(InputStream in) {
            super(in);
        }

        @Override
        public int read() throws IOException {
            byte[] one = new byte[1];
            int n = read(one, 0, 1);
            return n == -1 ? -1 : (one[0] & 0xFF);
        }

        @Override
        public int read(byte[] b, int off, int len) throws IOException {
            if (len == 0) {
                return 0;
            }
            if (pending != null) {
                int avail = pending.length - pendingOffset;
                int count = Math.min(len, avail);
                System.arraycopy(pending, pendingOffset, b, off, count);
                pendingOffset += count;
                if (pendingOffset >= pending.length) {
                    pending = null;
                    pendingOffset = 0;
                }
                return count;
            }
            if (passthrough) {
                return in.read(b, off, len);
            }

            int first = in.read();
            if (first == -1) {
                return -1;
            }
            // Interleaved RTP-over-TCP starts with '$' (0x24); switch directly to passthrough.
            if (first == '$') {
                passthrough = true;
                b[off] = (byte) first;
                return 1;
            }
            if (first != 'R') {
                b[off] = (byte) first;
                return 1;
            }

            // Read RTSP response headers up to \r\n\r\n.
            ByteArrayOutputStream headerBuf = new ByteArrayOutputStream(512);
            headerBuf.write(first);
            int state = 0;
            while (headerBuf.size() < 8192) {
                int ch = in.read();
                if (ch == -1) {
                    break;
                }
                headerBuf.write(ch);
                if (state == 0 && ch == '\r') state = 1;
                else if (state == 1 && ch == '\n') state = 2;
                else if (state == 2 && ch == '\r') state = 3;
                else if (state == 3 && ch == '\n') break;
                else state = (ch == '\r') ? 1 : 0;
            }

            byte[] headerBytes = headerBuf.toByteArray();
            String headerText = new String(headerBytes, StandardCharsets.US_ASCII);
            int contentLength = -1;
            boolean isSdp = false;

            for (String line : headerText.split("\\r\\n")) {
                String lower = line.toLowerCase(Locale.US);
                if (lower.startsWith("content-type:") && lower.contains("application/sdp")) {
                    isSdp = true;
                } else if (lower.startsWith("content-length:")) {
                    try {
                        contentLength = Integer.parseInt(line.substring(line.indexOf(':') + 1).trim());
                    } catch (NumberFormatException ignored) { }
                }
            }

            if (isSdp && contentLength > 0 && contentLength < 65536) {
                byte[] body = readExactly(in, contentLength);
                String originalSdp = new String(body, StandardCharsets.UTF_8);
                String normalizedSdp = normalizeSdp(originalSdp);
                byte[] normalizedBody = normalizedSdp.getBytes(StandardCharsets.UTF_8);

                String updatedHeader = headerText.replaceFirst(
                        "(?i)Content-Length:\\s*\\d+",
                        "Content-Length: " + normalizedBody.length
                );
                byte[] updatedHeaderBytes = updatedHeader.getBytes(StandardCharsets.US_ASCII);

                ByteArrayOutputStream combined = new ByteArrayOutputStream(updatedHeaderBytes.length + normalizedBody.length);
                combined.write(updatedHeaderBytes);
                combined.write(normalizedBody);
                pending = combined.toByteArray();
                pendingOffset = 0;
                // SDP has been normalized; switch to zero-overhead passthrough once drained.
                passthrough = true;
            } else {
                pending = headerBytes;
                pendingOffset = 0;
            }

            return read(b, off, len);
        }

        private static byte[] readExactly(InputStream in, int length) throws IOException {
            byte[] buf = new byte[length];
            int total = 0;
            while (total < length) {
                int n = in.read(buf, total, length - total);
                if (n == -1) {
                    break;
                }
                total += n;
            }
            if (total == length) {
                return buf;
            }
            byte[] trimmed = new byte[total];
            System.arraycopy(buf, 0, trimmed, 0, total);
            return trimmed;
        }
    }
}
