package com.dennycgan.waketok.guards

import org.junit.Test
import java.io.File

class ManifestGuardTest {
    @Test
    fun mainManifestMustNotDeclareInternet() {
        val xml =
            """
            <manifest xmlns:android="http://schemas.android.com/apk/res/android">
                <uses-permission android:name="android.permission.INTERNET"/>
                <application
                    android:allowBackup="false"
                    android:dataExtractionRules="@xml/data_extraction_rules" />
            </manifest>
            """.trimIndent()
        assertReports(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
            "INTERNET is not allowed in this source manifest",
        )
    }

    @Test
    fun unlistedSourcePermissionIsReported() {
        val xml = sourceManifest(extra = """<uses-permission android:name="android.permission.CAMERA"/>""")
        assertReports(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
            "is not on the allowed list",
        )
    }

    @Test
    fun usesPermissionSdk23IsChecked() {
        val xml =
            sourceManifest(
                extra = """<uses-permission-sdk-23 android:name="android.permission.CAMERA"/>""",
            )
        assertReports(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
            "is not on the allowed list",
        )
    }

    @Test
    fun readExternalStorageRequiresMaxSdk32() {
        val xml =
            sourceManifest(
                extra = """<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE"/>""",
            )
        assertReports(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
            "must set maxSdkVersion=32",
        )
    }

    @Test
    fun allowBackupMustBeFalse() {
        val xml =
            """
            <manifest xmlns:android="http://schemas.android.com/apk/res/android">
                <application
                    android:allowBackup="true"
                    android:dataExtractionRules="@xml/data_extraction_rules" />
            </manifest>
            """.trimIndent()
        assertReports(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
            "android:allowBackup must be false",
        )
    }

    @Test
    fun dataExtractionRulesMustBePresent() {
        val xml =
            """
            <manifest xmlns:android="http://schemas.android.com/apk/res/android">
                <application android:allowBackup="false" />
            </manifest>
            """.trimIndent()
        assertReports(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
            "android:dataExtractionRules must be",
        )
    }

    @Test
    fun sourceManifestMayRemoveNetworkPermission() {
        val xml =
            """
            <manifest xmlns:android="http://schemas.android.com/apk/res/android"
                xmlns:tools="http://schemas.android.com/tools">
                <uses-permission
                    android:name="android.permission.ACCESS_NETWORK_STATE"
                    tools:node="remove" />
                <application
                    android:allowBackup="false"
                    android:dataExtractionRules="@xml/data_extraction_rules" />
            </manifest>
            """.trimIndent()
        failIfViolations(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
        )
    }

    @Test
    fun readExternalStorageWithMaxSdk32Passes() {
        val xml =
            sourceManifest(
                extra =
                    """
                    <uses-permission
                        android:name="android.permission.READ_EXTERNAL_STORAGE"
                        android:maxSdkVersion="32"/>
                    """.trimIndent(),
            )
        failIfViolations(
            ManifestGuard.checkSourceManifest("src/main/AndroidManifest.xml", xml, allowInternet = false),
        )
    }

    @Test
    fun compliantSourceManifestPasses() {
        failIfViolations(
            ManifestGuard.checkSourceManifest(
                "src/main/AndroidManifest.xml",
                sourceManifest(),
                allowInternet = false,
            ),
        )
    }

    @Test
    fun mergedPackageMustNotHaveSuffix() {
        assertReports(
            ManifestGuard.checkMergedReleaseManifest(
                "merged release manifest",
                mergedManifest(packageName = "com.dennycgan.waketok.debug"),
            ),
            "expected 'com.dennycgan.waketok' with no suffix",
        )
    }

    @Test
    fun mergedMinSdkMustBe29() {
        assertReports(
            ManifestGuard.checkMergedReleaseManifest(
                "merged release manifest",
                mergedManifest(minSdk = "28"),
            ),
            "minSdk is '28', expected 29",
        )
    }

    @Test
    fun mergedTargetSdkMustBe36() {
        assertReports(
            ManifestGuard.checkMergedReleaseManifest(
                "merged release manifest",
                mergedManifest(targetSdk = "35"),
            ),
            "targetSdk is '35', expected 36",
        )
    }

    @Test
    fun mergedManifestMustNotDeclareInternet() {
        assertReports(
            ManifestGuard.checkMergedReleaseManifest(
                "merged release manifest",
                mergedManifest(extraPermission = "android.permission.INTERNET"),
            ),
            "INTERNET is not allowed in the release manifest",
        )
    }

    @Test
    fun mergedUnlistedPermissionIsReported() {
        assertReports(
            ManifestGuard.checkMergedReleaseManifest(
                "merged release manifest",
                mergedManifest(extraPermission = "android.permission.CAMERA"),
            ),
            "is not on the allowed list",
        )
    }

    @Test
    fun mergedNetworkPermissionIsReported() {
        assertReports(
            ManifestGuard.checkMergedReleaseManifest(
                "merged release manifest",
                mergedManifest(extraPermission = "android.permission.ACCESS_NETWORK_STATE"),
            ),
            "is not on the allowed list",
        )
    }

    @Test
    fun mergedDeclaredPermissionMustUseSignatureProtection() {
        assertReports(
            ManifestGuard.checkMergedReleaseManifest(
                "merged release manifest",
                mergedManifest(protectionLevel = "normal"),
            ),
            "protectionLevel 'normal' is not allowed",
        )
    }

    @Test
    fun compliantMergedManifestPasses() {
        failIfViolations(
            ManifestGuard.checkMergedReleaseManifest("merged release manifest", mergedManifest()),
        )
    }

