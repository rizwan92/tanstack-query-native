// tanstack-query-native (Kotlin): query-core (pure JVM) and query-compose (Android, Jetpack Compose).
plugins {
    alias(libs.plugins.kotlin.jvm) apply false
    alias(libs.plugins.android.library) apply false
    alias(libs.plugins.kotlin.compose) apply false
    alias(libs.plugins.maven.publish) apply false
}

// Every published module: Maven Central coordinates and package details (.github/workflows/release.yml publishes).
// Version: gradle.properties. Signing only when a key is given (CI), so publishToMavenLocal works without one.
subprojects {
    // The project's own group too: apps that build this repo with includeBuild match dependencies on it.
    group = "io.github.rizwan92.querynative"
    plugins.withId("com.vanniktech.maven.publish") {
        extensions.configure<com.vanniktech.maven.publish.MavenPublishBaseExtension> {
            coordinates(groupId = group.toString(), artifactId = project.name)
            publishToMavenCentral(automaticRelease = true)
            if (providers.gradleProperty("signingInMemoryKey").isPresent) signAllPublications()
            pom {
                name.set("tanstack-query-native ${project.name}")
                description.set("TanStack Query's server-state model for Kotlin and Jetpack Compose.")
                inceptionYear.set("2026")
                url.set("https://github.com/rizwan92/tanstack-query-native")
                licenses {
                    license {
                        name.set("MIT License")
                        url.set("https://opensource.org/licenses/MIT")
                    }
                }
                developers {
                    developer {
                        id.set("rizwan92")
                        url.set("https://github.com/rizwan92")
                    }
                }
                scm {
                    url.set("https://github.com/rizwan92/tanstack-query-native")
                    connection.set("scm:git:https://github.com/rizwan92/tanstack-query-native.git")
                    developerConnection.set("scm:git:ssh://git@github.com/rizwan92/tanstack-query-native.git")
                }
            }
        }
    }
}
