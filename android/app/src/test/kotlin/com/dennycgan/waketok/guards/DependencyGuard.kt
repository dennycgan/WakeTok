package com.dennycgan.waketok.guards

internal object DependencyGuard {
    private val allowed =
        mapOf(
            "androidx.media3:media3-exoplayer:1.11.2" to null,
            "androidx.exifinterface:exifinterface:1.4.1" to null,
            "org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1" to null,
            "androidx.core:core-ktx:1.17.0" to null,
            "junit:junit:4.13.2" to "testImplementation",
        )

    private val recognized =
        Regex("""^([A-Za-z][A-Za-z0-9]*)\s*\(\s*"([^"]+)"\s*\)$""")

    fun check(relativePath: String, gradleText: String): List<String> {
        val violations = mutableListOf<String>()
        val blocks = findDependenciesBlocks(gradleText)
        if (blocks.isEmpty()) {
            violations +=
                "$relativePath: dependency guard: no dependencies block found. " +
                    "Declare only the approved direct dependencies."
            return violations
        }
        if (blocks.size != 1) {
            violations +=
                "$relativePath: dependency guard: found ${blocks.size} dependencies blocks. " +
                    "Keep a single dependencies block."
        }

        val outside = textOutsideBlocks(gradleText, blocks)
        if (outside.contains("dependencies.")) {
            violations +=
                "$relativePath: dependency guard: dependencies. outside the dependencies " +
                    "block is not allowed. Declare dependencies only inside the single block."
        }

        for (block in blocks) {
            for (rawLine in block.lines()) {
                val line = stripComments(rawLine)
                if (line.isEmpty()) continue
                val parsed = recognized.find(line)
                if (parsed == null) {
                    violations +=
                        "$relativePath: dependency guard: unrecognized declaration '$line'. " +
                            "Use configuration(\"group:artifact:version\") with a plain string. " +
                            "Do not use variables, files(), project(), platform() or a version catalog."
                    continue
                }
                val configuration = parsed.groupValues[1]
                val coordinate = parsed.groupValues[2]
                if (coordinate !in allowed) {
                    violations +=
                        "$relativePath: dependency guard: '$coordinate' is not an approved " +
                            "direct dependency. Remove it or get owner approval and a new ADR."
                    continue
                }
                val requiredConfig = allowed[coordinate]
                if (requiredConfig != null && configuration != requiredConfig) {
                    violations +=
                        "$relativePath: dependency guard: '$coordinate' may only be declared " +
                            "as $requiredConfig, not $configuration."
                }
            }
        }
        return violations
    }

    private fun findDependenciesBlocks(gradleText: String): List<String> {
        val starts = Regex("""(?m)^\s*dependencies\s*\{""").findAll(gradleText).toList()
        val blocks = mutableListOf<String>()
        for (start in starts) {
            val from = start.range.last
            var depth = 0
            var closed = false
            for (i in from until gradleText.length) {
                when (gradleText[i]) {
                    '{' -> depth++
                    '}' -> {
                        depth--
                        if (depth == 0) {
                            blocks += gradleText.substring(from + 1, i)
                            closed = true
                            break
                        }
                    }
                }
            }
            if (!closed) {
                blocks += gradleText.substring(from + 1)
            }
        }
        return blocks
    }

    private fun textOutsideBlocks(gradleText: String, blocks: List<String>): String {
        var remaining = gradleText
        for (block in blocks) {
            remaining = remaining.replaceFirst(block, "")
        }
        return remaining
    }

    private fun stripComments(line: String): String {
        val withoutBlocks = line.replace(Regex("""/\*.*?\*/"""), "")
        return withoutBlocks.substringBefore("//").trim()
    }
}
