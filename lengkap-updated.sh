#!/bin/bash
set -euo pipefail
PROJECT_DIR="${PROJECT_DIR:-$HOME/proyekbrowser}"
mkdir -p "$PROJECT_DIR/java/com/saya/adblock" "$PROJECT_DIR/.github/workflows"
cd "$PROJECT_DIR"

# ---------- Main.java ----------
cat > java/com/saya/adblock/Main.java <<'EOF'
package com.saya.adblock;

import android.app.Activity;
import android.content.Intent;
import android.content.res.Configuration;
import android.os.Build;
import android.os.Bundle;

public class Main extends Activity {
    @Override protected void onCreate(Bundle b) { super.onCreate(b); Browser.show(this); }
    @Override public void onBackPressed() { Browser.back(this); }

    @Override protected void onUserLeaveHint() {
        super.onUserLeaveHint();
        Browser.leave(this);
    }

    @Override public void onPictureInPictureModeChanged(boolean on, Configuration c) {
        super.onPictureInPictureModeChanged(on, c);
        Browser.pipChanged(on);
    }

    @Override protected void onStart() {
        super.onStart();
        Browser.stopAudioServiceIfNeeded();
        if (Browser.web != null) Browser.web.onResume();
    }

    @Override protected void onStop() {
        super.onStop();
        Extra.saveTabs();
        if (!Extra.is("bg") && Browser.web != null) Browser.web.onPause();
    }

    @Override protected void onPause() {
        super.onPause();
        if (Extra.is("bg") && Browser.rect != null) {
            try {
                Intent i = new Intent(this, Audio.class);
                if (Build.VERSION.SDK_INT >= 26) startForegroundService(i);
                else startService(i);
                Browser.audioServiceRunning = true;
            } catch (Exception e) { }
        }
    }

    @Override protected void onDestroy() {
        super.onDestroy();
        try { stopService(new Intent(this, Audio.class)); } catch (Exception e) { }
        Browser.tabs.clear();
        Browser.a = null;
        Browser.full = null;
        Browser.rect = null;
        Browser.audioServiceRunning = false;
    }
}
EOF

# ---------- Web.java ----------
cat > java/com/saya/adblock/Web.java <<'EOF'
package com.saya.adblock;

import android.content.Context;
import android.view.MotionEvent;
import android.view.View;
import android.webkit.WebView;

class Web extends WebView {
    private float startY;
    private boolean atTop;

    Web(Context c) { super(c); }

    @Override public void onPause() {
        if (!Extra.is("bg")) super.onPause();
    }

    @Override public void onResume() {
        super.onResume();
    }

    @Override protected void onWindowVisibilityChanged(int v) {
        super.onWindowVisibilityChanged(Extra.is("bg") ? View.VISIBLE : v);
    }

    @Override protected void onOverScrolled(int x, int y, boolean cx, boolean cy) {
        super.onOverScrolled(x, y, cx, cy);
        if (cy && y <= 0) atTop = true;
    }

    @Override public boolean onTouchEvent(MotionEvent e) {
        if (e.getActionMasked() == MotionEvent.ACTION_DOWN) { startY = e.getY(); atTop = false; }
        if (e.getActionMasked() == MotionEvent.ACTION_UP && atTop && e.getY() - startY > Browser.dp(180)) {
            Browser.toast("Memuat ulang...");
            reload();
        }
        return super.onTouchEvent(e);
    }
}
EOF

# ---------- Audio.java ----------
cat > java/com/saya/adblock/Audio.java <<'EOF'
package com.saya.adblock;

import android.app.*;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.graphics.drawable.Icon;
import android.os.*;
import android.os.PowerManager;

public class Audio extends Service {
    static final String CHANNEL = "audio_bg";
    static final int NOTIF_ID = 1;
    PowerManager.WakeLock wake;

    @Override public IBinder onBind(Intent i) { return null; }

    @Override public void onCreate() {
        super.onCreate();
        PowerManager pm = (PowerManager) getSystemService(POWER_SERVICE);
        if (pm != null) wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "browser:audio_bg");
        if (wake != null) wake.setReferenceCounted(false);
    }

    @Override public int onStartCommand(Intent i, int flags, int id) {
        if (i != null && "STOP".equals(i.getAction())) {
            try {
                if (Browser.web != null) {
                    Browser.web.evaluateJavascript(
                        "document.querySelectorAll('video').forEach(function(v){v.pause()})", null);
                }
            } catch (Exception e) { }
            stopForeground(true);
            stopSelf();
            return START_NOT_STICKY;
        }

        Notification.Builder b;
        if (Build.VERSION.SDK_INT >= 26) {
            NotificationManager nm = getSystemService(NotificationManager.class);
            nm.createNotificationChannel(new NotificationChannel(
                CHANNEL, "Audio latar", NotificationManager.IMPORTANCE_LOW));
            b = new Notification.Builder(this, CHANNEL);
        } else {
            b = new Notification.Builder(this);
        }

        Intent openIntent = new Intent(this, Main.class);
        openIntent.setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent openPi = PendingIntent.getActivity(this, 0, openIntent,
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);

        Intent stopIntent = new Intent(this, Audio.class).setAction("STOP");
        PendingIntent stopPi = PendingIntent.getService(this, 1, stopIntent,
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);

        b.setSmallIcon(android.R.drawable.ic_media_play)
         .setContentTitle("Video diputar di latar")
         .setContentText("Ketuk untuk kembali ke browser")
         .setOngoing(true)
         .setContentIntent(openPi);

        if (Build.VERSION.SDK_INT >= 23) {
            b.addAction(new Notification.Action.Builder(
                Icon.createWithResource(this, android.R.drawable.ic_media_pause),
                "Stop", stopPi).build());
        }

        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTIF_ID, b.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK);
            } else {
                startForeground(NOTIF_ID, b.build());
            }
        } catch (Exception e) {
            try { startForeground(NOTIF_ID, b.build()); } catch (Exception e2) { }
        }

        if (wake != null && !wake.isHeld()) wake.acquire(6 * 60 * 60 * 1000L);
        return START_STICKY;
    }

    @Override public void onDestroy() {
        super.onDestroy();
        if (wake != null && wake.isHeld()) {
            try { wake.release(); } catch (Exception e) { }
        }
    }
}
EOF

# ---------- HlsDownloader.java ----------
cat > java/com/saya/adblock/HlsDownloader.java <<'EOF'
package com.saya.adblock;

import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import java.io.*;
import java.net.HttpURLConnection;
import java.net.URL;
import java.util.*;
import java.util.regex.*;
import javax.crypto.Cipher;
import javax.crypto.spec.IvParameterSpec;
import javax.crypto.spec.SecretKeySpec;

public class HlsDownloader {
    public static class Variant {
        public String url, label;
        Variant(String u, String l) { url = u; label = l; }
    }
    static class Segment {
        String url, mapUrl;
        byte[] key, iv;
        long rangeLen = -1, rangeOff = 0;
        int seq;
    }

    static HttpURLConnection open(String url, String ua, String ref, String cookie) throws Exception {
        HttpURLConnection c = (HttpURLConnection) new URL(url).openConnection();
        c.setInstanceFollowRedirects(true);
        c.setConnectTimeout(20000);
        c.setReadTimeout(30000);
        if (ua != null) c.setRequestProperty("User-Agent", ua);
        if (ref != null) c.setRequestProperty("Referer", ref);
        if (cookie != null) c.setRequestProperty("Cookie", cookie);
        return c;
    }

