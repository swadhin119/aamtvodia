package com.aamtv.memenakal;

import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.os.Build;
import android.util.Base64;
import android.webkit.JavascriptInterface;

import org.json.JSONObject;

import java.io.ByteArrayOutputStream;

/**
 * Native microphone recorder. Tries several mic sources and sample rates (phones differ a lot),
 * and always hands 16 kHz mono 16-bit PCM to the game:
 * stop() -> base64 WAV of the whole take, drain() -> PCM since the last drain (live streaming).
 */
public class Recorder {
    static final int OUT_RATE = 16000;
    static final int[] SOURCES = {
            MediaRecorder.AudioSource.MIC,
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            MediaRecorder.AudioSource.DEFAULT,
            MediaRecorder.AudioSource.CAMCORDER,
            MediaRecorder.AudioSource.VOICE_COMMUNICATION
    };
    static final int[] RATES = {16000, 44100, 48000, 22050, 8000};
    static int goodSource = -1, goodRate = -1;

    final MainActivity act;
    volatile boolean running;
    volatile float level, peak;
    volatile String lastError = "";
    volatile int curSource = -1, curRate = 0;
    volatile boolean silenced;
    volatile long frames;
    ByteArrayOutputStream pcm;   // always 16 kHz PCM16
    int drained;
    Thread thread;

    Recorder(MainActivity a) { act = a; }

