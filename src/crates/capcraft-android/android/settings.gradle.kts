pluginManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        // The Plugin Portal before Maven Central, deliberately. The portal mirrors the Kotlin
        // plugin markers and serves them from its own CDN; Maven Central answers these same
        // requests with 429 Too Many Requests from shared CI addresses (measured on run
        // 47844922250: portal 200, repo.maven.apache.org 429), and a 429 on the first
        // repository stops the marker being found at all.
        gradlePluginPortal()
        mavenCentral()
    }
}

@Suppress("UnstableApiUsage")
dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        // Same rate-limit reasoning as pluginManagement above: the portal mirrors Maven Central's
        // publication set for the Kotlin artifacts, so it answers first and the rate-limited
        // origin is the fallback rather than the first stop.
        gradlePluginPortal()
        mavenCentral()
    }
}

rootProject.name = "CapCraft"
include(":app")