    static byte[] fetchBytes(String url, String ua, String ref, String cookie, long rangeLen, long rangeOff) throws Exception {
        Exception last = null;
        for (int attempt = 0; attempt < 3; attempt++) {
            try {
                HttpURLConnection c = open(url, ua, ref, cookie);
                if (rangeLen > 0) c.setRequestProperty("Range", "bytes=" + rangeOff + "-" + (rangeOff + rangeLen - 1));
                int code = c.getResponseCode();
                if (code >= 400) throw new IOException("HTTP " + code);
                InputStream in = c.getInputStream();
                ByteArrayOutputStream out = new ByteArrayOutputStream();
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                in.close();
                return out.toByteArray();
            } catch (Exception e) {
                last = e;
                Thread.sleep(800);
            }
        }
        throw last;
    }

    static String fetchText(String url, String ua, String ref, String cookie) throws Exception {
        return new String(fetchBytes(url, ua, ref, cookie, -1, 0), "UTF-8");
    }

    static String resolve(String base, String rel) {
        try { return new URL(new URL(base), rel).toString(); } catch (Exception e) { return rel; }
    }

    static List<Variant> parseVariants(String m3u8Url, String content) {
        List<Variant> list = new ArrayList<>();
        if (!content.contains("#EXT-X-STREAM-INF")) {
            list.add(new Variant(m3u8Url, "Langsung"));
            return list;
        }
        String[] lines = content.split("\\r?\\n");
        String info = null;
        for (String line : lines) {
            line = line.trim();
            if (line.startsWith("#EXT-X-STREAM-INF:")) info = line;
            else if (!line.isEmpty() && !line.startsWith("#") && info != null) {
                String label = "Stream";
                Matcher mr = Pattern.compile("RESOLUTION=(\\d+x\\d+)").matcher(info);
                if (mr.find()) label = mr.group(1);
                else {
                    Matcher mb = Pattern.compile("BANDWIDTH=(\\d+)").matcher(info);
                    if (mb.find()) label = (Integer.parseInt(mb.group(1)) / 1000) + " kbps";
                }
                list.add(new Variant(resolve(m3u8Url, line), label));
                info = null;
            }
        }
        if (list.isEmpty()) list.add(new Variant(m3u8Url, "Default"));
        return list;
    }

    static byte[] hexToBytes(String hex) {
        hex = hex.replace("0x", "").replace("0X", "");
        if (hex.length() % 2 != 0) hex = "0" + hex;
        byte[] out = new byte[hex.length() / 2];
        for (int i = 0; i < out.length; i++)
            out[i] = (byte) Integer.parseInt(hex.substring(i * 2, i * 2 + 2), 16);
        return out;
    }

    static byte[] sequenceIV(int seq) {
        byte[] iv = new byte[16];
        for (int i = 15; i >= 12; i--) { iv[i] = (byte)(seq & 0xff); seq >>= 8; }
        return iv;
    }

    static byte[] decryptAES(byte[] data, byte[] key, byte[] iv) throws Exception {
        Cipher c = Cipher.getInstance("AES/CBC/PKCS5Padding");
        c.init(Cipher.DECRYPT_MODE, new SecretKeySpec(key, "AES"), new IvParameterSpec(iv));
        return c.doFinal(data);
    }

    static List<Segment> parseMedia(String playlistUrl, String content,
                                    String ua, String ref, String cookie) throws Exception {
        List<Segment> segs = new ArrayList<>();
        String[] lines = content.split("\\r?\\n");
        byte[] currentKey = null, currentIV = null;
        String currentMap = null, pendingMap = null;
        long pendingLen = -1, pendingOff = 0;
        int seq = 0;
        Pattern uriPat = Pattern.compile("URI=\"([^\"]+)\"");
        Pattern ivPat = Pattern.compile("IV=0[xX]([0-9A-Fa-f]+)");
        Pattern rangePat = Pattern.compile("(\\d+)(?:@(\\d+))?");

        for (String line : lines) {
            line = line.trim();
            if (line.isEmpty()) continue;
            if (line.startsWith("#EXT-X-MEDIA-SEQUENCE:")) {
                seq = Integer.parseInt(line.substring(line.indexOf(':') + 1).trim());
            } else if (line.startsWith("#EXT-X-MAP:")) {
                Matcher m = uriPat.matcher(line);
                if (m.find()) pendingMap = resolve(playlistUrl, m.group(1));
            } else if (line.startsWith("#EXT-X-KEY:")) {
                if (line.contains("METHOD=NONE")) { currentKey = null; currentIV = null; }
                else if (line.contains("METHOD=AES-128")) {
                    Matcher m = uriPat.matcher(line);
                    if (!m.find()) throw new IOException("EXT-X-KEY tanpa URI");
                    byte[] kb = fetchBytes(resolve(playlistUrl, m.group(1)), ua, ref, cookie, -1, 0);
                    if (kb == null || kb.length != 16) throw new IOException("Key bukan 16 byte");
                    currentKey = kb;
                    Matcher im = ivPat.matcher(line);
                    currentIV = im.find() ? hexToBytes(im.group(1)) : null;
                } else throw new IOException("Enkripsi tidak didukung: DRM/SAMPLE-AES");
            } else if (line.startsWith("#EXT-X-BYTERANGE:")) {
                Matcher rm = rangePat.matcher(line.substring(line.indexOf(':') + 1));
                if (rm.find()) {
                    pendingLen = Long.parseLong(rm.group(1));
                    if (rm.group(2) != null) pendingOff = Long.parseLong(rm.group(2));
                    else if (!segs.isEmpty()) { Segment p = segs.get(segs.size() - 1); pendingOff = p.rangeOff + p.rangeLen; }
                    else pendingOff = 0;
                }
            } else if (!line.startsWith("#")) {
                Segment s = new Segment();
                s.url = resolve(playlistUrl, line);
                s.key = currentKey;
                s.iv = currentIV != null ? currentIV : sequenceIV(seq);
                if (pendingMap != null) { currentMap = pendingMap; pendingMap = null; }
                s.mapUrl = currentMap;
                s.rangeLen = pendingLen; s.rangeOff = pendingOff;
                s.seq = seq;
                segs.add(s);
                seq++; pendingLen = -1; pendingOff = 0;
            }
        }
        return segs;
    }

    public static void download(final Context ctx, final String m3u8Url, final String ua,
                                final String ref, final String cookie, final String fileName) {
        new Thread(new Runnable() {
            public void run() {
                try {
                    String master = fetchText(m3u8Url, ua, ref, cookie);
                    List<Variant> variants = parseVariants(m3u8Url, master);
                    Variant chosen = variants.get(0);
                    String mediaUrl = chosen.url;
                    String mediaText = chosen.url.equals(m3u8Url) ? master
                            : fetchText(mediaUrl, ua, ref, cookie);

                    List<Segment> segs = parseMedia(mediaUrl, mediaText, ua, ref, cookie);
                    if (segs.isEmpty()) { Browser.toast("Playlist kosong"); return; }
                    Browser.toast("HLS " + chosen.label + " - " + segs.size() + " segmen");

                    ByteArrayOutputStream merged = new ByteArrayOutputStream();
                    String lastMap = null;
                    boolean fmp4 = false;
                    for (int i = 0; i < segs.size(); i++) {
                        Segment s = segs.get(i);
                        if (s.mapUrl != null && !s.mapUrl.equals(lastMap)) {
                            byte[] init = fetchBytes(s.mapUrl, ua, ref, cookie, -1, 0);
                            merged.write(init);
                            lastMap = s.mapUrl;
                            fmp4 = true;
                        }
                        byte[] data = fetchBytes(s.url, ua, ref, cookie, s.rangeLen, s.rangeOff);
                        if (data == null || data.length == 0) throw new IOException("Segmen " + i + " gagal");
                        if (s.key != null) data = decryptAES(data, s.key, s.iv);
                        merged.write(data);
                    }
                    byte[] finalBytes = merged.toByteArray();
                    String ext = fmp4 ? ".mp4" : ".ts";
                    String finalName = fileName.endsWith(ext) ? fileName : fileName + ext;
                    String path = saveFile(ctx, finalName, finalBytes, fmp4 ? "video/mp4" : "video/mp2t");
                    Browser.toast("Selesai: " + path + " (" + segs.size() + " segmen)");
                } catch (Exception e) {
                    Browser.toast("Gagal: " + e.getMessage());
                }
            }
        }).start();
    }

