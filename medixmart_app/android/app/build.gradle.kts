import java.io.File
import java.io.FileInputStream
import java.util.Base64
import java.util.Properties
import org.gradle.api.DefaultTask
import org.gradle.api.GradleException
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Input
import org.gradle.api.tasks.OutputDirectory
import org.gradle.api.tasks.TaskAction

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val firebaseMessagingCheck = providers.gradleProperty("dart-defines").orNull
    ?.split(',')
    ?.any { value ->
        String(Base64.getDecoder().decode(value), Charsets.UTF_8) ==
            "FIREBASE_MESSAGING_CHECK=true"
    } == true

if (firebaseMessagingCheck) {
    if (!file("src/debug/google-services.json").isFile) {
        throw GradleException("Place the test Firebase configuration in app/src/debug/google-services.json.")
    }
    apply(plugin = "com.google.gms.google-services")
    androidComponents.beforeVariants(androidComponents.selector().all()) { variant ->
        if (variant.buildType != "debug") variant.enable = false
    }
}

abstract class GenerateReleaseNetworkSecurityConfigTask : DefaultTask() {
    @get:Input
    abstract val approvedHost: Property<String>

    @get:OutputDirectory
    abstract val outputDir: DirectoryProperty

    @TaskAction
    fun generate() {
        val hostValue = approvedHost.get().trim()
        val xmlDir = outputDir.get().asFile.resolve("xml")
        xmlDir.mkdirs()
        val xmlFile = xmlDir.resolve("network_security_config.xml")
        val domainBlock = if (hostValue.isNotEmpty()) {
            "    <domain-config cleartextTrafficPermitted=\"true\">\n" +
                "        <domain includeSubdomains=\"false\">$hostValue</domain>\n" +
                "    </domain-config>\n"
        } else {
            ""
        }
        val content = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n" +
            "<network-security-config>\n" +
            "    <base-config cleartextTrafficPermitted=\"false\">\n" +
            "        <trust-anchors>\n" +
            "            <certificates src=\"system\" />\n" +
            "        </trust-anchors>\n" +
            "    </base-config>\n" +
            domainBlock +
            "</network-security-config>\n"
        xmlFile.writeText(content, Charsets.UTF_8)
    }
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
var resolvedStoreFile: File? = null
var hasReleaseSigning = false

if (keystorePropertiesFile.isFile) {
    FileInputStream(keystorePropertiesFile).use { stream ->
        keystoreProperties.load(stream)
    }
    val storeFilePath = keystoreProperties.getProperty("storeFile")?.trim().orEmpty()
    val storePasswordValue = keystoreProperties.getProperty("storePassword")?.trim().orEmpty()
    val keyAliasValue = keystoreProperties.getProperty("keyAlias")?.trim().orEmpty()
    val keyPasswordValue = keystoreProperties.getProperty("keyPassword")?.trim().orEmpty()

    if (storeFilePath.isNotEmpty() &&
        storePasswordValue.isNotEmpty() &&
        keyAliasValue.isNotEmpty() &&
        keyPasswordValue.isNotEmpty()
    ) {
        val candidate = File(storeFilePath).let { file ->
            if (file.isAbsolute) file else rootProject.file(storeFilePath)
        }
        if (candidate.isFile) {
            resolvedStoreFile = candidate
            hasReleaseSigning = true
        }
    }
}

val allowUnsignedDebugSigning =
    (project.findProperty("allowUnsignedDebugSigning") as? String)
        ?.equals("true", ignoreCase = true) == true

val approvedCleartextHost =
    (project.findProperty("approvedCleartextHost") as? String)?.trim().orEmpty()

fun parseIpv4Octets(host: String): List<Int>? {
    if (!Regex("^[0-9.]+$").matches(host)) return null
    val parts = host.split('.')
    if (parts.size != 4) return null
    val octets = ArrayList<Int>(4)
    for (part in parts) {
        if (part.isEmpty() || part.length > 3) return null
        val value = part.toIntOrNull() ?: return null
        if (value !in 0..255) return null
        octets.add(value)
    }
    return octets
}

if (approvedCleartextHost.isNotEmpty()) {
    val looksLikeIpv4 = Regex("^[0-9.]+$").matches(approvedCleartextHost)
    val ipv4Octets = parseIpv4Octets(approvedCleartextHost)
    val validHostRegex = Regex("^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$")
    if ((looksLikeIpv4 && ipv4Octets == null) || !validHostRegex.matches(approvedCleartextHost)) {
        throw GradleException(
            "Invalid approvedCleartextHost property '$approvedCleartextHost'. " +
                "Provide a single valid hostname or IPv4 address without scheme, port, or whitespace."
        )
    }
    val disallowedEmulatorHosts = setOf("10.0.2.2", "localhost", "0.0.0.0")
    val isIpv4Loopback = ipv4Octets != null && ipv4Octets[0] == 127
    if ((approvedCleartextHost.lowercase() in disallowedEmulatorHosts || isIpv4Loopback) && !allowUnsignedDebugSigning) {
        throw GradleException(
            "approvedCleartextHost cannot be an emulator or loopback address ('$approvedCleartextHost') for production releases."
        )
    }
}

gradle.taskGraph.whenReady {
    val isReleasePackagingTask = allTasks.any { task ->
        task.name.contains("Release", ignoreCase = false) &&
            (task.name.startsWith("assemble") ||
                task.name.startsWith("bundle") ||
                task.name.startsWith("package"))
    }
    if (isReleasePackagingTask && !hasReleaseSigning && !allowUnsignedDebugSigning) {
        throw GradleException(
            "Missing valid Android release signing configuration at ${keystorePropertiesFile.absolutePath}. " +
                "Follow deployment/android/README.md to create a private release keystore outside Git and configure android/key.properties, " +
                "or pass -PallowUnsignedDebugSigning=true for local non-production smoke tests only."
        )
    }
}

android {
    namespace = "lk.medixmart.plus"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "lk.medixmart.plus"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = resolvedStoreFile
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

if (approvedCleartextHost.isNotEmpty()) {
    androidComponents.onVariants(androidComponents.selector().withBuildType("release")) { variant ->
        val taskName = "generate${variant.name.replaceFirstChar { it.uppercaseChar() }}NetworkSecurityConfig"
        val genTask = tasks.register<GenerateReleaseNetworkSecurityConfigTask>(taskName) {
            approvedHost.set(approvedCleartextHost)
        }
        variant.sources.res?.addGeneratedSourceDirectory(
            genTask,
            GenerateReleaseNetworkSecurityConfigTask::outputDir,
        )
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
