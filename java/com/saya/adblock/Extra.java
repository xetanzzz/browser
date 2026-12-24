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