    static String saveFile(Context ctx, String name, byte[] data, String mime) throws Exception {
        if (Build.VERSION.SDK_INT >= 29) {
            ContentResolver cr = ctx.getContentResolver();
            ContentValues cv = new ContentValues();
            cv.put(MediaStore.MediaColumns.DISPLAY_NAME, name);
            cv.put(MediaStore.MediaColumns.MIME_TYPE, mime);
            cv.put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_MOVIES + "/BrowserPribadi");
            Uri uri = cr.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, cv);
            if (uri == null) throw new IOException("MediaStore gagal");
            OutputStream os = cr.openOutputStream(uri);
            os.write(data);
            os.close();
            return "Movies/BrowserPribadi/" + name;
        } else {
            File dir = new File(Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS), "BrowserPribadi");
            dir.mkdirs();
            File f = new File(dir, name);
            FileOutputStream fo = new FileOutputStream(f);
            fo.write(data);
            fo.close();
            return f.getAbsolutePath();
        }
    }
}
EOF

# ---------- Browser.java ----------
cat > java/com/saya/adblock/Browser.java <<'EOF'
package com.saya.adblock;

import android.app.*;
import android.content.*;
import android.graphics.drawable.GradientDrawable;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.view.inputmethod.*;
import android.webkit.*;
import android.widget.*;
import java.io.*;
import java.net.URL;
import java.util.*;

public class Browser {
    static final String HOME = "https://www.google.com";
    static final int BG = 0xFF0F1117, SURFACE = 0xFF1A1D26, SURFACE2 = 0xFF232733,
                     BORDER = 0xFF2C3140, ACCENT = 0xFF6C8CFF, TEXT = 0xFFF1F3F9, MUTED = 0xFF8B92A5;
    static Activity a;
    static LinearLayout root, top, bottomDock, mediaBar;
    static FrameLayout pages;
    static EditText bar;
    static ProgressBar progress;
    static TextView count, mediaLabel;
    static WebView web;
    static View full;
    static WebChromeClient.CustomViewCallback fullCb;
    static final List<WebView> tabs = new ArrayList<WebView>();
    static final Map<WebView, LinkedHashSet<String>> mediaMap = new WeakHashMap<WebView, LinkedHashSet<String>>();
    static volatile Set<String> blocked = new HashSet<String>();
    static boolean inPip;
    static volatile boolean audioServiceRunning = false;
    static float[] rect;

    static final String VISIBILITY_SPOOF =
        "(function(){try{"
        + "try{Object.defineProperty(document,'hidden',{configurable:true,get:function(){return false}})}catch(e){}"
        + "try{Object.defineProperty(document,'visibilityState',{configurable:true,get:function(){return 'visible'}})}catch(e){}"
        + "try{document.addEventListener('visibilitychange',function(e){e.stopImmediatePropagation()},true)}catch(e){}"
        + "try{window.addEventListener('blur',function(e){e.stopImmediatePropagation()},true)}catch(e){}"
        + "try{window.addEventListener('pagehide',function(e){e.stopImmediatePropagation()},true)}catch(e){}"
        + "}catch(e){}})();";

    public static void show(Activity act) {
        if (a != null) return;
        a = act;
        a.getWindow().setStatusBarColor(BG);
        a.getWindow().setNavigationBarColor(BG);
        blocked.addAll(Arrays.asList("doubleclick.net", "googlesyndication.com",
            "googleadservices.com", "adnxs.com", "taboola.com", "popads.net"));
        loadList(new File(a.getFilesDir(), "hosts.txt"));

        root = column(BG);

        top = new LinearLayout(a);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.setPadding(dp(12), dp(10), dp(12), dp(6));
        bar = new EditText(a);
        bar.setSingleLine(true);
        bar.setSelectAllOnFocus(true);
        bar.setHint("\uD83D\uDD0D  Cari atau ketik alamat");
        bar.setTextSize(14);
        bar.setTextColor(TEXT);
        bar.setHintTextColor(MUTED);
        bar.setBackground(roundStroke(SURFACE, BORDER, 24));
        bar.setPadding(dp(16), dp(10), dp(16), dp(10));
        bar.setImeOptions(EditorInfo.IME_ACTION_GO);
        bar.setOnEditorActionListener(new TextView.OnEditorActionListener() {
            public boolean onEditorAction(TextView v, int id, KeyEvent e) { open(); return true; }
        });
        top.addView(bar, new LinearLayout.LayoutParams(0, -2, 1));
        button(top, "\u21BB", new Runnable() { public void run() { if (web != null) web.reload(); } }, 0);
        button(top, "\u22EE", new Runnable() { public void run() { Extra.menu(); } }, 0);
        root.addView(top);

        progress = new ProgressBar(a, null, android.R.attr.progressBarStyleHorizontal);
        progress.getProgressDrawable().setTint(ACCENT);
        root.addView(progress, new LinearLayout.LayoutParams(-1, dp(3)));

        pages = new FrameLayout(a);
        root.addView(pages, new LinearLayout.LayoutParams(-1, 0, 1));

        mediaBar = new LinearLayout(a);
        mediaBar.setGravity(Gravity.CENTER_VERTICAL);
        mediaBar.setBackground(roundStroke(SURFACE2, 0xFF3A4260, 16));
        mediaBar.setPadding(dp(14), dp(10), dp(10), dp(10));
        LinearLayout.LayoutParams mbp = new LinearLayout.LayoutParams(-1, -2);
        mbp.setMargins(dp(12), dp(4), dp(12), dp(6));
        mediaLabel = new TextView(a);
        mediaLabel.setText("Video terdeteksi");
        mediaLabel.setTextColor(TEXT);
        mediaLabel.setTextSize(13);
        mediaBar.addView(mediaLabel, new LinearLayout.LayoutParams(0, -2, 1));
        TextView dlBtn = button(mediaBar, "\u2B07 Unduh", new Runnable() {
            public void run() { Extra.downloadCurrentVideo(); }
        }, 0);
        dlBtn.setBackground(round(ACCENT));
        dlBtn.setTextSize(13);
        dlBtn.setPadding(dp(12), dp(6), dp(12), dp(6));
        mediaBar.setVisibility(View.GONE);
        root.addView(mediaBar, mbp);

        bottomDock = new LinearLayout(a);
        bottomDock.setGravity(Gravity.CENTER_VERTICAL);
        bottomDock.setBackground(roundStroke(SURFACE, BORDER, 20));
        LinearLayout.LayoutParams bdp = new LinearLayout.LayoutParams(-1, -2);
        bdp.setMargins(dp(12), 0, dp(12), dp(10));
        button(bottomDock, "\u2039", new Runnable() { public void run() { if (web.canGoBack()) web.goBack(); } }, 1);
        button(bottomDock, "\u203A", new Runnable() { public void run() { if (web.canGoForward()) web.goForward(); } }, 1);
        button(bottomDock, "\u2302", new Runnable() { public void run() { Extra.home(web); } }, 1);
        count = button(bottomDock, "\u2750 1", new Runnable() { public void run() { Extra.tabGrid(); } }, 1);
        button(bottomDock, "\u2B07", new Runnable() { public void run() { Extra.downloads(); } }, 1);
        button(bottomDock, "\u29C9", new Runnable() { public void run() { pip(a); } }, 1);
        root.addView(bottomDock, bdp);

        a.setContentView(root);
        Extra.restore();
        watch();
    }

