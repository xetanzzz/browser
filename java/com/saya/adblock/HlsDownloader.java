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
