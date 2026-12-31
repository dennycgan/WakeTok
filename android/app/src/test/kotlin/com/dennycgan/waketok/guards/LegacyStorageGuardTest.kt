package com.dennycgan.waketok.guards

import java.io.File
import org.junit.Test

class LegacyStorageGuardTest {
    private fun manifest(attribute: String) =
        """<manifest xmlns:android="http://schemas.android.com/apk/res/android"><application $attribute /></manifest>"""

    @Test
    fun missingOrFalseIsReported() {
        for (attribute in listOf("", """android:requestLegacyExternalStorage="false"""")) {
            assertReports(
                ManifestGuard.checkLegacyStorage("sample", manifest(attribute)),
                "requestLegacyExternalStorage must be true",
            )
        }
    }

    @Test
    fun mainManifestRequestsLegacyStorage() {
        val xml = readRequired(File(appDir(), "src/main/AndroidManifest.xml"), "main manifest")
        failIfViolations(ManifestGuard.checkLegacyStorage("src/main/AndroidManifest.xml", xml))
    }

    @Test
    fun mergedReleaseManifestRequestsLegacyStorage() {
        val path = System.getProperty("waketok.releaseManifest")
        if (path.isNullOrBlank()) throw AssertionError("waketok.releaseManifest is missing")
        val xml = readRequired(File(path), "merged release manifest")
        failIfViolations(ManifestGuard.checkLegacyStorage("merged release manifest", xml))
    }
}