    static int dp(int v) { return (int) (v * a.getResources().getDisplayMetrics().density); }

    static LinearLayout column(int color) {
        LinearLayout l = new LinearLayout(a);
        l.setOrientation(LinearLayout.VERTICAL);
        l.setBackgroundColor(color);
        return l;
    }

    static GradientDrawable round(int color) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setCornerRadius(dp(18));
        return g;
    }

    static GradientDrawable roundStroke(int color, int stroke, int radius) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        g.setStroke(dp(1), stroke);
        g.setCornerRadius(dp(radius));
        return g;
    }

    static TextView button(LinearLayout p, String text, final Runnable r, int weight) {
        final TextView t = new TextView(a);
        t.setText(text);
        t.setTextSize(19);
        t.setTextColor(TEXT);
        t.setGravity(Gravity.CENTER);
        t.setMinHeight(dp(42));
        t.setPadding(dp(8), dp(6), dp(8), dp(6));
        t.setOnClickListener(new View.OnClickListener() {
            public void onClick(View v) {
                t.animate().scaleX(1.2f).scaleY(1.2f).setDuration(70).withEndAction(new Runnable() {
                    public void run() { t.animate().scaleX(1).scaleY(1).setDuration(110); }
                });
                r.run();
            }
        });
        p.addView(t, new LinearLayout.LayoutParams(weight == 0 ? -2 : 0, -2, weight));
        return t;
    }

    static void registerMedia(WebView w, String url) {
        if (url == null) return;
        String low = url.toLowerCase(Locale.US);
        if (!(low.contains(".m3u8") || low.contains(".mp4") || low.contains(".webm") || low.contains(".mpd")))
            return;
        LinkedHashSet<String> set = mediaMap.get(w);
        if (set == null) { set = new LinkedHashSet<String>(); mediaMap.put(w, set); }
        set.add(url);
        if (w == web) a.runOnUiThread(new Runnable() {
            public void run() { updateMediaBar(); }
        });
    }

    static void updateMediaBar() {
        LinkedHashSet<String> set = mediaMap.get(web);
        if (set == null || set.isEmpty()) { mediaBar.setVisibility(View.GONE); return; }
        String last = null;
        for (String s : set) last = s;
        String type = last.contains(".m3u8") ? "HLS (.m3u8)" : last.contains(".mp4") ? "MP4" : "Streaming";
        mediaLabel.setText("\u25B6 Video Terdeteksi - " + type);
        mediaBar.setVisibility(View.VISIBLE);
    }

    static void newTab(String url) {
        final WebView w = new Web(a);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setBuiltInZoomControls(true);
        s.setDisplayZoomControls(false);
        s.setSupportMultipleWindows(false);
        s.setJavaScriptCanOpenWindowsAutomatically(false);
        s.setMediaPlaybackRequiresUserGesture(false);
        w.setBackgroundColor(BG);
        Extra.setup(w);
        w.setDownloadListener(new DownloadListener() {
            public void onDownloadStart(String u, String ua, String disp, String mime, long len) {
                download(u, ua, disp, mime);
            }
        });
        w.setWebChromeClient(new WebChromeClient() {
            @Override public void onProgressChanged(WebView v, int p) {
                if (v != web) return;
                progress.setProgress(p);
                progress.setVisibility(p < 100 ? View.VISIBLE : View.INVISIBLE);
            }
            @Override public void onShowCustomView(View v, CustomViewCallback cb) {
                full = v; fullCb = cb;
                v.setBackgroundColor(0xFF000000);
                a.addContentView(v, new ViewGroup.LayoutParams(-1, -1));
                a.getWindow().getDecorView().setSystemUiVisibility(5894);
                startAudioServiceIfNeeded();
            }
            @Override public void onHideCustomView() {
                if (full == null) return;
                ((ViewGroup) full.getParent()).removeView(full);
                full = null;
                a.getWindow().getDecorView().setSystemUiVisibility(0);
            }
        });
        w.setWebViewClient(new WebViewClient() {
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest r) {
                String u = r.getUrl().toString();
                String host = r.getUrl().getHost();
                registerMedia(v, u);
                if (Extra.adblock && isAd(host))
                    return new WebResourceResponse("text/plain", "utf-8", new ByteArrayInputStream(new byte[0]));
                return null;
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                return !allowNavigation(r.getUrl());
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v, String u) {
                return !allowNavigation(Uri.parse(u));
            }
            @Override public void onPageFinished(WebView v, String u) {
                if (v == web && !bar.hasFocus()) bar.setText(u.startsWith("http") ? u : "");
                Extra.visited(v, u);
                try { v.evaluateJavascript(VISIBILITY_SPOOF, null); } catch (Exception e) { }
                if (u.contains("youtube.com")) v.evaluateJavascript(
                    "setInterval(function(){var p=document.getElementById('player-container-id');"
                    + "if(p)p.style.boxShadow='0 -24px 0 #000'},500)", null);
            }
        });
        tabs.add(w);
        pages.addView(w, new FrameLayout.LayoutParams(-1, -1));
        select(w);
        if (url.equals(HOME)) Extra.home(w);
        else w.loadUrl(url);
    }

    static void select(WebView w) {
        web = w;
        for (WebView t : tabs) t.setVisibility(t == w ? View.VISIBLE : View.GONE);
        bar.clearFocus();
        bar.setText(w.getUrl() != null && w.getUrl().startsWith("http") ? w.getUrl() : "");
        progress.setVisibility(View.INVISIBLE);
        count.setText("\u2750 " + tabs.size());
        updateMediaBar();
    }

    static void closeTab(WebView w) {
        int i = tabs.indexOf(w);
        tabs.remove(w);
        pages.removeView(w);
        w.destroy();
        if (tabs.isEmpty()) newTab(HOME);
        else select(w == web ? tabs.get(Math.max(0, i - 1)) : web);
    }

    static void open() {
        String t = bar.getText().toString().trim();
        if (t.length() == 0) return;
        if (!t.startsWith("http://") && !t.startsWith("https://"))
            t = t.contains(" ") || !t.contains(".") ? HOME + "/search?q=" + Uri.encode(t) : "https://" + t;
        ((InputMethodManager) a.getSystemService(Context.INPUT_METHOD_SERVICE))
            .hideSoftInputFromWindow(bar.getWindowToken(), 0);
        bar.clearFocus();
        web.requestFocus();
        web.loadUrl(t);
    }

    static boolean allowNavigation(Uri uri) {
        String scheme = uri == null ? null : uri.getScheme();
        if (!"http".equalsIgnoreCase(scheme) && !"https".equalsIgnoreCase(scheme)) return false;
        return !Extra.adblock || !isAd(uri.getHost());
    }

    static void downloadCurrentVideo() {
        final WebView current = web;
        if (current == null) return;
        current.evaluateJavascript("(function(){"
            + "var res=[];var vids=document.querySelectorAll('video');"
            + "for(var i=0;i<vids.length;i++){var u=vids[i].currentSrc||vids[i].src;if(u)res.push(u);}"
            + "try{performance.getEntriesByType('resource').forEach(function(e){"
            + "var n=e.name||'';if(/\\.(m3u8|mp4|webm|mpd)(\\?|$)/i.test(n))res.push(n);});}catch(e){}"
            + "return res.join('\\n');})()",
            new ValueCallback<String>() {
                public void onReceiveValue(String raw) {
                    List<String> found = new ArrayList<String>();
                    try {
                        Object value = new org.json.JSONTokener(raw == null ? "null" : raw).nextValue();
                        if (value instanceof String) {
                            for (String line : ((String) value).split("\\n")) {
                                line = line.trim();
                                if (line.length() > 0) found.add(line);
                            }
                        }
                    } catch (Exception e) { }
                    LinkedHashSet<String> sniffed = mediaMap.get(current);
                    if (sniffed != null) found.addAll(sniffed);
                    Extra.showMediaOptions(current, found);
                }
            });
    }

    static void download(String url, String ua, String disp, String mime) {
        if (!url.startsWith("http://") && !url.startsWith("https://")) { toast("Jenis unduhan belum didukung"); return; }
        if (Build.VERSION.SDK_INT >= 23 && Build.VERSION.SDK_INT < 29
                && a.checkSelfPermission("android.permission.WRITE_EXTERNAL_STORAGE") != 0) {
            a.requestPermissions(new String[]{"android.permission.WRITE_EXTERNAL_STORAGE"}, 1);
            toast("Izinkan penyimpanan, lalu unduh lagi");
            return;
        }
        String name = URLUtil.guessFileName(url, disp, mime);
        DownloadManager.Request r = new DownloadManager.Request(Uri.parse(url));
        if (ua != null) r.addRequestHeader("User-Agent", ua);
        if (web != null && web.getUrl() != null) r.addRequestHeader("Referer", web.getUrl());
        String cookie = CookieManager.getInstance().getCookie(url);
        if (cookie != null) r.addRequestHeader("Cookie", cookie);
        r.setMimeType(mime);
        r.setTitle(name);
        r.setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED);
        r.setDestinationInExternalPublicDir(Environment.DIRECTORY_DOWNLOADS, name);
        ((DownloadManager) a.getSystemService(Context.DOWNLOAD_SERVICE)).enqueue(r);
        toast("Mengunduh " + name);
    }

    static void startAudioServiceIfNeeded() {
        if (a == null || !Extra.is("bg") || audioServiceRunning) return;
        try {
            Intent i = new Intent(a, Audio.class);
            if (Build.VERSION.SDK_INT >= 26) a.startForegroundService(i);
            else a.startService(i);
            audioServiceRunning = true;
        } catch (Exception e) { }
    }

    static void stopAudioServiceIfNeeded() {
        if (a == null || !audioServiceRunning) return;
        try { a.stopService(new Intent(a, Audio.class)); } catch (Exception e) { }
        audioServiceRunning = false;
    }

    static void toast(final String m) {
        if (a == null) return;
        a.runOnUiThread(new Runnable() { public void run() { Toast.makeText(a, m, Toast.LENGTH_LONG).show(); } });
    }

    public static void back(Activity act) {
        if (full != null) {
            View shown = full;
            WebChromeClient.CustomViewCallback cb = fullCb;
            if (shown.getParent() instanceof ViewGroup) ((ViewGroup) shown.getParent()).removeView(shown);
            full = null; fullCb = null;
            act.getWindow().getDecorView().setSystemUiVisibility(0);
            if (cb != null) cb.onCustomViewHidden();
        } else if (web.canGoBack()) web.goBack();
        else if (tabs.size() > 1) closeTab(web);
        else act.moveTaskToBack(true);
    }

    static void watch() {
        pages.addOnLayoutChangeListener(new View.OnLayoutChangeListener() {
            public void onLayoutChange(View v, int l, int t, int r, int b, int ol, int ot, int or, int ob) { fit(); }
        });
        final Handler h = new Handler();
        h.post(new Runnable() {
            public void run() {
                if (a == null) return;
                if (!inPip && web != null) web.evaluateJavascript("(function(){var v=[].find.call(document.querySelectorAll('video'),"
                    + "function(v){return !v.paused});if(!v)return null;var r=v.getBoundingClientRect();"
                    + "return [r.left,r.top,r.width,r.height,innerWidth]})()", new ValueCallback<String>() {
                    public void onReceiveValue(String j) {
                        if (inPip) return;
                        rect = null;
                        try {
                            org.json.JSONArray x = new org.json.JSONArray(j);
                            float k = web.getWidth() / (float) x.getDouble(4);
                            if (x.getDouble(2) > 0 && x.getDouble(3) > 0) rect = new float[]{
                                (float) x.getDouble(0) * k, (float) x.getDouble(1) * k,
                                (float) x.getDouble(2) * k, (float) x.getDouble(3) * k};
                        } catch (Exception e) { }
                    }
                });
                h.postDelayed(this, 700);
            }
        });
    }

    public static void leave(Activity act) {
        if (rect != null || full != null) {
            pip(act);
            startAudioServiceIfNeeded();
        }
    }

    public static void pip(Activity act) {
        if (Build.VERSION.SDK_INT < 26) { toast("Pop-up butuh Android 8 ke atas"); return; }
        if (rect == null && full == null) { toast("Putar video dulu"); return; }
        float ratio = rect != null && full == null ? rect[2] / rect[3] : 16f / 9;
        ratio = Math.max(0.5f, Math.min(2.3f, ratio));
        try {
            act.enterPictureInPictureMode(new PictureInPictureParams.Builder()
                .setAspectRatio(new android.util.Rational((int) (ratio * 1000), 1000)).build());
        } catch (Exception e) { toast("Pop-up tidak diizinkan"); }
    }

    public static void pipChanged(boolean on) {
        if (on && full == null) web.setLayoutParams(new FrameLayout.LayoutParams(web.getWidth(), web.getHeight()));
        inPip = on;
        int v = on ? View.GONE : View.VISIBLE;
        top.setVisibility(v);
        bottomDock.setVisibility(v);
        mediaBar.setVisibility(on ? View.GONE : (mediaMap.get(web) != null && !mediaMap.get(web).isEmpty() ? View.VISIBLE : View.GONE));
        progress.setVisibility(on ? View.GONE : View.INVISIBLE);
        if (!on) {
            web.setLayoutParams(new FrameLayout.LayoutParams(-1, -1));
            web.setScaleX(1); web.setScaleY(1);
            web.setTranslationX(0); web.setTranslationY(0);
            stopAudioServiceIfNeeded();
        }
    }

    static void fit() {
        if (!inPip || full != null || rect == null) return;
        float k = pages.getWidth() / rect[2];
        web.setPivotX(0); web.setPivotY(0);
        web.setScaleX(k); web.setScaleY(k);
        web.setTranslationX(-rect[0] * k);
        web.setTranslationY(-rect[1] * k);
    }

    static boolean isAd(String h) {
        if (h == null) return false;
        h = h.toLowerCase(Locale.US).trim();
        while (h.length() > 0) {
            if (blocked.contains(h)) return true;
            int dot = h.indexOf('.');
            if (dot < 0) break;
            h = h.substring(dot + 1);
        }
        return false;
    }

    static void loadList(final File f) {
        new Thread() {
            public void run() {
                try {
                    if (!f.exists() || System.currentTimeMillis() - f.lastModified() > 604800000L) {
                        File tmp = new File(f.getPath() + ".tmp");
                        InputStream in = new URL("https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts").openStream();
                        OutputStream out = new FileOutputStream(tmp);
                        byte[] buf = new byte[8192];
                        int n;
                        while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                        out.close(); in.close();
                        tmp.renameTo(f);
                    }
                } catch (Exception e) { }
                try {
                    Set<String> s = new HashSet<String>(blocked);
                    BufferedReader r = new BufferedReader(new FileReader(f));
                    String line;
                    while ((line = r.readLine()) != null) {
                        line = line.trim();
                        if (line.startsWith("0.0.0.0 ") || line.startsWith("127.0.0.1 ")) {
                            String[] fields = line.split("\\s+");
                            if (fields.length > 1 && !fields[1].startsWith("#")) s.add(fields[1].toLowerCase(Locale.US));
                        }
                    }
                    r.close();
                    blocked = s;
                } catch (Exception e) { }
            }
        }.start();
    }
}
EOF

