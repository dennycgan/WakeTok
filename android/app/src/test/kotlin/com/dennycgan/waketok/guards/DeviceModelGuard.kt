package com.dennycgan.waketok.guards

internal object DeviceModelGuard {
    private val forbiddenFields =
        listOf(
            "MODEL",
            "MANUFACTURER",
            "BRAND",
            "DEVICE",
            "PRODUCT",
            "HARDWARE",
            "BOARD",
            "FINGERPRINT",
            "SOC_MODEL",
            "SOC_MANUFACTURER",
        )

    private val fieldAlt = forbiddenFields.joinToString("|")
    private val buildField =
        Regex("""\b(?:android\.os\.)?Build\.(?:$fieldAlt)\b""")
    private val importBuildField =
        Regex("""(?m)^\s*import\s+android\.os\.Build\.(?:$fieldAlt)\b""")
    private val importBuildStar =
        Regex("""(?m)^\s*import\s+android\.os\.Build\.\*""")
    private val importBuildAlias =
        Regex("""(?m)^\s*import\s+android\.os\.Build\s+as\s+[A-Za-z_][\w]*""")
    private val typealiasBuild =
        Regex("""\btypealias\s+[A-Za-z_][\w]*\s*=\s*(?:android\.os\.)?Build\b""")
    private val productProperty = Regex("""ro\.product\.""")

    fun check(relativePath: String, source: String): List<String> {
        val violations = mutableListOf<String>()
        if (buildField.containsMatchIn(source) || importBuildField.containsMatchIn(source)) {
            violations +=
                "$relativePath: device-model guard: do not read Build model, manufacturer, " +
                    "brand or similar identity fields. Decide by API level or capability, " +
                    "using Build.VERSION or Build.VERSION_CODES."
        }
        if (importBuildStar.containsMatchIn(source)) {
            violations +=
                "$relativePath: device-model guard: import android.os.Build.* is not allowed. " +
                    "Import only Build.VERSION or Build.VERSION_CODES if needed."
        }
        if (importBuildAlias.containsMatchIn(source) || typealiasBuild.containsMatchIn(source)) {
            violations +=
                "$relativePath: device-model guard: aliasing android.os.Build is not allowed. " +
                    "Use Build.VERSION or Build.VERSION_CODES directly."
        }
        if (productProperty.containsMatchIn(source)) {
            violations +=
                "$relativePath: device-model guard: do not read ro.product. system properties. " +
                    "Decide by API level or capability."
        }
        return violations
    }
}
