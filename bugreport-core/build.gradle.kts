import org.jetbrains.kotlin.gradle.ExperimentalKotlinGradlePluginApi
import org.jetbrains.kotlin.gradle.ExperimentalWasmDsl
import org.jetbrains.kotlin.gradle.dsl.JvmTarget
import org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFramework
import java.security.MessageDigest
import javax.inject.Inject
import javax.xml.parsers.DocumentBuilderFactory

// The UI-free half of the library: the report model, the sender contract, the log buffer, and the
// logic both UIs drive — the draft (open, capture, images, logs, send) and the image editor's
// markup and crop. The Compose UI in :bugreport depends on it; the SwiftUI UI in the Swift package
// (BugReportUI, at the repository root) links it as the BugReportCore XCFramework.
//
// State is Compose *runtime* snapshot state (no Compose UI): Compose recomposes on it as before,
// and Swift observes it through StateObserver.
plugins {
    alias(libs.plugins.kotlinMultiplatform)
    alias(libs.plugins.androidKotlinMultiplatformLibrary)
    alias(libs.plugins.mavenPublish)
}

val XCFrameworkName = "BugReportCore"

val generateTexts = tasks.register<GenerateBugReportTexts>("generateBugReportTexts") {
    resourcesDirectory.set(rootProject.layout.projectDirectory.dir("bugreport/src/commonMain/composeResources"))
    outputDirectory.set(layout.buildDirectory.dir("generated/texts/commonMain/kotlin"))
}

kotlin {
    explicitApi()
    jvmToolchain(21)

    android {
        namespace = "io.github.antonudovychenko.bugreport.core"
        compileSdk = libs.versions.android.compileSdk.get().toInt()
        minSdk = libs.versions.android.minSdk.get().toInt()
        compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
    }

    jvm {
        compilerOptions { jvmTarget.set(JvmTarget.JVM_17) }
    }

    // The Swift package's binary target. Static, so an app links only what it uses and embeds
    // nothing. macOS is Apple silicon only: Compose runtime publishes no macosX64 build.
    val xcFramework = XCFramework(XCFrameworkName)
    listOf(iosArm64(), iosSimulatorArm64(), macosArm64()).forEach { target ->
        target.binaries.framework {
            baseName = XCFrameworkName
            isStatic = true
            binaryOption("bundleId", "io.github.antonudovychenko.bugreport.core")
            xcFramework.add(this)
        }
    }

    js {
        browser { testTask { enabled = false } }
    }

    @OptIn(ExperimentalWasmDsl::class)
    wasmJs {
        browser { testTask { enabled = false } }
    }

    @OptIn(ExperimentalKotlinGradlePluginApi::class)
    applyDefaultHierarchyTemplate()

    compilerOptions {
        optIn.add("io.github.antonudovychenko.bugreport.core.InternalBugReportApi")
    }

    sourceSets {
        commonMain {
            kotlin.srcDir(generateTexts.map { it.outputDirectory })
            dependencies {
                api(libs.compose.runtime)
                implementation(libs.kotlinx.coroutines.core)
            }
        }
        webMain.dependencies {
            implementation(libs.kotlinx.browser)
        }
        commonTest.dependencies {
            implementation(kotlin("test"))
            implementation(libs.kotlinx.coroutines.test)
        }
    }
}

tasks.withType<JavaCompile>().configureEach {
    options.release.set(17)
}

mavenPublishing {
    publishToMavenCentral()
    signAllPublications()
    coordinates(artifactId = "bugreport-core")
}

tasks.register<PrepareSwiftPackageRelease>("prepareSwiftPackageRelease") {
    group = "publishing"
    description = "Zips the release XCFramework and points Package.swift at it for VERSION_NAME."
    dependsOn("assemble${XCFrameworkName}ReleaseXCFramework")
    version.set(providers.gradleProperty("VERSION_NAME"))
    xcFramework.set(layout.buildDirectory.dir("XCFrameworks/release/$XCFrameworkName.xcframework"))
    manifest.set(rootProject.layout.projectDirectory.file("Package.swift"))
    zip.set(layout.buildDirectory.file("swiftPackage/$XCFrameworkName.xcframework.zip"))
}

/**
 * Makes the file to attach to the GitHub release and writes its version and checksum to the Swift
 * manifest. Each zip has its own checksum, so attach exactly the one this wrote.
 */
@DisableCachingByDefault(because = "Edits Package.swift in place")
abstract class PrepareSwiftPackageRelease @Inject constructor(private val exec: ExecOperations) : DefaultTask() {
    @get:Input
    abstract val version: Property<String>

    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val xcFramework: DirectoryProperty

    @get:Internal
    abstract val manifest: RegularFileProperty

    @get:OutputFile
    abstract val zip: RegularFileProperty

    @TaskAction
    fun prepare() {
        val archive = zip.get().asFile
        archive.parentFile.mkdirs()
        archive.delete()
        // ditto rather than a Zip task: Gradle would follow the symlinks in the macOS framework.
        exec.exec { commandLine("ditto", "-c", "-k", "--keepParent", xcFramework.get().asFile.path, archive.path) }
        val checksum = MessageDigest.getInstance("SHA-256").digest(archive.readBytes()).joinToString("") { "%02x".format(it) }

        val file = manifest.get().asFile
        val old = file.readText()
        val versionLine = Regex("let coreVersion = \".*\"")
        val checksumLine = Regex("let coreChecksum = \".*\"")
        check(versionLine in old && checksumLine in old) { "Package.swift has no coreVersion or coreChecksum line" }
        file.writeText(
            old.replace(versionLine, "let coreVersion = \"${version.get()}\"")
                .replace(checksumLine, "let coreChecksum = \"$checksum\""),
        )
        logger.lifecycle("Attach to the v${version.get()} release: $archive")
    }
}