# ---------- Extra.java ----------
cat > java/com/saya/adblock/Extra.java <<'EOF'
package com.saya.adblock;

import android.app.*;
import android.content.*;
import android.database.Cursor;
import android.graphics.*;
import android.net.Uri;
import android.os.*;
import android.text.*;
import android.view.*;
import android.webkit.*;
import android.widget.*;
import java.util.*;

class Extra extends Browser {
    static volatile boolean adblock = true;
    static final Map<WebView, Bitmap> thumbs = new WeakHashMap<WebView, Bitmap>();
    static final Set<WebView> secret = Collections.newSetFromMap(new WeakHashMap<WebView, Boolean>());

    static void visited(WebView v, String u) {
        if (u.startsWith("http") && !secret.contains(v)) add("history", u, v.getTitle());
    }

    static void privateTab() {
        newTab(HOME);
        secret.add(web);
        web.getSettings().setCacheMode(WebSettings.LOAD_NO_CACHE);
        toast("Tab samaran aktif");
    }

    static void home(WebView w) {
        List<String> marks = lines("marks");
        List<String> hist = lines("history");
        StringBuilder h = new StringBuilder();
        h.append("<meta name=viewport content='width=device-width,initial-scale=1'>")
         .append("<style>")
         .append(":root{--bg:#0F1117;--s:#1A1D26;--bd:#2C3140;--ac:#6C8CFF;--tx:#F1F3F9;--mt:#8B92A5}")
         .append("*{box-sizing:border-box;margin:0;padding:0;font-family:system-ui,sans-serif}")
         .append("body{background:var(--bg);color:var(--tx);padding:16px 14px 24px}")
         .append(".hero{background:linear-gradient(135deg,#1E2538,#141824);border:1px solid #2B3142;border-radius:18px;padding:18px;margin-bottom:16px}")
         .append(".hero h2{font-size:17px;margin-bottom:5px}.hero p{font-size:12px;color:var(--mt)}")
         .append(".srch{display:flex;align-items:center;background:var(--s);border:1px solid var(--bd);border-radius:999px;padding:12px 16px;margin-bottom:18px}")
         .append(".srch input{flex:1;background:transparent;border:0;outline:0;color:var(--tx);font-size:14px}")
         .append(".lbl{font-size:11px;letter-spacing:.8px;color:var(--mt);text-transform:uppercase;margin:12px 0 8px}")
         .append(".grid{display:grid;grid-template-columns:repeat(4,1fr);gap:10px}")
         .append(".card{background:var(--s);border:1px solid var(--bd);border-radius:15px;padding:12px 6px;color:var(--tx);text-decoration:none;display:flex;flex-direction:column;align-items:center;gap:7px;font-size:11px}")
         .append(".badge{width:36px;height:36px;border-radius:11px;background:#262D40;color:var(--ac);display:grid;place-items:center;font-weight:700;font-size:15px}")
         .append(".recent{background:var(--s);border:1px solid var(--bd);border-radius:13px;padding:12px 14px;margin-bottom:8px;font-size:13px;color:var(--tx);text-decoration:none;display:block;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}")
         .append(".recent small{display:block;color:var(--mt);font-size:11px;margin-top:2px;overflow:hidden;text-overflow:ellipsis}")
         .append("</style>")
         .append("<div class='hero'><h2>\u2728 Jelajahi Web</h2><p>Akses cepat situs favorit atau lanjutkan tontonan Anda.</p></div>")
         .append("<form class='srch' action='https://www.google.com/search'><span>\uD83D\uDD0D</span><input name=q placeholder='Cari di Google...'></form>")
         .append("<div class='lbl'>Akses Cepat</div><div class='grid'>");

        List<String[]> quick = new ArrayList<String[]>();
        quick.add(new String[]{"https://anoboy.com", "Anoboy", "A"});
        quick.add(new String[]{"https://www.google.com", "Google", "G"});
        quick.add(new String[]{"https://m.youtube.com", "YouTube", "\u25B6"});
        quick.add(new String[]{"https://id.wikipedia.org", "Wikipedia", "W"});
        for (String m : marks) {
            String[] p = m.split("\t");
            if (p.length >= 2 && p[1].length() > 0) quick.add(new String[]{p[0], p[1], p[1].substring(0, 1).toUpperCase()});
            if (quick.size() >= 8) break;
        }
        for (String[] q : quick) {
            h.append("<a class='card' href='").append(TextUtils.htmlEncode(q[0])).append("'>")
             .append("<div class='badge'>").append(TextUtils.htmlEncode(q[2])).append("</div>")
             .append(TextUtils.htmlEncode(q[1])).append("</a>");
        }
        h.append("</div>");

        if (!hist.isEmpty()) {
            h.append("<div class='lbl'>Terakhir Dikunjungi</div>");
            int c = 0;
            for (String item : hist) {
                String[] p = item.split("\t");
                if (p.length < 2 || p[0].length() == 0) continue;
                h.append("<a class='recent' href='").append(TextUtils.htmlEncode(p[0])).append("'>")
                 .append("<b>").append(TextUtils.htmlEncode(p[1])).append("</b>")
                 .append("<small>").append(TextUtils.htmlEncode(p[0])).append("</small></a>");
                if (++c >= 3) break;
            }
        }
        w.loadDataWithBaseURL(null, h.toString(), "text/html", "utf-8", null);
    }

