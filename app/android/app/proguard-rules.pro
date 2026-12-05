# R8 keep rules for OptiBook release builds.
# Flutter, Firebase and the plugins ship their own consumer rules; add app-specific ones here.

# Flutter's deferred-components support references Play Core, which this app doesn't bundle.
-dontwarn com.google.android.play.core.**

# ML Kit text recognition (Scan Rx): only the Latin model is bundled. The plugin also
# references the optional Chinese, Devanagari, Japanese and Korean recognisers, which
# are deliberately not included (each adds several MB).
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
