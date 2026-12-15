pluginManagement {
    repositories {
        google {
            content {
                includeGroupByRegex("com\\.android.*")
                includeGroupByRegex("com\\.google.*")
                includeGroupByRegex("androidx.*")
            }
        }
        // The Kotlin plugin marker is pinned to Maven Central. The Plugin Portal serves a different
        // (generated) copy of the same POM whose checksum is not in verification-metadata.xml, so a
        // fallback to the Portal fails dependency verification.
        exclusiveContent {
            forRepository { mavenCentral() }
            filter { includeGroup("org.jetbrains.kotlin.android") }
        }
        mavenCentral()
        gradlePluginPortal()
    }
}

dependencyResolutionManagement {
    repositoriesMode.set(RepositoriesMode.FAIL_ON_PROJECT_REPOS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "NOOP"
include(":app")
