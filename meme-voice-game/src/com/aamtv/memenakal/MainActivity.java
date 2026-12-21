package com.aamtv.memenakal;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.os.Build;
import android.os.Bundle;
import android.view.View;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceRequest;
import android.webkit.WebResourceResponse;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.json.JSONObject;

import java.io.IOException;
import java.io.InputStream;
import java.util.HashMap;
import java.util.Map;

public class MainActivity extends Activity {
    static final String ORIGIN = "https://app.local/";
    WebView web;
    Recorder recorder;
    NetBridge net;
    android.webkit.PermissionRequest pendingWebPerm;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        getWindow().getDecorView().setSystemUiVisibility(
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY | View.SYSTEM_UI_FLAG_FULLSCREEN
                        | View.SYSTEM_UI_FLAG_HIDE_NAVIGATION | View.SYSTEM_UI_FLAG_LAYOUT_STABLE);

        web = new WebView(this);
        web.setBackgroundColor(Color.BLACK);
        setContentView(web);

        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setAllowFileAccess(false);
        s.setCacheMode(WebSettings.LOAD_NO_CACHE);

        recorder = new Recorder(this);
        net = new NetBridge(this);
        web.addJavascriptInterface(recorder, "Rec");
        web.addJavascriptInterface(net, "Net");
        web.addJavascriptInterface(new AppBridge(), "App");

