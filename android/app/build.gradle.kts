plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.dennycgan.waketok"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.dennycgan.waketok"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 29
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
        // The Flutter plugin copies "profile" from "debug" before the suffix
        // above is set, so profile needs its own. Without it, a profile build
        // would take the release application id.
        getByName("profile") {
            applicationIdSuffix = ".profile"
        }
    }
}

// A release package must never be unsigned or signed with the debug key. The
// check is attached to release packaging only, so debug and profile builds,
// tests and manifest merging need no signing setup. The owner's signing config
// is added in Cap A9.
val releaseSigning = android.buildTypes.getByName("release").signingConfig
val releaseSigningReady =
    releaseSigning != null && releaseSigning != android.signingConfigs.getByName("debug")

val checkReleaseSigning = tasks.register("checkReleaseSigning") {
    val ready = releaseSigningReady
    doLast {
        if (!ready) {
            throw GradleException(
                "Release signing is not configured. Only the owner builds signed " +
                    "releases. Use a debug or profile build instead.",
            )
        }
    }
}

tasks.named { it in setOf("packageRelease", "packageReleaseBundle", "signReleaseBundle") }
    .configureEach { dependsOn(checkReleaseSigning) }

flutter {
    source = "../.."
}

dependencies {
    implementation("androidx.media3:media3-exoplayer:1.11.2")
    implementation("androidx.exifinterface:exifinterface:1.4.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")
    testImplementation("junit:junit:4.13.2")
}

// The guards read these files directly, so Gradle must treat them as inputs.
// Otherwise a changed manifest could be reported as up to date and not checked.
tasks.withType<Test>().configureEach {
    inputs.file("build.gradle.kts")
    inputs.dir("src")
    testLogging {
        events("failed")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
}

// The release manifest guard checks the merged result, including everything
// that plugins and libraries add. Merging needs no signing.
androidComponents {
    onVariants(selector().withBuildType("release")) { variant ->
        val merged = variant.artifacts.get(com.android.build.api.artifact.SingleArtifact.MERGED_MANIFEST)
        tasks.withType<Test>().configureEach {
            inputs.file(merged)
            jvmArgumentProviders.add(
                CommandLineArgumentProvider {
                    listOf("-Dwaketok.releaseManifest=${merged.get().asFile.absolutePath}")
                },
            )
        }
    }
}
