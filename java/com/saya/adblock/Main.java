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
