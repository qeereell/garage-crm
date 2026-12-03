package com.garazh.garage_crm

import android.os.Bundle
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import io.flutter.embedding.android.FlutterActivity

/**
 * Edge-to-edge + display cutout for tall FHD+ phones
 * (Xiaomi Redmi Note 14: 1080×2400 ≈ 19.5:9, teardrop notch, HyperOS).
 *
 * Flutter consumes system bar / cutout insets via MediaQuery and SafeArea /
 * Scaffold. This Activity only makes the window draw behind system bars and
 * ensures DisplayCutoutCompat insets are delivered to the Flutter engine.
 */
class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        WindowCompat.setDecorFitsSystemWindows(window, false)
        super.onCreate(savedInstanceState)

        val content = findViewById<android.view.View>(android.R.id.content)
        ViewCompat.setOnApplyWindowInsetsListener(content) { _, insets ->
            // Touch cutout + systemBars so OEM (HyperOS) always computes them.
            // Do not pad the Android root — Flutter layout owns safe zones.
            insets.getInsets(
                WindowInsetsCompat.Type.systemBars() or
                    WindowInsetsCompat.Type.displayCutout(),
            )
            insets
        }
        ViewCompat.requestApplyInsets(content)
    }
}
