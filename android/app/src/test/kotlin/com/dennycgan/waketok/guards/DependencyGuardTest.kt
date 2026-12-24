package com.dennycgan.waketok.guards

import org.junit.Test
import java.io.File

class DependencyGuardTest {
    @Test
    fun unapprovedDependencyIsReported() {
        val gradle =
            """
            dependencies {
                implementation("androidx.appcompat:appcompat:1.7.0")
            }
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "not an approved",
        )
    }

    @Test
    fun secondDependenciesBlockIsReported() {
        val gradle =
            """
            dependencies {
                testImplementation("junit:junit:4.13.2")
            }
            dependencies {
                implementation("androidx.appcompat:appcompat:1.7.0")
            }
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "dependencies blocks",
        )
    }

    @Test
    fun quotedConfigurationNameIsReported() {
        val gradle =
            """
            dependencies {
                "implementation"("androidx.appcompat:appcompat:1.7.0")
            }
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "unrecognized declaration",
        )
    }

    @Test
    fun dependenciesAddOutsideBlockIsReported() {
        val gradle =
            """
            dependencies {
                testImplementation("junit:junit:4.13.2")
            }
            dependencies.add("implementation", "androidx.appcompat:appcompat:1.7.0")
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "dependencies. outside the dependencies block",
        )
    }

    @Test
    fun leadingBlockCommentDoesNotHideDependency() {
        val gradle =
            """
            dependencies {
                /* x */ implementation("androidx.appcompat:appcompat:1.7.0")
            }
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "not an approved",
        )
    }

    @Test
    fun wrongVersionIsReported() {
        val gradle =
            """
            dependencies {
                testImplementation("junit:junit:4.13.1")
            }
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "not an approved",
        )
    }

    @Test
    fun junitMustBeTestImplementation() {
        val gradle =
            """
            dependencies {
                implementation("junit:junit:4.13.2")
            }
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "may only be declared as testImplementation",
        )
    }

    @Test
    fun nonStringArgumentIsReported() {
        val gradle =
            """
            dependencies {
                implementation(project(":library"))
            }
            """.trimIndent()
        assertReports(
            DependencyGuard.check("build.gradle.kts", gradle),
            "unrecognized declaration",
        )
    }

    @Test
    fun compliantSamplePasses() {
        val gradle =
            """
            dependencies {
                testImplementation("junit:junit:4.13.2")
            }
            """.trimIndent()
        failIfViolations(DependencyGuard.check("build.gradle.kts", gradle))
    }

    @Test
    fun realGradleFilePasses() {
        val file = File(appDir(), "build.gradle.kts")
        val text = readRequired(file, "build.gradle.kts")
        failIfViolations(DependencyGuard.check("build.gradle.kts", text))
    }
}
