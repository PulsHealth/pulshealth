plugins {
    alias(libs.plugins.android.library)
}

// Health Connect, storage and scheduling: what the two apps will share.
android {
    namespace = "com.pulshealth.sync"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    defaultConfig { minSdk = 34 }
    lint {
        warningsAsErrors = true
        disable += setOf("GradleDependency", "NewerVersionAvailable", "AndroidGradlePluginVersion")
    }
}

dependencies {
    api(project(":core"))
    implementation(libs.serialization.json)
    implementation(libs.health.connect)
    implementation(libs.work)
}
