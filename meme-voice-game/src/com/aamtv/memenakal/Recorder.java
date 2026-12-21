package com.aamtv.memenakal;

import android.media.AudioFormat;
import android.media.AudioRecord;
import android.media.MediaRecorder;
import android.util.Base64;
import android.webkit.JavascriptInterface;

import java.io.ByteArrayOutputStream;

/** Native microphone recorder: 16 kHz mono 16-bit PCM, returned to JS as a base64 WAV. */
public class Recorder {
    static final int RATE = 16000;
    final MainActivity act;
    volatile boolean running;
    volatile float level;
    ByteArrayOutputStream pcm;
    Thread thread;

    Recorder(MainActivity a) { act = a; }

    @JavascriptInterface
    public boolean start() {
        if (running || !act.hasMic()) return false;
        final int min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT);
        final AudioRecord rec;
        try {
            rec = new AudioRecord(MediaRecorder.AudioSource.MIC, RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, Math.max(min, RATE));
            if (rec.getState() != AudioRecord.STATE_INITIALIZED) { rec.release(); return false; }
            rec.startRecording();
        } catch (Exception e) {
            return false;
        }
        pcm = new ByteArrayOutputStream();
        running = true;
        thread = new Thread(new Runnable() {
            public void run() {
                short[] buf = new short[1024];
                byte[] bytes = new byte[2048];
                while (running) {
                    int n = rec.read(buf, 0, buf.length);
                    if (n <= 0) continue;
                    double sum = 0;
                    for (int i = 0; i < n; i++) {
                        sum += (double) buf[i] * buf[i];
                        bytes[2 * i] = (byte) (buf[i] & 0xff);
                        bytes[2 * i + 1] = (byte) ((buf[i] >> 8) & 0xff);
                    }
                    level = (float) Math.min(1.0, Math.sqrt(sum / n) / 8000.0);
                    synchronized (Recorder.this) { pcm.write(bytes, 0, 2 * n); }
                }
                try { rec.stop(); } catch (Exception ignored) {}
                rec.release();
            }
        });
        thread.start();
        return true;
    }

    @JavascriptInterface
    public float level() { return running ? level : 0f; }

    /** Stops recording and returns a base64-encoded WAV file (empty string on failure). */
    @JavascriptInterface
    public String stop() {
        if (!running) return "";
        running = false;
        try { thread.join(1500); } catch (InterruptedException ignored) {}
        byte[] data;
        synchronized (this) { data = pcm.toByteArray(); }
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