    static SharedPreferences prefs() { return a.getSharedPreferences("p", 0); }

    static boolean is(String k) {
        boolean def = "bg".equals(k);
        return prefs().getBoolean(k, def);
    }

    static void setup(WebView w) {
        WebSettings settings = w.getSettings();
        if (is("desktop")) {
            String current = settings.getUserAgentString();
            java.util.regex.Matcher m = java.util.regex.Pattern.compile("Chrome/([0-9.]+)").matcher(current);
            String version = m.find() ? m.group(1) : "100.0.0.0";
            settings.setUserAgentString("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/" + version + " Safari/537.36");
            settings.setLayoutAlgorithm(WebSettings.LayoutAlgorithm.NORMAL);
        } else {
            settings.setUserAgentString(null);
        }
        settings.setUseWideViewPort(true);
        settings.setLoadWithOverviewMode(true);
        if (Build.VERSION.SDK_INT >= 29)
            w.getSettings().setForceDark(is("dark") ? WebSettings.FORCE_DARK_ON : WebSettings.FORCE_DARK_OFF);
    }

    static List<String> lines(String k) {
        return new ArrayList<String>(Arrays.asList(prefs().getString(k, "").split("\n")));
    }

    static void add(String k, String url, String title) {
        List<String> l = lines(k);
        for (Iterator<String> i = l.iterator(); i.hasNext();) {
            String s = i.next();
            if (s.length() == 0 || s.startsWith(url + "\t")) i.remove();
        }
        l.add(0, url + "\t" + (title == null ? url : title.replace('\n', ' ')));
        if (l.size() > 300) l = l.subList(0, 300);
        prefs().edit().putString(k, TextUtils.join("\n", l)).apply();
    }