/**
 * Writes `BugReportTexts.kt` from the Compose UI's string resources, so the SwiftUI UI shows the same
 * words in the same languages without a second copy of the translations.
 */
abstract class GenerateBugReportTexts : DefaultTask() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val resourcesDirectory: DirectoryProperty

    @get:OutputDirectory
    abstract val outputDirectory: DirectoryProperty

    @TaskAction
    fun generate() {
        val languages = resourcesDirectory.get().asFile.listFiles().orEmpty()
            .filter { it.isDirectory && (it.name == "values" || it.name.startsWith("values-")) }
            .mapNotNull { dir -> dir.resolve("strings.xml").takeIf { it.isFile }?.let { dir.name.removePrefix("values").removePrefix("-") to it } }
            .sortedBy { it.first }
            .associate { (language, file) -> language to parse(file) }
        val english = checkNotNull(languages[""]) { "values/strings.xml is missing" }
        val keys = english.keys.sorted()

        val code = buildString {
            appendLine("// Generated from bugreport/src/commonMain/composeResources by :bugreport-core:generateBugReportTexts. Do not edit.")
            appendLine("package io.github.antonudovychenko.bugreport.core")
            appendLine()
            appendLine("/** Every user-facing string of the library in one language; see [BugReportTexts.forLanguages]. */")
            appendLine("@InternalBugReportApi")
            appendLine("public class BugReportTexts internal constructor(")
            keys.forEach { appendLine("    public val ${kotlinName(it)}: String,") }
            appendLine(") {")
            appendLine("    public companion object {")
            appendLine("        /** Language codes with a translation; the empty string is the English default. */")
            appendLine("        public val languages: List<String> = listOf(${languages.keys.joinToString { literal(it) }})")
            appendLine()
            appendLine("        /** The first of [tags] (BCP 47, most preferred first) that has a translation, else English. */")
            appendLine("        public fun forLanguages(tags: List<String>): BugReportTexts {")
            appendLine("            for (tag in tags) {")
            appendLine("                val language = tag.substringBefore('-').substringBefore('_').lowercase()")
            appendLine("                if (language == \"en\") return English")
            appendLine("                byLanguage[language]?.let { return it }")
            appendLine("            }")
            appendLine("            return English")
            appendLine("        }")
            appendLine()
            appendLine("        public val English: BugReportTexts = texts(\"\")")
            appendLine()
            appendLine("        private val byLanguage: Map<String, BugReportTexts> by lazy {")
            appendLine("            languages.filter { it.isNotEmpty() }.associateWith(::texts)")
            appendLine("        }")
            appendLine()
            appendLine("        private fun texts(language: String): BugReportTexts = when (language) {")
            languages.forEach { (language, strings) ->
                appendLine("            ${literal(language)} -> BugReportTexts(")
                keys.forEach { key -> appendLine("                ${kotlinName(key)} = ${literal(strings[key] ?: english.getValue(key))},") }
                appendLine("            )")
            }
            appendLine("            else -> error(\"No texts for \$language\")")
            appendLine("        }")
            appendLine("    }")
            appendLine("}")
        }
        val out = outputDirectory.get().asFile.resolve("io/github/antonudovychenko/bugreport/core/BugReportTexts.kt")
        out.parentFile.mkdirs()
        out.writeText(code)
    }

    private fun parse(file: java.io.File): Map<String, String> {
        val document = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = document.getElementsByTagName("string")
        return (0 until nodes.length).associate { index ->
            val element = nodes.item(index) as org.w3c.dom.Element
            element.getAttribute("name") to unescape(element.textContent)
        }
    }

    /** Android/Compose string escapes: `\'`, `\"`, `\n`, `\t`, `\\`, and surrounding quotes. */
    private fun unescape(raw: String): String {
        val text = raw.trim().let { if (it.length >= 2 && it.startsWith('"') && it.endsWith('"')) it.substring(1, it.length - 1) else it }
        val out = StringBuilder()
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (c == '\\' && i + 1 < text.length) {
                when (val next = text[i + 1]) {
                    'n' -> out.append('\n')
                    't' -> out.append('\t')
                    else -> out.append(next)
                }
                i += 2
            } else {
                out.append(c)
                i++
            }
        }
        return out.toString()
    }

    private fun kotlinName(key: String): String =
        key.removePrefix("bugreport_").split('_').mapIndexed { i, part -> if (i == 0) part else part.replaceFirstChar(Char::uppercase) }.joinToString("")

    private fun literal(value: String): String = buildString {
        append('"')
        value.forEach { c ->
            when (c) {
                '\\' -> append("\\\\")
                '"' -> append("\\\"")
                '$' -> append("\\$")
                '\n' -> append("\\n")
                '\t' -> append("\\t")
                else -> append(c)
            }
        }
        append('"')
    }
}

