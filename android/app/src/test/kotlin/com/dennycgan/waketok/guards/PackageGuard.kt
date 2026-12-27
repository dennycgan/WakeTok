package com.dennycgan.waketok.guards

internal object PackageGuard {
    private val packageDecl = Regex("""(?m)^\s*package\s+([A-Za-z_][\w.]*)""")
    private val waketokRef =
        Regex("""\b${Regex.escape(ROOT_PACKAGE)}(?:\.[A-Za-z_][\w]*)*""")

    fun check(relativePath: String, source: String): List<String> {
        val violations = mutableListOf<String>()
        val declared = packageDecl.find(source)?.groupValues?.get(1)
        if (declared == null) {
            violations +=
                "$relativePath: package guard: missing package declaration. " +
                    "Declare the package that matches the directory."
            return violations
        }

        val expected = expectedPackageFromPath(relativePath)
        if (expected != null && declared != expected) {
            violations +=
                "$relativePath: package guard: package '$declared' does not match " +
                    "directory package '$expected'. Move the file or fix the declaration."
        }

        val bucket = packageBucket(declared)
        if (bucket == null) {
            violations +=
                "$relativePath: package guard: package '$declared' is not on the " +
                    "allowed list (root, host, permission, library, image, playback, " +
                    "mutation, share, generated)."
            return violations
        }

        if (bucket == "generated") {
            return violations
        }

        val refs = waketokRef.findAll(source).map { it.value }.toSet()
        for (ref in refs) {
            val refBucket = referencedBucket(ref) ?: continue
            if (refBucket == bucket) continue
            if (bucket == "host") {
                continue
            }
            if (bucket == "root") {
                if (refBucket == "generated") {
                    violations +=
                        "$relativePath: package guard: only host may reference generated " +
                            "code, but found '$ref'. Move the generated-code use into host."
                }
                continue
            }
            if (bucket in FEATURE_PACKAGES) {
                when (refBucket) {
                    "root" -> Unit
                    bucket -> Unit
                    "host", "generated" ->
                        violations +=
                            "$relativePath: package guard: feature package '$bucket' must " +
                                "not reference '$ref'. Only host may use host or generated types."
                    in FEATURE_PACKAGES ->
                        violations +=
                            "$relativePath: package guard: feature package '$bucket' must " +
                                "not reference '$ref'. Feature packages must not call each other."
                }
            }
        }
        return violations
    }

    private fun referencedBucket(reference: String): String? {
        if (reference == ROOT_PACKAGE) return "root"
        if (!reference.startsWith("$ROOT_PACKAGE.")) return null
        val first = reference.removePrefix("$ROOT_PACKAGE.").substringBefore('.')
        return when {
            first == "R" || first == "BuildConfig" -> "root"
            first in ALLOWED_PACKAGES -> first
            else -> "root"
        }
    }
}