    @Test
    fun backupRulesMustContainBothSections() {
        val xml =
            """
            <data-extraction-rules>
                <cloud-backup>
                    <exclude domain="root" path="." />
                </cloud-backup>
            </data-extraction-rules>
            """.trimIndent()
        assertReports(
            ManifestGuard.checkExtractionRules("data_extraction_rules.xml", xml),
            "missing <device-transfer>",
        )
    }

    @Test
    fun backupRulesMustExcludeEveryDomain() {
        assertReports(
            ManifestGuard.checkExtractionRules(
                "data_extraction_rules.xml",
                backupRules(omitDomain = "device_sharedpref"),
            ),
            "must exclude domain 'device_sharedpref'",
        )
    }

    @Test
    fun backupRulesPathMustBeDot() {
        assertReports(
            ManifestGuard.checkExtractionRules(
                "data_extraction_rules.xml",
                backupRules(path = "./"),
            ),
            "with path=\".\"",
        )
    }

    @Test
    fun backupRulesMustNotContainInclude() {
        val xml =
            backupRules().replace(
                "<cloud-backup>",
                "<cloud-backup>\n        <include domain=\"file\" path=\".\" />",
            )
        assertReports(
            ManifestGuard.checkExtractionRules("data_extraction_rules.xml", xml),
            "must not contain include",
        )
    }

    @Test
    fun compliantBackupRulesPass() {
        failIfViolations(
            ManifestGuard.checkExtractionRules("data_extraction_rules.xml", backupRules()),
        )
    }

    @Test
    fun realSourceManifestsAndBackupRulesPass() {
        val app = appDir()
        val main = File(app, "src/main/AndroidManifest.xml")
        val debug = File(app, "src/debug/AndroidManifest.xml")
        val profile = File(app, "src/profile/AndroidManifest.xml")
        val release = File(app, "src/release/AndroidManifest.xml")
        val rules = File(app, "src/main/res/xml/data_extraction_rules.xml")

        val checked = mutableListOf<String>()
        failIfViolations(
            ManifestGuard.checkSourceManifest(
                "src/main/AndroidManifest.xml",
                readRequired(main, "main manifest"),
                allowInternet = false,
            ),
        )
        checked += "main"
        failIfViolations(
            ManifestGuard.checkSourceManifest(
                "src/debug/AndroidManifest.xml",
                readRequired(debug, "debug manifest"),
                allowInternet = true,
                checkBackup = false,
            ),
        )
        checked += "debug"
        failIfViolations(
            ManifestGuard.checkSourceManifest(
                "src/profile/AndroidManifest.xml",
                readRequired(profile, "profile manifest"),
                allowInternet = true,
                checkBackup = false,
            ),
        )
        checked += "profile"
        if (release.isFile) {
            failIfViolations(
                ManifestGuard.checkSourceManifest(
                    "src/release/AndroidManifest.xml",
                    release.readText(),
                    allowInternet = false,
                    checkBackup = false,
                ),
            )
            checked += "release"
        }
        failIfEmpty("manifest", checked)
        failIfViolations(
            ManifestGuard.checkExtractionRules(
                "src/main/res/xml/data_extraction_rules.xml",
                readRequired(rules, "data extraction rules"),
            ),
        )
    }

    @Test
    fun mergedReleaseManifestPasses() {
        val path = System.getProperty("waketok.releaseManifest")
        if (path.isNullOrBlank()) {
            throw AssertionError(
                "Manifest guard did not receive waketok.releaseManifest. " +
                    "Gradle must merge the release manifest and pass its path.",
            )
        }
        val file = File(path)
        val text = readRequired(file, "merged release manifest")
        val violations = ManifestGuard.checkMergedReleaseManifest("merged release manifest", text).toMutableList()
        violations +=
            ManifestGuard.checkExtractionRules(
                "src/main/res/xml/data_extraction_rules.xml",
                readRequired(File(appDir(), "src/main/res/xml/data_extraction_rules.xml"), "data extraction rules"),
            )
        failIfViolations(violations)
    }

    private fun sourceManifest(extra: String = ""): String =
        """
        <manifest xmlns:android="http://schemas.android.com/apk/res/android">
            $extra
            <application
                android:allowBackup="false"
                android:dataExtractionRules="@xml/data_extraction_rules" />
        </manifest>
        """.trimIndent()

    private fun mergedManifest(
        packageName: String = "com.dennycgan.waketok",
        minSdk: String = "29",
        targetSdk: String = "36",
        extraPermission: String? = null,
        protectionLevel: String = "signature",
    ): String {
        val extra =
            if (extraPermission == null) {
                ""
            } else {
                """<uses-permission android:name="$extraPermission"/>"""
            }
        return """
            <manifest xmlns:android="http://schemas.android.com/apk/res/android"
                package="$packageName">
                <uses-sdk
                    android:minSdkVersion="$minSdk"
                    android:targetSdkVersion="$targetSdk" />
                <permission
                    android:name="com.dennycgan.waketok.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
                    android:protectionLevel="$protectionLevel" />
                <uses-permission android:name="com.dennycgan.waketok.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" />
                $extra
                <application
                    android:allowBackup="false"
                    android:dataExtractionRules="@xml/data_extraction_rules" />
            </manifest>
            """.trimIndent()
    }

    private fun backupRules(
        omitDomain: String? = null,
        path: String = ".",
    ): String {
        val domains =
            listOf(
                "root",
                "file",
                "database",
                "sharedpref",
                "external",
                "device_root",
                "device_file",
                "device_database",
                "device_sharedpref",
            ).filter { it != omitDomain }
        val excludes = domains.joinToString("\n") { """        <exclude domain="$it" path="$path" />""" }
        return """
            <data-extraction-rules>
                <cloud-backup>
            $excludes
                </cloud-backup>
                <device-transfer>
            $excludes
                </device-transfer>
            </data-extraction-rules>
            """.trimIndent()
    }
}
