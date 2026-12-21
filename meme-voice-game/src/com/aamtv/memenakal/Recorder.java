package com.aamtv.memenakal;

import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.util.Base64;
import android.webkit.JavascriptInterface;

import java.io.ByteArrayOutputStream;

/**
 * Native microphone recorder: 16 kHz mono 16-bit PCM.
 * stop() returns the whole take as a base64 WAV; drain() returns the PCM captured since the
 * last drain (for streaming the voice live to other players).
 */
public class Recorder {
    static final int RATE = 16000;
    // some phones deliver silence on one source but not another
    static final int[] SOURCES = {
            MediaRecorder.AudioSource.MIC,
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            MediaRecorder.AudioSource.DEFAULT,
            MediaRecorder.AudioSource.CAMCORDER
    };
    static int goodSource = -1;

    final MainActivity act;
    volatile boolean running;
    volatile float level, peak;
    volatile String lastError = "";
    ByteArrayOutputStream pcm;
    int drained;
    Thread thread;

    Recorder(MainActivity a) { act = a; }

    AudioRecord open(int source) {
        int min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
        if (min <= 0) min = 4096;
        try {
            AudioRecord r = new AudioRecord(source, RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, Math.max(min * 2, RATE));
            if (r.getState() != AudioRecord.STATE_INITIALIZED) { r.release(); return null; }
            r.startRecording();
            if (r.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) { r.release(); return null; }
            return r;
        } catch (Throwable t) {
            lastError = t.getClass().getSimpleName() + ": " + t.getMessage();
            return null;
        }
    }

    @JavascriptInterface
    public boolean start() {
        if (running) stop();
        lastError = "";
        if (!act.hasMic()) { lastError = "no-permission"; return false; }
        AudioRecord rec = null;
        int used = -1;
        if (goodSource >= 0) { rec = open(goodSource); used = goodSource; }
        for (int i = 0; rec == null && i < SOURCES.length; i++) { rec = open(SOURCES[i]); used = SOURCES[i]; }
        if (rec == null) { if (lastError.isEmpty()) lastError = "mic-busy"; return false; }
        final AudioRecord r = rec;
        final int src = used;
        pcm = new ByteArrayOutputStream();
        drained = 0;
        peak = 0;
        level = 0;
        running = true;
        thread = new Thread(new Runnable() {
            public void run() {
                short[] buf = new short[640];
                byte[] bytes = new byte[1280];
                AudioRecord cur = r;
                int curSrc = src, srcIdx = indexOf(src), silentReads = 0;
                long total = 0;
                while (running) {
                    int n = cur.read(buf, 0, buf.length);
                    if (n <= 0) { try { Thread.sleep(5); } catch (InterruptedException ignored) {} continue; }
                    double sum = 0; int mx = 0;
                    for (int i = 0; i < n; i++) {
                        int v = buf[i];
                        sum += (double) v * v;
                        int a = Math.abs(v); if (a > mx) mx = a;
                        bytes[2 * i] = (byte) (v & 0xff);
                        bytes[2 * i + 1] = (byte) ((v >> 8) & 0xff);
                    }
                    level = (float) Math.min(1.0, Math.sqrt(sum / n) / 6000.0);
                    if (mx / 32768f > peak) peak = mx / 32768f;
                    total += n;
                    // a source that returns pure digital silence for 0.6 s is dead on this phone: switch
                    silentReads = (mx == 0) ? silentReads + n : 0;
                    if (silentReads > RATE * 0.6 && srcIdx + 1 < SOURCES.length && peak == 0) {
                        try { cur.stop(); } catch (Exception ignored) {}
                        cur.release();
                        AudioRecord next = null;
                        while (next == null && ++srcIdx < SOURCES.length) next = open(SOURCES[srcIdx]);
                        if (next == null) { lastError = "silent-mic"; break; }
                        cur = next; curSrc = SOURCES[srcIdx]; silentReads = 0;
                        continue;
                    }
                    synchronized (Recorder.this) { pcm.write(bytes, 0, 2 * n); }
                }
                if (peak > 0) goodSource = curSrc;
                try { cur.stop(); } catch (Exception ignored) {}
                cur.release();
            }
        });
        thread.start();
        return true;
    }

    static int indexOf(int src) {
        for (int i = 0; i < SOURCES.length; i++) if (SOURCES[i] == src) return i;
        return 0;
    }

    @JavascriptInterface
    public float level() { return running ? level : 0f; }

    @JavascriptInterface
    public float peak() { return peak; }

    @JavascriptInterface
    public String lastError() { return lastError; }

    /** PCM16 (16 kHz mono, little endian) captured since the previous drain, base64. */
    @JavascriptInterface
    public String drain() {
        if (pcm == null) return "";
        byte[] out;
        synchronized (this) {
            int size = pcm.size();
            if (size <= drained) return "";
            byte[] all = pcm.toByteArray();
            out = new byte[size - drained];
            System.arraycopy(all, drained, out, 0, out.length);
            drained = size;
        }
        return Base64.encodeToString(out, Base64.NO_WRAP);
    }

    /** Stops recording and returns a base64-encoded WAV file (empty string on failure). */
    @JavascriptInterface
    public String stop() {
        if (!running) return "";
        running = false;
        try { thread.join(2000); } catch (InterruptedException ignored) {}
        byte[] data;
        synchronized (this) { data = pcm.toByteArray(); }
        if (data.length < 3200) { if (lastError.isEmpty()) lastError = "too-short"; }
        return Base64.encodeToString(wav(data), Base64.NO_WRAP);
    }

    public void cancel() { running = false; }

    static byte[] wav(byte[] pcm) {
        int len = pcm.length;
        byte[] out = new byte[44 + len];
        put(out, 0, "RIFF"); le32(out, 4, 36 + len); put(out, 8, "WAVE");
        put(out, 12, "fmt "); le32(out, 16, 16); le16(out, 20, 1); le16(out, 22, 1);
        le32(out, 24, RATE); le32(out, 28, RATE * 2); le16(out, 32, 2); le16(out, 34, 16);
        put(out, 36, "data"); le32(out, 40, len);
        System.arraycopy(pcm, 0, out, 44, len);
        return out;
    }
    static void put(byte[] b, int o, String s) { for (int i = 0; i < 4; i++) b[o + i] = (byte) s.charAt(i); }
    static void le32(byte[] b, int o, int v) { for (int i = 0; i < 4; i++) b[o + i] = (byte) (v >> (8 * i)); }
    static void le16(byte[] b, int o, int v) { b[o] = (byte) v; b[o + 1] = (byte) (v >> 8); }
}
