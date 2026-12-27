package com.dennycgan.waketok.guards

import org.junit.Test

class PackageGuardTest {
    @Test
    fun featurePackageMustNotCallAnotherFeaturePackage() {
        val source =
            """
            package com.dennycgan.waketok.library
            import com.dennycgan.waketok.playback.Player
            class LibrarySample
            """.trimIndent()
        assertReports(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/library/LibrarySample.kt",
                source,
            ),
            "must not call each other",
        )
    }

    @Test
    fun packageMustMatchDirectory() {
        val source =
            """
            package com.dennycgan.waketok.playback
            class LibrarySample
            """.trimIndent()
        assertReports(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/library/LibrarySample.kt",
                source,
            ),
            "does not match directory package",
        )
    }

    @Test
    fun unlistedPackageIsReported() {
        val source =
            """
            package com.dennycgan.waketok.storage
            class StorageSample
            """.trimIndent()
        assertReports(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/storage/StorageSample.kt",
                source,
            ),
            "is not on the allowed list",
        )
    }

    @Test
    fun featurePackageMustNotReferenceHost() {
        val source =
            """
            package com.dennycgan.waketok.library
            import com.dennycgan.waketok.host.PhotoHost
            class LibrarySample
            """.trimIndent()
        assertReports(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/library/LibrarySample.kt",
                source,
            ),
            "must not reference",
        )
    }

    @Test
    fun featurePackageMustNotReferenceGenerated() {
        val source =
            """
            package com.dennycgan.waketok.library
            import com.dennycgan.waketok.generated.PhotoLibraryApi
            class LibrarySample
            """.trimIndent()
        assertReports(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/library/LibrarySample.kt",
                source,
            ),
            "must not reference",
        )
    }

    @Test
    fun rootPackageMustNotReferenceGenerated() {
        val source =
            """
            package com.dennycgan.waketok
            import com.dennycgan.waketok.generated.PhotoLibraryApi
            class RootSample
            """.trimIndent()
        assertReports(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/RootSample.kt",
                source,
            ),
            "only host may reference generated",
        )
    }

    @Test
    fun fullyQualifiedNameIsReportedWithoutImport() {
        val source =
            """
            package com.dennycgan.waketok.library
            class LibrarySample {
                val player = com.dennycgan.waketok.playback.Player()
            }
            """.trimIndent()
        assertReports(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/library/LibrarySample.kt",
                source,
            ),
            "must not call each other",
        )
    }

    @Test
    fun compliantSampleMayReferenceRootPackage() {
        val source =
            """
            package com.dennycgan.waketok.library
            import com.dennycgan.waketok.MainActivity
            class LibrarySample(val activity: MainActivity)
            """.trimIndent()
        failIfViolations(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/library/LibrarySample.kt",
                source,
            ),
        )
    }

    @Test
    fun hostMayReferenceGenerated() {
        val source =
            """
            package com.dennycgan.waketok.host
            import com.dennycgan.waketok.generated.PhotoLibraryApi
            class PhotoHost
            """.trimIndent()
        failIfViolations(
            PackageGuard.check(
                "src/main/kotlin/com/dennycgan/waketok/host/PhotoHost.kt",
                source,
            ),
        )
    }

    @Test
    fun realSourcesPass() {
        val files = collectMainSources(appDir())
        failIfEmpty("package", files)
        val violations = files.flatMap { PackageGuard.check(it.relativePath, it.text) }
        failIfViolations(violations)
    }
}