    AudioRecord open(int source, int rate) {
        int min = AudioRecord.getMinBufferSize(rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
        if (min <= 0) return null;   // rate not supported
        AudioRecord r = null;
        try {
            r = new AudioRecord(source, rate, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, Math.max(min * 4, rate));
            if (r.getState() != AudioRecord.STATE_INITIALIZED) { r.release(); return null; }
            r.startRecording();
            if (r.getRecordingState() != AudioRecord.RECORDSTATE_RECORDING) {
                lastError = "mic-busy"; r.release(); return null;
            }
            curSource = source; curRate = rate;
            return r;
        } catch (SecurityException se) {
            lastError = "no-permission";
        } catch (Throwable t) {
            lastError = "init: " + t.getClass().getSimpleName() + " " + t.getMessage();
        }
        if (r != null) try { r.release(); } catch (Throwable ignored) {}
        return null;
    }

    /** Next working (source, rate) after the given position in the search order. */
    AudioRecord openFrom(int startIdx) {
        int n = SOURCES.length * RATES.length;
        for (int k = startIdx; k < n; k++) {
            AudioRecord r = open(SOURCES[k / RATES.length], RATES[k % RATES.length]);
            if (r != null) { searchIdx = k; return r; }
        }
        return null;
    }
    int searchIdx;

    boolean callMode;
    android.media.audiofx.AcousticEchoCanceler aec;
    android.media.audiofx.NoiseSuppressor ns;
    android.media.audiofx.AutomaticGainControl agc;

    /** Voice-call capture: VOICE_COMMUNICATION source with echo cancel / noise suppression. */
    @JavascriptInterface
    public boolean startCall() {
        callMode = true;
        return begin();
    }

    @JavascriptInterface
    public boolean start() {
        callMode = false;
        return begin();
    }

    void attachEffects(AudioRecord r) {
        releaseEffects();
        if (!callMode) return;
        int id = r.getAudioSessionId();
        try { if (android.media.audiofx.AcousticEchoCanceler.isAvailable()) { aec = android.media.audiofx.AcousticEchoCanceler.create(id); if (aec != null) aec.setEnabled(true); } } catch (Throwable ignored) {}
        try { if (android.media.audiofx.NoiseSuppressor.isAvailable()) { ns = android.media.audiofx.NoiseSuppressor.create(id); if (ns != null) ns.setEnabled(true); } } catch (Throwable ignored) {}
        try { if (android.media.audiofx.AutomaticGainControl.isAvailable()) { agc = android.media.audiofx.AutomaticGainControl.create(id); if (agc != null) agc.setEnabled(true); } } catch (Throwable ignored) {}
    }

    void releaseEffects() {
        try { if (aec != null) aec.release(); } catch (Throwable ignored) {}
        try { if (ns != null) ns.release(); } catch (Throwable ignored) {}
        try { if (agc != null) agc.release(); } catch (Throwable ignored) {}
        aec = null; ns = null; agc = null;
    }

    boolean begin() {
        if (running) stop();
        lastError = "";
        silenced = false;
        frames = 0;
        if (!act.hasMic()) { lastError = "no-permission"; return false; }
        AudioRecord rec = null;
        searchIdx = -1;
        if (callMode) {
            // echo-cancelled source first; fall back to the normal search
            for (int i = 0; rec == null && i < RATES.length; i++) rec = open(MediaRecorder.AudioSource.VOICE_COMMUNICATION, RATES[i]);
        } else if (goodSource >= 0) rec = open(goodSource, goodRate);
        if (rec == null) rec = openFrom(0);
        if (rec == null) { if (lastError.isEmpty()) lastError = "mic-busy"; return false; }
        lastError = "";
        pcm = new ByteArrayOutputStream();
        drained = 0; peak = 0; level = 0;
        running = true;
        attachEffects(rec);
        final AudioRecord first = rec;
        thread = new Thread(new Runnable() {
            public void run() {
                AudioRecord cur = first;
                short[] buf = new short[2048];
                int zeroRun = 0;
                double resPos = 0;   // fractional read position for resampling
                short prev = 0;
                while (running) {
                    int n;
                    try { n = cur.read(buf, 0, buf.length); } catch (Throwable t) { n = -1; }
                    if (n <= 0) {
                        if (n == AudioRecord.ERROR_DEAD_OBJECT || n == AudioRecord.ERROR_INVALID_OPERATION) { lastError = "read-error " + n; break; }
                        try { Thread.sleep(5); } catch (InterruptedException ignored) {}
                        continue;
                    }
                    frames += n;
                    double sum = 0; int mx = 0;
                    for (int i = 0; i < n; i++) { int v = buf[i]; sum += (double) v * v; int a = v < 0 ? -v : v; if (a > mx) mx = a; }
                    level = (float) Math.min(1.0, Math.sqrt(sum / n) / 5000.0);
                    if (mx / 32768f > peak) peak = mx / 32768f;
                    if (Build.VERSION.SDK_INT >= 29) {
                        try { android.media.AudioRecordingConfiguration c = cur.getActiveRecordingConfiguration(); if (c != null) silenced = c.isClientSilenced(); } catch (Throwable ignored) {}
                    }
                    // a mic that gives pure digital silence for 0.7 s: try the next source/rate
                    zeroRun = (mx == 0) ? zeroRun + n : 0;
                    if (peak == 0 && zeroRun > curRate * 0.7) {
                        try { cur.stop(); } catch (Throwable ignored) {}
                        cur.release();
                        AudioRecord next = openFrom(searchIdx + 1);
                        if (next == null) { lastError = silenced ? "silenced" : "silent-mic"; cur = null; break; }
                        cur = next; zeroRun = 0; resPos = 0;
                        attachEffects(cur);
                        continue;
                    }
                    // resample to 16 kHz (linear) and append
                    double step = curRate / (double) OUT_RATE;
                    ByteArrayOutputStream tmp = new ByteArrayOutputStream((int) (n / step) * 2 + 8);
                    while (resPos < n) {
                        int i0 = (int) resPos; double fr = resPos - i0;
                        short a = i0 == 0 ? (resPos < 0 ? prev : buf[0]) : buf[i0];
                        short b = (i0 + 1 < n) ? buf[i0 + 1] : buf[n - 1];
                        int s = (int) Math.round(a + (b - a) * fr);
                        tmp.write(s & 0xff); tmp.write((s >> 8) & 0xff);
                        resPos += step;
                    }
                    resPos -= n; prev = buf[n - 1];
                    byte[] out = tmp.toByteArray();
                    synchronized (Recorder.this) { pcm.write(out, 0, out.length); }
                }
                if (peak > 0 && !callMode) { goodSource = curSource; goodRate = curRate; }
                releaseEffects();
                if (cur != null) { try { cur.stop(); } catch (Throwable ignored) {} cur.release(); }
                running = false;
            }
        });
        thread.start();
        return true;
    }

    @JavascriptInterface
    public float level() { return running ? level : 0f; }

    @JavascriptInterface
    public float peak() { return peak; }

    @JavascriptInterface
    public String lastError() { return lastError; }

    @JavascriptInterface
    public boolean isRunning() { return running; }

    /** Diagnostics for the mic test screen. */
    @JavascriptInterface
    public String info() {
        try {
            JSONObject o = new JSONObject();
            o.put("perm", act.hasMic());
            o.put("running", running);
            o.put("source", sourceName(curSource));
            o.put("rate", curRate);
            o.put("peak", Math.round(peak * 10000) / 10000.0);
            o.put("seconds", curRate > 0 ? Math.round(frames * 10.0 / curRate) / 10.0 : 0);
            o.put("silenced", silenced);
            o.put("error", lastError);
            o.put("call", callMode);
            o.put("aec", aec != null && aec.getEnabled());
            o.put("android", Build.VERSION.SDK_INT);
            o.put("device", Build.MANUFACTURER + " " + Build.MODEL);
            return o.toString();
        } catch (Exception e) { return "{}"; }
    }

    static String sourceName(int s) {
        switch (s) {
            case MediaRecorder.AudioSource.MIC: return "MIC";
            case MediaRecorder.AudioSource.VOICE_RECOGNITION: return "VOICE_RECOGNITION";
            case MediaRecorder.AudioSource.DEFAULT: return "DEFAULT";
            case MediaRecorder.AudioSource.CAMCORDER: return "CAMCORDER";
            case MediaRecorder.AudioSource.VOICE_COMMUNICATION: return "VOICE_COMMUNICATION";
            default: return s < 0 ? "-" : String.valueOf(s);
        }
    }

    /** PCM16 (16 kHz mono) captured since the previous drain, base64. */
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

    /** Stops recording and returns a base64-encoded 16 kHz WAV (empty string if nothing was captured). */
    @JavascriptInterface
    public String stop() {
        boolean was = running;
        running = false;
        if (thread != null) { try { thread.join(2500); } catch (InterruptedException ignored) {} }
        if (pcm == null || (!was && pcm.size() == 0)) return "";
        byte[] data;
        synchronized (this) { data = pcm.toByteArray(); }
        if (data.length < 3200 && lastError.isEmpty()) lastError = "too-short";
        if (data.length == 0) return "";
        return Base64.encodeToString(wav(data), Base64.NO_WRAP);
    }

    public void cancel() { running = false; }

    static byte[] wav(byte[] pcm) {
        int len = pcm.length;
        byte[] out = new byte[44 + len];
        put(out, 0, "RIFF"); le32(out, 4, 36 + len); put(out, 8, "WAVE");
        put(out, 12, "fmt "); le32(out, 16, 16); le16(out, 20, 1); le16(out, 22, 1);
        le32(out, 24, OUT_RATE); le32(out, 28, OUT_RATE * 2); le16(out, 32, 2); le16(out, 34, 16);
        put(out, 36, "data"); le32(out, 40, len);
        System.arraycopy(pcm, 0, out, 44, len);
        return out;
    }
    static void put(byte[] b, int o, String s) { for (int i = 0; i < 4; i++) b[o + i] = (byte) s.charAt(i); }
    static void le32(byte[] b, int o, int v) { for (int i = 0; i < 4; i++) b[o + i] = (byte) (v >> (8 * i)); }
    static void le16(byte[] b, int o, int v) { b[o] = (byte) v; b[o + 1] = (byte) (v >> 8); }
}
