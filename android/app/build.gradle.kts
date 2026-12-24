import java.io.FileInputStream
import java.util.Base64
import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("com.google.gms.google-services")
    id("com.google.firebase.crashlytics")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing: android/key.properties (gitignored) points at the upload
// keystore. See android/key.properties.example.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties().apply {
    if (keystorePropertiesFile.exists()) load(FileInputStream(keystorePropertiesFile))
}
val releaseStoreFile = keystoreProperties.getProperty("storeFile")?.let { rootProject.file(it) }
val hasReleaseKey = releaseStoreFile?.exists() == true &&
    !keystoreProperties.getProperty("storePassword").isNullOrBlank()

val dartDefines = providers.gradleProperty("dart-defines").orNull.orEmpty()
    .split(",").filter { it.isNotBlank() }.associate {
        val entry = String(Base64.getDecoder().decode(it), Charsets.UTF_8)
        entry.substringBefore("=") to entry.substringAfter("=")
    }
val testAdsApp = "ca-app-pub-3940256099942544~3347511713"
val adsApp = dartDefines["ADMOB_APP_ID"] ?: testAdsApp

// Firebase resources are variant-specific. A checkout without owner config
// can run the scanner and tests with all network features disabled.
val releaseFirebaseConfig = file("google-services.json")
for (variant in listOf("debug", "profile", "release")) {
    val suffix = variant.replaceFirstChar { it.uppercase() }
    tasks.matching { it.name == "process${suffix}GoogleServices" }.configureEach {
        onlyIf { file("src/$variant/google-services.json").isFile || (variant == "release" && releaseFirebaseConfig.isFile) }
    }
}
val verifyPlayConfiguration = tasks.register("verifyPlayConfiguration") {
    doLast {
        check(hasReleaseKey) { "Configure the existing Play upload key." }
        check(releaseFirebaseConfig.isFile || file("src/release/google-services.json").isFile) { "Missing production Firebase Android config." }
        check(adsApp != testAdsApp && Regex("ca-app-pub-[0-9]{16}~[0-9]{10}").matches(adsApp)) { "Set ADMOB_APP_ID." }
        // The rewarded unit is optional: without it the high-quality export video stays off.
        for ((key, required) in listOf("ADMOB_NATIVE_UNIT_ID" to true, "ADMOB_REWARDED_UNIT_ID" to false)) {
            val unit = dartDefines[key].orEmpty()
            if (!required && unit.isEmpty()) continue
            check(unit.startsWith(adsApp.substringBefore("~") + "/") &&
                Regex("ca-app-pub-[0-9]{16}/[0-9]{10}").matches(unit)) { "Set the corresponding $key." }
        }
        check(providers.gradleProperty("target").orNull.orEmpty().endsWith("main_prod.dart")) { "Select lib/main_prod.dart." }
    }
}
tasks.matching { it.name == "bundleRelease" }.configureEach { dependsOn(verifyPlayConfiguration) }

kotlin.compilerOptions.jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17)

android {
    namespace = "com.swtnoa.flashdox"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        manifestPlaceholders["admobAppId"] = adsApp
        applicationId = "com.swtnoa.flashdox"
        resValue("string", "shortcut_target_package", "com.swtnoa.flashdox")
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                storeFile = releaseStoreFile
                storePassword = keystoreProperties.getProperty("storePassword")
            }
        }
    }

    buildTypes {
        debug {
            applicationIdSuffix = ".dev"
            resValue("string", "shortcut_target_package", "com.swtnoa.flashdox.dev")
            manifestPlaceholders["admobAppId"] = testAdsApp
        }
        release {
            // The upload key once android/key.properties is filled in and the
            // keystore is in android/; otherwise the debug key, so
            // `flutter run --release` still works without it (Play rejects
            // debug-signed bundles).
            signingConfig = if (hasReleaseKey) {
                signingConfigs.getByName("release")
            } else {
                logger.warn("No upload key (android/key.properties + keystore): release is signed with the DEBUG key")
                signingConfigs.getByName("debug")
            }
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
        }
    }

    // Per-ABI APKs: `flutter build apk --split-per-abi`. Play builds use
    // `flutter build appbundle`, which splits automatically.
}

flutter {
    source = "../.."
}

// v1.4 B2-1: the corner models run on the CPU (XNNPACK, 2 threads), never
// the GPU delegate; tflite_flutter's litert-gpu would add its native
// libraries to the download for nothing.
configurations.all {
    exclude(group = "com.google.ai.edge.litert", module = "litert-gpu")
}

dependencies {
    // Update 2, U2-19: FileProvider for sending a file straight to WhatsApp.
    implementation("androidx.core:core-ktx:1.13.1")
    // Update 2, U2-01: the PDF engine (merge, split, pages, page size,
    // passwords, text, signing). Apache 2.0, offline.
    // Update 2, U2-01: BouncyCastle is only for certificate (public-key)
    // encryption, which Flash Dox doesn't use; passwords use the platform's
    // AES. Its post-quantum tables alone were ~4 MB of the download.
    implementation("com.tom-roush:pdfbox-android:2.0.27.0") {
        exclude(group = "org.bouncycastle")
    }
}
