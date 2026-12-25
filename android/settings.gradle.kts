pluginManagement {
    repositories {
        google {
            // Google's packages from Google, everything else from Maven Central.
            content {
                includeGroupAndSubgroups("androidx")
                includeGroupAndSubgroups("com.android")
                includeGroupAndSubgroups("com.google.android")
            }
        }
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode = RepositoriesMode.FAIL_ON_PROJECT_REPOS
    repositories {
        google {
            content {
                includeGroupAndSubgroups("androidx")
                includeGroupAndSubgroups("com.android")
                includeGroupAndSubgroups("com.google.android")
            }
        }
        // Google's copy of Maven Central, which itself turns GitHub's shared
        // machines away when they ask too often. What the copy lacks comes
        // from the original.
        maven("https://maven-central.storage-download.googleapis.com/maven2/")
        mavenCentral()
    }
}

rootProject.name = "PulsHealthAndroid"
include(":core", ":sync", ":app", ":seeder", ":madeup")