    static void saveTabs() {
        StringBuilder s = new StringBuilder();
        for (WebView w : tabs) if (w.getUrl() != null && !secret.contains(w)) s.append(w.getUrl()).append('\n');
        prefs().edit().putString("tabs", s.toString()).apply();
    }

    static void restore() {
        adblock = !is("noblock");
        for (String u : lines("tabs")) if (u.startsWith("http")) newTab(u);
        if (tabs.isEmpty()) newTab(HOME);
    }

    static void flip(String k) {
        prefs().edit().putBoolean(k, !is(k)).apply();
        adblock = !is("noblock");
        for (WebView w : tabs) setup(w);
        if (!k.equals("bg")) web.reload();
    }

    static void showMediaOptions(final WebView source, List<String> rawList) {
        final LinkedHashSet<String> unique = new LinkedHashSet<String>();
        for (String u : rawList) {
            if (u.startsWith("http://") || u.startsWith("https://") || u.startsWith("blob:")) unique.add(u);
        }
        if (unique.isEmpty()) {
            toast("Belum ada URL video terdeteksi. Putar video sebentar lalu coba lagi.");
            return;
        }
        final List<String> urls = new ArrayList<String>(unique);
        String[] labels = new String[urls.size()];
        for (int i = 0; i < urls.size(); i++) {
            String u = urls.get(i);
            String kind = u.contains(".m3u8") ? "HLS (.m3u8)" : u.contains(".mp4") ? "MP4" : u.startsWith("blob:") ? "Blob (MSE)" : "Stream";
            String shortU = u.length() > 55 ? u.substring(0, 55) + "..." : u;
            labels[i] = kind + "\n" + shortU;
        }
        new AlertDialog.Builder(a, AlertDialog.THEME_DEVICE_DEFAULT_DARK)
            .setTitle("Pilih Video untuk Diunduh")
            .setItems(labels, new DialogInterface.OnClickListener() {
                public void onClick(DialogInterface d, int i) {
                    String chosen = urls.get(i);
                    if (chosen.startsWith("blob:")) {
                        toast("URL blob/MSE tidak bisa langsung diunduh.");
                        return;
                    }
                    if (chosen.toLowerCase(Locale.US).contains(".m3u8")) {
                        HlsDownloader.download(a, chosen, source.getSettings().getUserAgentString(),
                            source.getUrl(), CookieManager.getInstance().getCookie(chosen), "video_" + System.currentTimeMillis());
                    } else {
                        download(chosen, source.getSettings().getUserAgentString(), null, "video/mp4");
                    }
                }
            }).show();
    }

    static void menu() {
        String[] items = {"\u2B07 Unduh video yang diputar", "\u2606 Simpan bookmark", "\uD83D\uDCD1 Bookmark", "\uD83D\uDD58 Riwayat",
            "\uD83D\uDD17 Bagikan", "\uD83D\uDD0E Cari di halaman",
            "Pemblokir iklan: " + (is("noblock") ? "MATI" : "NYALA"),
            "Mode desktop: " + (is("desktop") ? "NYALA" : "MATI"),
            "Mode gelap situs: " + (is("dark") ? "NYALA" : "MATI"), "\u23E9 Kecepatan video",
            "\uD83D\uDD76 Tab samaran baru", "\uD83C\uDFA7 Audio latar: " + (is("bg") ? "NYALA" : "MATI")};
        new AlertDialog.Builder(a, AlertDialog.THEME_DEVICE_DEFAULT_DARK)
            .setItems(items, new DialogInterface.OnClickListener() {
                public void onClick(DialogInterface d, int i) {
                    if (i == 0) downloadCurrentVideo();
                    else if (i == 1) { add("marks", web.getUrl(), web.getTitle()); toast("Tersimpan"); }
                    else if (i == 2) saved("marks");
                    else if (i == 3) saved("history");
                    else if (i == 4) a.startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND)
                        .setType("text/plain").putExtra(Intent.EXTRA_TEXT, web.getUrl()), "Bagikan"));
                    else if (i == 5) web.showFindDialog(null, true);
                    else if (i == 6) flip("noblock");
                    else if (i == 7) flip("desktop");
                    else if (i == 8) flip("dark");
                    else if (i == 9) speed();
                    else if (i == 10) privateTab();
                    else flip("bg");
                }
            }).show();
    }

    static void saved(final String key) {
        final List<String> l = lines(key);
        String[] names = new String[l.size()];
        for (int i = 0; i < names.length; i++) names[i] = l.get(i).substring(l.get(i).indexOf('\t') + 1);
        new AlertDialog.Builder(a, AlertDialog.THEME_DEVICE_DEFAULT_DARK)
            .setItems(names, new DialogInterface.OnClickListener() {
                public void onClick(DialogInterface d, int i) {
                    if (l.get(i).contains("\t")) web.loadUrl(l.get(i).split("\t")[0]);
                }
            })
            .setNegativeButton("Hapus semua", new DialogInterface.OnClickListener() {
                public void onClick(DialogInterface d, int i) { prefs().edit().remove(key).apply(); }
            }).show();
    }

    static void speed() {
        final String[] s = {"0.5", "1", "1.25", "1.5", "2"};
        new AlertDialog.Builder(a, AlertDialog.THEME_DEVICE_DEFAULT_DARK)
            .setItems(s, new DialogInterface.OnClickListener() {
                public void onClick(DialogInterface d, int i) {
                    web.evaluateJavascript("document.querySelectorAll('video').forEach(function(v){v.playbackRate=" + s[i] + "})", null);
                }
            }).show();
    }

    static Dialog screen(View content) {
        Dialog d = new Dialog(a, android.R.style.Theme_Black_NoTitleBar);
        d.getWindow().setWindowAnimations(android.R.style.Animation_InputMethod);
        d.setContentView(content);
        d.show();
        return d;
    }

    static void capture() {
        if (web.getWidth() == 0) return;
        Bitmap b = Bitmap.createBitmap(web.getWidth() / 3, web.getWidth() * 4 / 9, Bitmap.Config.RGB_565);
        Canvas c = new Canvas(b);
        c.drawColor(Color.WHITE);
        c.scale(1f / 3, 1f / 3);
        c.translate(-web.getScrollX(), -web.getScrollY());
        web.draw(c);
        thumbs.put(web, b);
    }

    static void tabGrid() {
        capture();
        LinearLayout page = column(BG);
        page.setPadding(dp(10), dp(10), dp(10), dp(10));
        final EditText find = new EditText(a);
        find.setHint("Telusuri tab Anda");
        find.setSingleLine(true);
        find.setTextColor(TEXT);
        find.setHintTextColor(MUTED);
        find.setBackground(roundStroke(SURFACE, BORDER, 24));
        find.setPadding(dp(18), dp(12), dp(18), dp(12));
        page.addView(find);
        final GridLayout grid = new GridLayout(a);
        grid.setColumnCount(2);
        ScrollView sv = new ScrollView(a);
        sv.addView(grid);
        page.addView(sv, new LinearLayout.LayoutParams(-1, 0, 1));
        final Dialog[] d = new Dialog[1];
        TextView addBtn = button(page, "\uFF0B Tab baru", new Runnable() { public void run() { d[0].dismiss(); newTab(HOME); } }, 0);
        addBtn.setBackground(round(ACCENT));
        final Runnable fill = new Runnable() {
            public void run() {
                grid.removeAllViews();
                String q = find.getText().toString().toLowerCase();
                int width = (a.getResources().getDisplayMetrics().widthPixels - dp(20)) / 2;
                for (final WebView w : tabs) {
                    String title = w.getTitle() == null || w.getTitle().length() == 0 ? "Tab baru" : w.getTitle();
                    if (secret.contains(w)) title = "\uD83D\uDD76 " + title;
                    if (!(title + w.getUrl()).toLowerCase().contains(q)) continue;
                    LinearLayout card = column(0);
                    card.setBackground(roundStroke(w == web ? ACCENT : SURFACE, BORDER, 16));
                    card.setPadding(dp(6), dp(2), dp(6), dp(10));
                    LinearLayout head = new LinearLayout(a);
                    TextView name = button(head, title, new Runnable() { public void run() { select(w); d[0].dismiss(); } }, 1);
                    name.setTextSize(13);
                    name.setSingleLine(true);
                    button(head, "\u2715", new Runnable() { public void run() { closeTab(w); d[0].dismiss(); tabGrid(); } }, 0);
                    card.addView(head);
                    ImageView img = new ImageView(a);
                    img.setImageBitmap(thumbs.get(w));
                    img.setBackgroundColor(Color.WHITE);
                    img.setScaleType(ImageView.ScaleType.CENTER_CROP);
                    img.setOnClickListener(new View.OnClickListener() {
                        public void onClick(View v) { select(w); d[0].dismiss(); }
                    });
                    card.addView(img, new LinearLayout.LayoutParams(-1, dp(190)));
                    GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
                    lp.width = width - dp(10);
                    lp.setMargins(dp(5), dp(5), dp(5), dp(5));
                    grid.addView(card, lp);
                }
            }
        };
        find.addTextChangedListener(new TextWatcher() {
            public void beforeTextChanged(CharSequence s, int x, int y, int z) { }
            public void onTextChanged(CharSequence s, int x, int y, int z) { fill.run(); }
            public void afterTextChanged(Editable e) { }
        });
        fill.run();
        d[0] = screen(page);
    }

    static void downloads() {
        final DownloadManager dm = (DownloadManager) a.getSystemService(Context.DOWNLOAD_SERVICE);
        final LinearLayout list = column(BG);
        list.setPadding(dp(14), dp(14), dp(14), dp(14));
        ScrollView sv = new ScrollView(a);
        sv.setBackgroundColor(BG);
        sv.addView(list);
        final Dialog d = screen(sv);
        new Runnable() {
            public void run() {
                if (!d.isShowing()) return;
                list.removeAllViews();
                Cursor c = dm.query(new DownloadManager.Query());
                if (c.getCount() == 0) button(list, "Belum ada unduhan", this, 0);
                while (c.moveToNext()) {
                    final long id = c.getLong(c.getColumnIndex(DownloadManager.COLUMN_ID));
                    int st = c.getInt(c.getColumnIndex(DownloadManager.COLUMN_STATUS));
                    long done = c.getLong(c.getColumnIndex(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR));
                    long all = c.getLong(c.getColumnIndex(DownloadManager.COLUMN_TOTAL_SIZE_BYTES));
                    final String mime = c.getString(c.getColumnIndex(DownloadManager.COLUMN_MEDIA_TYPE));
                    String info = st == 8 ? "Selesai" : st == 16 ? "Gagal" : st == 4 ? "Menunggu jaringan" : "Mengunduh";
                    TextView t = button(list, c.getString(c.getColumnIndex(DownloadManager.COLUMN_TITLE)) + "\n"
                        + info + " \u2022 " + done / 1048576 + (all > 0 ? " / " + all / 1048576 : "") + " MB",
                        new Runnable() { public void run() {
                            Uri u = dm.getUriForDownloadedFile(id);
                            if (u == null) return;
                            try {
                                a.startActivity(new Intent(Intent.ACTION_VIEW).setDataAndType(u, mime)
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION));
                            } catch (Exception e) { toast("Buka lewat File Manager"); }
                        } }, 0);
                    t.setTextSize(14);
                    t.setGravity(Gravity.START);
                    ProgressBar p = new ProgressBar(a, null, android.R.attr.progressBarStyleHorizontal);
                    p.setProgress(st == 8 ? 100 : all > 0 ? (int) (done * 100 / all) : 0);
                    list.addView(p, new LinearLayout.LayoutParams(-1, -2));
                }
                c.close();
                new Handler().postDelayed(this, 1500);
            }
        }.run();
    }
}
EOF

