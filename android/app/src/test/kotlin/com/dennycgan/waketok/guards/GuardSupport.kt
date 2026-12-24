package com.dennycgan.waketok.guards

import java.io.File

internal const val ROOT_PACKAGE = "com.dennycgan.waketok"

internal val FEATURE_PACKAGES =
    setOf("permission", "library", "image", "playback", "mutation", "share")

internal val ALLOWED_PACKAGES =
    FEATURE_PACKAGES + setOf("host", "generated")

internal data class SourceFile(
    val relativePath: String,
    val text: String,
)

internal fun appDir(): File {
    val cwd = File(System.getProperty("user.dir") ?: ".")
    val candidates =
        listOf(
            cwd,
            File(cwd, "app"),
            cwd.parentFile,
        )
    for (candidate in candidates) {
        if (candidate != null && File(candidate, "build.gradle.kts").isFile) {
            return candidate
        }
    }
    throw AssertionError(
        "Could not find the Android app module from user.dir=${cwd.path}. " +
            "Run the unit tests from the app module.",
    )
}

internal fun failIfEmpty(kind: String, files: Collection<*>) {
    if (files.isEmpty()) {
        throw AssertionError(
            "$kind guard scanned 0 files. The test must fail rather than skip " +
                "when nothing was checked.",
        )
    }
}

internal fun failIfViolations(violations: List<String>) {
    if (violations.isNotEmpty()) {
        throw AssertionError(violations.joinToString(separator = "\n"))
    }
}

internal fun assertReports(violations: List<String>, needle: String) {
    if (violations.none { it.contains(needle) }) {
        throw AssertionError("Expected a violation containing '$needle', got: $violations")
    }
}

internal fun collectMainSources(appDir: File): List<SourceFile> {
    val src = File(appDir, "src")
    if (!src.isDirectory) {
        throw AssertionError("Missing source directory: ${src.path}")
    }
    val files = mutableListOf<SourceFile>()
    src.walkTopDown().forEach { file ->
        if (!file.isFile) return@forEach
        val relative = file.relativeTo(appDir).invariantSeparatorsPath
        val parts = relative.split('/')
        if (parts.size < 2 || parts[0] != "src") return@forEach
        if (parts[1] == "test" || parts[1] == "androidTest") return@forEach
        if (file.name == "GeneratedPluginRegistrant.java") return@forEach
        if (file.extension != "kt" && file.extension != "java") return@forEach
        files += SourceFile(relative, file.readText())
    }
    return files
}

internal fun packageBucket(packageName: String): String? {
    if (packageName == ROOT_PACKAGE) return "root"
    if (!packageName.startsWith("$ROOT_PACKAGE.")) return null
    val first = packageName.removePrefix("$ROOT_PACKAGE.").substringBefore('.')
    return if (first in ALLOWED_PACKAGES) first else null
}

internal fun expectedPackageFromPath(relativePath: String): String? {
    val markerKotlin = "/kotlin/"
    val markerJava = "/java/"
    val normalised = relativePath.replace('\\', '/')
    val marker =
        when {
            normalised.contains(markerKotlin) -> markerKotlin
            normalised.contains(markerJava) -> markerJava
            else -> return null
        }
    val after = normalised.substringAfter(marker)
    val directory = after.substringBeforeLast('/', missingDelimiterValue = "")
    if (directory.isEmpty()) return null
    return directory.replace('/', '.')
}
