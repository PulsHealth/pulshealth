plugins {
    alias(libs.plugins.android.application)
    alias(libs.plugins.kotlin.compose)
}

// The upload key stays on the maintainer's computer, named in
// ~/.gradle/gradle.properties. Without it the release is built unsigned.
val uploadKey = providers.gradleProperty("pulsUploadKey").orNull

android {
    namespace = "com.pulshealth.app"
    compileSdk { version = release(37) { minorApiLevel = 2 } }
    defaultConfig {
        applicationId = "com.pulshealth.app"
        minSdk = 34
        // 37 needs a permission of its own to reach a server at home.
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
    }
    buildFeatures {
        compose = true
        buildConfig = true
    }
    signingConfigs {
        if (uploadKey != null) create("upload") {
            storeFile = file(uploadKey)
            storePassword = providers.gradleProperty("pulsUploadKeyPassword").get()
            keyAlias = "upload"
            keyPassword = storePassword
        }
    }
    buildTypes {
        // The store version speaks https only, also on the home network (Google
        // Play wants health data encrypted). To allow local http again, set both
        // to true for release: ServerAddress still refuses it for the internet.
        debug {
            buildConfigField("boolean", "PLAIN_HTTP", "true")
            manifestPlaceholders["plainHttp"] = true
        }
        release {
            buildConfigField("boolean", "PLAIN_HTTP", "false")
            manifestPlaceholders["plainHttp"] = false
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
            signingConfig = signingConfigs.findByName("upload")
        }
        // The store version's code, shrunk the same way, for e2e/run.py: with
        // every type, and http to the server beside the emulator.
        create("shrunk") {
            initWith(getByName("release"))
            matchingFallbacks += "release"
            signingConfig = signingConfigs.getByName("debug")
            buildConfigField("boolean", "PLAIN_HTTP", "true")
            manifestPlaceholders["plainHttp"] = true
        }
    }
    testOptions.unitTests {
        isIncludeAndroidResources = true
        all {
            it.maxHeapSize = "2g"
            // It draws pictures from a file and checks nothing. Even skipped, it
            // would download all of Android first.
            if (System.getenv("PULS_SAMPLE_RECORDS") == null) it.exclude("**/explore/PicturesTest*", "**/DesignPicturesTest*")
        }
    }
    lint {
        warningsAsErrors = true
        disable += setOf("GradleDependency", "NewerVersionAvailable", "AndroidGradlePluginVersion", "OldTargetApi")
    }
}

dependencies {
    implementation(project(":sync"))
    implementation(libs.health.connect)
    implementation(libs.activity.compose)
    implementation(platform(libs.compose.bom))
    implementation(libs.compose.material3)
    implementation(libs.navigation.compose)
    implementation(libs.browser)
    implementation(libs.camera.camera2)
    implementation(libs.camera.view)
    implementation(libs.work)
    debugImplementation(libs.compose.ui.test.manifest)
    testImplementation(libs.junit)
    testImplementation(libs.robolectric)
    testImplementation(platform(libs.compose.bom))
    testImplementation(libs.compose.ui.test)
}
