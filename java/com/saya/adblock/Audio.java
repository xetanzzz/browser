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
