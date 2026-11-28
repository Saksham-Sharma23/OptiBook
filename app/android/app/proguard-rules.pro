# R8 keep rules for OptiBook release builds.
# Flutter, Firebase and the plugins ship their own consumer rules; add app-specific ones here.

# Flutter's deferred-components support references Play Core, which this app doesn't bundle.
-dontwarn com.google.android.play.core.**
