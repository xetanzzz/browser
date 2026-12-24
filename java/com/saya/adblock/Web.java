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
