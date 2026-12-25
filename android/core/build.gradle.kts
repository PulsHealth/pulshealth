plugins {
    alias(libs.plugins.kotlin.jvm)
    alias(libs.plugins.kotlin.serialization)
}

// Plain Kotlin, without anything from Android: the upload format, the rules
// for when progress may be saved, and links. It runs and is tested on any
// computer with a JDK.
kotlin {
    jvmToolchain(21)
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    api(libs.coroutines.core)
    implementation(libs.serialization.json)
    testImplementation(libs.junit)
    testImplementation(libs.coroutines.test)
}

tasks.test {
    // The vocabulary the server and the app share.
    inputs.files(rootProject.file("../docs/protocol/metrics.json")).withPropertyName("metrics")
    systemProperty("puls.metrics", rootProject.file("../docs/protocol/metrics.json").path)
    // What the iPhone app knows, for requests that it has to accept.
    inputs.file(rootProject.file("../docs/protocol/catalog.json")).withPropertyName("catalog")
    systemProperty("puls.catalog", rootProject.file("../docs/protocol/catalog.json").path)
    // The CSV columns the iPhone app, this one and the server share.
    inputs.file(rootProject.file("../docs/export.md")).withPropertyName("export")
    systemProperty("puls.export", rootProject.file("../docs/export.md").path)
}
