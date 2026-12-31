package com.dennycgan.waketok.guards

import org.w3c.dom.Element
import org.w3c.dom.Node
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

internal object ManifestGuard {
    private const val ANDROID_NS = "http://schemas.android.com/apk/res/android"
    private const val TOOLS_NS = "http://schemas.android.com/tools"
    private const val RELEASE_APP_PERMISSION =
        "com.dennycgan.waketok.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"

    private val permissionMaxSdk =
        mapOf(
            "READ_EXTERNAL_STORAGE" to "32",
            "WRITE_EXTERNAL_STORAGE" to "29",
            "READ_MEDIA_IMAGES" to null,
            "READ_MEDIA_VIDEO" to null,
            "READ_MEDIA_VISUAL_USER_SELECTED" to null,
            "ACCESS_MEDIA_LOCATION" to null,
        )

    private val requiredBackupDomains =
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
        )

    fun checkSourceManifest(
        relativePath: String,
        xml: String,
        allowInternet: Boolean,
        checkBackup: Boolean = true,
    ): List<String> {
        val violations = mutableListOf<String>()
        val document = parse(relativePath, xml, violations) ?: return violations
        checkPermissions(
            relativePath,
            document.documentElement,
            allowInternet = allowInternet,
            extraAllowed = emptySet(),
            reportInternetSeparately = false,
            honorRemove = true,
            violations = violations,
        )
        if (checkBackup) {
            checkBackupAttributes(relativePath, document.documentElement, violations)
        }
        return violations
    }

    fun checkMergedReleaseManifest(relativePath: String, xml: String): List<String> {
        val violations = mutableListOf<String>()
        val document = parse(relativePath, xml, violations) ?: return violations
        val root = document.documentElement
        val packageName = root.getAttribute("package")
        if (packageName != ROOT_PACKAGE) {
            violations +=
                "$relativePath: manifest guard: merged package is '$packageName', " +
                    "expected '$ROOT_PACKAGE' with no suffix."
        }
        val usesSdk = firstChild(root, "uses-sdk")
        val minSdk = usesSdk?.androidAttr("minSdkVersion").orEmpty()
        val targetSdk = usesSdk?.androidAttr("targetSdkVersion").orEmpty()
        if (minSdk != "29") {
            violations +=
                "$relativePath: manifest guard: minSdk is '$minSdk', expected 29."
        }
        if (targetSdk != "36") {
            violations +=
                "$relativePath: manifest guard: targetSdk is '$targetSdk', expected 36. " +
                    "compileSdk and targetSdk currently follow Flutter; re-check after a Flutter upgrade."
        }
        checkPermissions(
            relativePath,
            root,
            allowInternet = false,
            extraAllowed = setOf(RELEASE_APP_PERMISSION),
            reportInternetSeparately = true,
            honorRemove = false,
            violations = violations,
        )
        checkDeclaredPermissions(relativePath, root, violations)
        checkBackupAttributes(relativePath, root, violations)
        return violations
    }

    /** For the real main manifest and the merged release manifest only. */
    fun checkLegacyStorage(relativePath: String, xml: String): List<String> {
        val violations = mutableListOf<String>()
        val document = parse(relativePath, xml, violations) ?: return violations
        val value = firstChild(document.documentElement, "application")
            ?.androidAttr("requestLegacyExternalStorage")
        if (value != "true") {
            violations +=
                "$relativePath: manifest guard: android:requestLegacyExternalStorage must be true."
        }
        return violations
    }

    fun checkExtractionRules(relativePath: String, xml: String): List<String> {
        val violations = mutableListOf<String>()
        val document = parse(relativePath, xml, violations) ?: return violations
        val root = document.documentElement
        if (root.tagName != "data-extraction-rules") {
            violations +=
                "$relativePath: manifest guard: root element must be data-extraction-rules."
            return violations
        }
        if (elementsByTag(root, "include").isNotEmpty()) {
            violations +=
                "$relativePath: manifest guard: backup rules must not contain include. " +
                    "Exclude every domain instead."
        }
        for (sectionName in listOf("cloud-backup", "device-transfer")) {
            val section = firstChild(root, sectionName)
            if (section == null) {
                violations +=
                    "$relativePath: manifest guard: missing <$sectionName>. " +
                        "Exclude all nine domains with path=\".\"."
                continue
            }
            val excludes = childElements(section).filter { it.tagName == "exclude" }
            for (domain in requiredBackupDomains) {
                val match =
                    excludes.any { exclude ->
                        exclude.getAttribute("domain") == domain &&
                            exclude.getAttribute("path") == "."
                    }
                if (!match) {
                    violations +=
                        "$relativePath: manifest guard: <$sectionName> must exclude " +
                            "domain '$domain' with path=\".\"."
                }
            }
        }
        return violations
    }

    private fun checkPermissions(
        relativePath: String,
        root: Element,
        allowInternet: Boolean,
        extraAllowed: Set<String>,
        reportInternetSeparately: Boolean,
        honorRemove: Boolean,
        violations: MutableList<String>,
    ) {
        val nodes =
            elementsByTag(root, "uses-permission") +
                elementsByTag(root, "uses-permission-sdk-23")
        for (node in nodes) {
            if (honorRemove && node.toolsAttr("node") == "remove") {
                continue
            }
            val rawName = node.androidAttr("name")
            val maxSdk = node.androidAttr("maxSdkVersion")
            if (rawName == "android.permission.INTERNET" || rawName == "INTERNET") {
                if (reportInternetSeparately) {
                    violations +=
                        "$relativePath: manifest guard: INTERNET is not allowed in the " +
                            "release manifest. Remove it from main and from any library merge."
                } else if (!allowInternet) {
                    violations +=
                        "$relativePath: manifest guard: INTERNET is not allowed in this " +
                            "source manifest. Only debug and profile may declare it."
                }
                continue
            }
            if (rawName in extraAllowed) continue
            val shortName = rawName.removePrefix("android.permission.")
            if (shortName !in permissionMaxSdk) {
                violations +=
                    "$relativePath: manifest guard: permission '$rawName' is not on the " +
                        "allowed list."
                continue
            }
            val requiredMax = permissionMaxSdk.getValue(shortName)
            if (requiredMax == null) {
                if (maxSdk.isNotEmpty()) {
                    violations +=
                        "$relativePath: manifest guard: '$shortName' must not set " +
                            "maxSdkVersion."
                }
            } else if (maxSdk != requiredMax) {
                violations +=
                    "$relativePath: manifest guard: '$shortName' must set " +
                        "maxSdkVersion=$requiredMax."
            }
        }
    }

    private fun checkDeclaredPermissions(
        relativePath: String,
        root: Element,
        violations: MutableList<String>,
    ) {
        for (node in elementsByTag(root, "permission")) {
            val name = node.androidAttr("name")
            val protection = node.androidAttr("protectionLevel")
            if (name != RELEASE_APP_PERMISSION || protection != "signature") {
                violations +=
                    "$relativePath: manifest guard: declared permission '$name' with " +
                        "protectionLevel '$protection' is not allowed. Only " +
                        "$RELEASE_APP_PERMISSION with signature protection may appear."
            }
        }
    }

    private fun checkBackupAttributes(
        relativePath: String,
        root: Element,
        violations: MutableList<String>,
    ) {
        val application = firstChild(root, "application")
        if (application == null) {
            violations +=
                "$relativePath: manifest guard: missing <application>."
            return
        }
        val allowBackup = application.androidAttr("allowBackup")
        val rules = application.androidAttr("dataExtractionRules")
        if (allowBackup != "false") {
            violations +=
                "$relativePath: manifest guard: android:allowBackup must be false."
        }
        if (rules != "@xml/data_extraction_rules") {
            violations +=
                "$relativePath: manifest guard: android:dataExtractionRules must be " +
                    "@xml/data_extraction_rules."
        }
    }

    private fun parse(
        relativePath: String,
        xml: String,
        violations: MutableList<String>,
    ): org.w3c.dom.Document? {
        return try {
            val factory = DocumentBuilderFactory.newInstance()
            factory.isNamespaceAware = true
            factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)
            factory.newDocumentBuilder().parse(xml.byteInputStream())
        } catch (error: Exception) {
            violations +=
                "$relativePath: manifest guard: could not parse XML (${error.message})."
            null
        }
    }

    private fun Element.androidAttr(name: String): String =
        getAttributeNS(ANDROID_NS, name).ifEmpty { getAttribute("android:$name") }

    private fun Element.toolsAttr(name: String): String =
        getAttributeNS(TOOLS_NS, name).ifEmpty { getAttribute("tools:$name") }

    private fun firstChild(parent: Element, tag: String): Element? =
        childElements(parent).firstOrNull { it.tagName == tag }

    private fun childElements(parent: Element): List<Element> {
        val result = mutableListOf<Element>()
        val children = parent.childNodes
        for (i in 0 until children.length) {
            val node = children.item(i)
            if (node.nodeType == Node.ELEMENT_NODE) {
                result += node as Element
            }
        }
        return result
    }

    private fun elementsByTag(root: Element, tag: String): List<Element> {
        val result = mutableListOf<Element>()
        val nodes = root.getElementsByTagName(tag)
        for (i in 0 until nodes.length) {
            result += nodes.item(i) as Element
        }
        return result
    }
}

internal fun readRequired(file: File, label: String): String {
    if (!file.isFile) {
        throw AssertionError("$label is missing: ${file.path}")
    }
    return file.readText()
}
