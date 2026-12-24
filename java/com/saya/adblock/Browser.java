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
