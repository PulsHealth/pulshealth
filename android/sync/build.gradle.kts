plugins {
    alias(libs.plugins.android.library)
}

// Health Connect, storage and scheduling: what the two apps will share.
android {
    namespace = "com.pulshealth.sync"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    defaultConfig { minSdk = 34 }
    testOptions { unitTests.isReturnDefaultValues = true }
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
    testImplementation(project(":madeup"))
    testImplementation(libs.junit)
}

tasks.withType<Test>().configureEach {
    val upload = rootProject.file("../docs/protocol/fixtures/records/every-type.ndjson")
    inputs.file(upload).withPropertyName("everyType")
    systemProperty("puls.everyType", upload.path)
}
