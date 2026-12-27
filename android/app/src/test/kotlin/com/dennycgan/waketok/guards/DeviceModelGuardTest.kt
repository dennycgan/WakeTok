package com.dennycgan.waketok.guards

import org.junit.Test

class DeviceModelGuardTest {
    @Test
    fun forbiddenBuildFieldIsReported() {
        val source =
            """
            package com.dennycgan.waketok
            class Probe {
                val identity = android.os.Build.MODEL
            }
            """.trimIndent()
        assertReports(
            DeviceModelGuard.check("src/main/kotlin/com/dennycgan/waketok/Probe.kt", source),
            "do not read Build model",
        )
    }

    @Test
    fun buildStarImportIsReported() {
        val source =
            """
            package com.dennycgan.waketok
            import android.os.Build.*
            class Probe
            """.trimIndent()
        assertReports(
            DeviceModelGuard.check("src/main/kotlin/com/dennycgan/waketok/Probe.kt", source),
            "import android.os.Build.* is not allowed",
        )
    }

    @Test
    fun buildAliasIsReported() {
        val source =
            """
            package com.dennycgan.waketok
            import android.os.Build as DeviceBuild
            class Probe
            """.trimIndent()
        assertReports(
            DeviceModelGuard.check("src/main/kotlin/com/dennycgan/waketok/Probe.kt", source),
            "aliasing android.os.Build is not allowed",
        )
    }

    @Test
    fun productSystemPropertyIsReported() {
        val source =
            """
            package com.dennycgan.waketok
            class Probe {
                val key = "ro.product.board"
            }
            """.trimIndent()
        assertReports(
            DeviceModelGuard.check("src/main/kotlin/com/dennycgan/waketok/Probe.kt", source),
            "do not read ro.product.",
        )
    }

    @Test
    fun versionFieldsAreAllowed() {
        val source =
            """
            package com.dennycgan.waketok
            class Probe {
                val sdk = android.os.Build.VERSION.SDK_INT
                val code = android.os.Build.VERSION_CODES.Q
            }
            """.trimIndent()
        failIfViolations(
            DeviceModelGuard.check("src/main/kotlin/com/dennycgan/waketok/Probe.kt", source),
        )
    }

    @Test
    fun realSourcesPass() {
        val files = collectMainSources(appDir())
        failIfEmpty("device-model", files)
        val violations = files.flatMap { DeviceModelGuard.check(it.relativePath, it.text) }
        failIfViolations(violations)
    }
}
