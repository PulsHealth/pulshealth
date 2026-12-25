plugins {
    alias(libs.plugins.android.library)
}

// Made-up records, for the tests here and for the seeder. No published app
// contains them.
android {
    namespace = "com.pulshealth.madeup"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    defaultConfig { minSdk = 34 }
}

dependencies {
    api(libs.health.connect)
}
