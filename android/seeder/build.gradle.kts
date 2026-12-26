plugins {
    alias(libs.plugins.android.application)
}

// Writes made-up records into Health Connect on an emulator, as a scale or a
// watch's app would. Never published. It is an app of its own because Android
// treats the maps of an app's own workouts differently from another app's.
android {
    namespace = "com.pulshealth.seeder"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    defaultConfig {
        applicationId = "com.pulshealth.seeder"
        minSdk = 34
        targetSdk = 36
        versionCode = 1
        versionName = "1"
    }
    lint { disable += setOf("HardcodedText", "MissingApplicationIcon") }
}

dependencies {
    implementation(project(":madeup"))
    implementation(libs.health.connect)
    implementation(libs.activity.compose)
    implementation(libs.coroutines.core)
}
