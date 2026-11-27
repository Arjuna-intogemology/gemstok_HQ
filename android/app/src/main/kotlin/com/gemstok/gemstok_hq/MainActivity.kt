package com.gemstok.gemstok_hq

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity

// FlutterFragmentActivity: needed for the fingerprint / face sheet (local_auth).
// FLAG_SECURE: HQ Mini's screen never shows in the recent-apps list and can't be screenshotted or recorded.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
    }
}