        web.setWebChromeClient(new WebChromeClient() {
            // lets the page's getUserMedia (the "WebView mic" engine) use the microphone
            @Override
            public void onPermissionRequest(final android.webkit.PermissionRequest request) {
                runOnUiThread(new Runnable() {
                    public void run() {
                        if (!request.getOrigin().toString().startsWith(ORIGIN)) { request.deny(); return; }
                        if (hasMic()) { request.grant(request.getResources()); return; }
                        pendingWebPerm = request;
                        if (Build.VERSION.SDK_INT >= 23) requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, 8);
                    }
                });
            }

            @Override
            public boolean onConsoleMessage(android.webkit.ConsoleMessage m) {
                android.util.Log.d("MemeNakal", m.message() + " @" + m.lineNumber());
                return true;
            }
        });
        web.setWebViewClient(new WebViewClient() {
            @Override
            public WebResourceResponse shouldInterceptRequest(WebView view, WebResourceRequest req) {
                String url = req.getUrl().toString();
                if (!url.startsWith(ORIGIN)) return null;
                String path = req.getUrl().getPath();
                if (path == null || path.equals("/") || path.isEmpty()) path = "/index.html";
                try {
                    InputStream in = getAssets().open("www" + android.net.Uri.decode(path));
                    WebResourceResponse r = new WebResourceResponse(mime(path), null, in);
                    Map<String, String> h = new HashMap<>();
                    h.put("Access-Control-Allow-Origin", "*");
                    h.put("Cache-Control", "no-cache");
                    r.setResponseHeaders(h);
                    return r;
                } catch (IOException e) {
                    return new WebResourceResponse("text/plain", "utf-8", 404, "Not Found",
                            new HashMap<String, String>(), null);
                }
            }

            @Override
            public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
                return !request.getUrl().toString().startsWith(ORIGIN);
            }
        });

        if (Build.VERSION.SDK_INT >= 23 &&
                checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, 7);
        }
        web.loadUrl(ORIGIN + "index.html");
    }

    static String mime(String p) {
        p = p.toLowerCase();
        if (p.endsWith(".html")) return "text/html";
        if (p.endsWith(".js")) return "application/javascript";
        if (p.endsWith(".css")) return "text/css";
        if (p.endsWith(".json")) return "application/json";
        if (p.endsWith(".png")) return "image/png";
        if (p.endsWith(".jpg") || p.endsWith(".jpeg")) return "image/jpeg";
        if (p.endsWith(".webp")) return "image/webp";
        if (p.endsWith(".gif")) return "image/gif";
        if (p.endsWith(".svg")) return "image/svg+xml";
        if (p.endsWith(".mp3")) return "audio/mpeg";
        if (p.endsWith(".m4a") || p.endsWith(".aac")) return "audio/mp4";
        if (p.endsWith(".ogg") || p.endsWith(".opus")) return "audio/ogg";
        if (p.endsWith(".wav")) return "audio/wav";
        if (p.endsWith(".mp4")) return "video/mp4";
        return "application/octet-stream";
    }

    /** Push a JSON-safe call into the page from any thread. */
    void js(final String fn, final String... args) {
        final StringBuilder sb = new StringBuilder();
        sb.append("window.").append(fn).append("&&window.").append(fn).append("(");
        for (int i = 0; i < args.length; i++) {
            if (i > 0) sb.append(',');
            sb.append(JSONObject.quote(args[i]));
        }
        sb.append(");");
        runOnUiThread(new Runnable() {
            public void run() {
                if (web != null) web.evaluateJavascript(sb.toString(), null);
            }
        });
    }

    boolean hasMic() {
        return Build.VERSION.SDK_INT < 23 ||
                checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
    }

    @Override
    public void onRequestPermissionsResult(int code, String[] perms, int[] res) {
        if (pendingWebPerm != null) {
            if (hasMic()) pendingWebPerm.grant(pendingWebPerm.getResources()); else pendingWebPerm.deny();
            pendingWebPerm = null;
        }
        js("onMicPermission", hasMic() ? "1" : "0");
    }

    class AppBridge {
        @JavascriptInterface
        public boolean micAllowed() { return hasMic(); }

        @JavascriptInterface
        public void askMic() {
            runOnUiThread(new Runnable() {
                public void run() {
                    if (Build.VERSION.SDK_INT >= 23)
                        requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, 7);
                }
            });
        }

        @JavascriptInterface
        public void openSettings() {
            runOnUiThread(new Runnable() {
                public void run() {
                    try {
                        android.content.Intent i = new android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                android.net.Uri.fromParts("package", getPackageName(), null));
                        startActivity(i);
                    } catch (Exception ignored) {}
                }
            });
        }

        /** Voice-call audio routing: communication mode (hardware echo cancel) + loudspeaker. */
        @JavascriptInterface
        public void callAudio(final boolean on) {
            runOnUiThread(new Runnable() {
                public void run() {
                    try {
                        android.media.AudioManager am = (android.media.AudioManager) getSystemService(AUDIO_SERVICE);
                        if (am == null) return;
                        if (on) {
                            am.setMode(android.media.AudioManager.MODE_IN_COMMUNICATION);
                            boolean headset = false;
                            if (Build.VERSION.SDK_INT >= 23) {
                                for (android.media.AudioDeviceInfo d : am.getDevices(android.media.AudioManager.GET_DEVICES_OUTPUTS)) {
                                    int t = d.getType();
                                    if (t == android.media.AudioDeviceInfo.TYPE_WIRED_HEADSET || t == android.media.AudioDeviceInfo.TYPE_WIRED_HEADPHONES
                                            || t == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_A2DP || t == android.media.AudioDeviceInfo.TYPE_BLUETOOTH_SCO
                                            || (Build.VERSION.SDK_INT >= 26 && t == android.media.AudioDeviceInfo.TYPE_USB_HEADSET)) headset = true;
                                }
                            }
                            am.setSpeakerphoneOn(!headset);
                            setVolumeControlStream(android.media.AudioManager.STREAM_VOICE_CALL);
                        } else {
                            am.setSpeakerphoneOn(false);
                            am.setMode(android.media.AudioManager.MODE_NORMAL);
                            setVolumeControlStream(android.media.AudioManager.USE_DEFAULT_STREAM_TYPE);
                        }
                    } catch (Throwable ignored) {}
                }
            });
        }

        @JavascriptInterface
        public void vibrate(int ms) {
            try {
                android.os.Vibrator v = (android.os.Vibrator) getSystemService(VIBRATOR_SERVICE);
                if (v != null) v.vibrate(ms);
            } catch (Exception ignored) {}
        }

        @JavascriptInterface
        public void exit() { runOnUiThread(new Runnable() { public void run() { finish(); } }); }
    }

    @Override
    public void onBackPressed() {
        js("onBackButton");
    }

    @Override
    protected void onResume() {
        super.onResume();
        js("onAppResume", hasMic() ? "1" : "0");
    }

    @Override
    protected void onPause() {
        recorder.cancel();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        net.stopAll();
        recorder.cancel();
        if (web != null) { web.destroy(); web = null; }
        super.onDestroy();
    }
}