# ---------- AndroidManifest.xml ----------
cat > AndroidManifest.xml <<'EOF'
<manifest xmlns:android="http://schemas.android.com/apk/res/android">
  <uses-permission android:name="android.permission.INTERNET"/>
  <uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="28"/>
  <uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
  <uses-permission android:name="android.permission.FOREGROUND_SERVICE_MEDIA_PLAYBACK"/>
  <uses-permission android:name="android.permission.WAKE_LOCK"/>
  <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
  <application android:label="Browser Pribadi" android:theme="@android:style/Theme.Black.NoTitleBar">
    <activity android:name="com.saya.adblock.Main" android:exported="true"
        android:supportsPictureInPicture="true" android:launchMode="singleTask"
        android:configChanges="orientation|screenSize|smallestScreenSize|screenLayout|keyboardHidden|uiMode">
      <intent-filter>
        <action android:name="android.intent.action.MAIN"/>
        <category android:name="android.intent.category.LAUNCHER"/>
      </intent-filter>
    </activity>
    <service android:name="com.saya.adblock.Audio" android:exported="false"
        android:foregroundServiceType="mediaPlayback"/>
  </application>
</manifest>
EOF

# ---------- Gradle files ----------
cat > settings.gradle <<'EOF'
pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement { repositories { google(); mavenCentral() } }
rootProject.name = 'browser'
EOF

cat > build.gradle <<'EOF'
plugins { id 'com.android.application' version '8.5.2' }
android {
    namespace 'com.saya.adblock'
    compileSdk 34
    defaultConfig {
        applicationId 'com.saya.browserpribadi'
        minSdk 24
        targetSdk 32
        versionCode 4
        versionName '2.2'
    }
    sourceSets { main {
        manifest.srcFile 'AndroidManifest.xml'
        java.srcDirs = ['java']
        res.srcDirs = ['res']
    } }
    compileOptions {
        sourceCompatibility JavaVersion.VERSION_17
        targetCompatibility JavaVersion.VERSION_17
    }
    lint { checkReleaseBuilds false }
}
EOF

# ---------- GitHub Actions ----------
cat > .github/workflows/build.yml <<'EOF'
name: Build APK
on: [push, workflow_dispatch]
jobs:
  build:
    runs-on: ubuntu-22.04
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: {distribution: temurin, java-version: '17'}
      - uses: gradle/actions/setup-gradle@v4
        with: {gradle-version: '8.7'}
      - run: gradle assembleDebug
      - uses: actions/upload-artifact@v4
        with: {name: apk, path: build/outputs/apk/debug/*.apk}
EOF

printf '.buildozer/\nbin/\nbuild/\n.gradle/\n' > .gitignore

# Icon (opsional)
if [ -f icon.png ]; then
  mkdir -p res/drawable-nodpi
  cp icon.png res/drawable-nodpi/app_icon.png
  sed -i 's|<application |<application android:icon="@drawable/app_icon" |' AndroidManifest.xml
fi

echo "=== BUILD SCRIPT v2.2 SELESAI ==="
echo "Total file Java yang dibuat:"
ls -1 java/com/saya/adblock/*.java | wc -l
echo "Detail:"
ls -la java/com/saya/adblock/
