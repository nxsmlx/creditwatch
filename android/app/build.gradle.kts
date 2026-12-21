import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing. Values come from android/key.properties on a local machine
// (never committed) or from environment variables in CI. Every release must be
// signed with the SAME key, or Android refuses to install it as an update.
// Create the key once with scripts/create_release_keystore.sh.
val keystoreProperties =
    Properties().apply {
        val file = rootProject.file("key.properties")
        if (file.exists()) file.inputStream().use { load(it) }
    }

fun signingValue(
    property: String,
    env: String,
): String? = (keystoreProperties.getProperty(property) ?: System.getenv(env))?.takeIf { it.isNotBlank() }

val releaseStorePath = signingValue("storeFile", "CREDITWATCH_KEYSTORE_PATH")
val hasReleaseKey = releaseStorePath != null && rootProject.file(releaseStorePath).exists()

if (!hasReleaseKey && System.getenv("CREDITWATCH_REQUIRE_RELEASE_KEY") == "true") {
    throw GradleException(
        "CREDITWATCH_REQUIRE_RELEASE_KEY is set but no release keystore was found. " +
            "Set CREDITWATCH_KEYSTORE_PATH or android/key.properties.",
    )
}

android {
    namespace = "com.aipulse.ai_pulse"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // Changing applicationId would make Android treat the app as a new one
        // (no in-place updates), so it stays com.aipulse.ai_pulse.
        applicationId = "com.aipulse.ai_pulse"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                storeFile = rootProject.file(releaseStorePath!!)
                storePassword = signingValue("storePassword", "CREDITWATCH_KEYSTORE_PASSWORD")
                keyAlias = signingValue("keyAlias", "CREDITWATCH_KEY_ALIAS")
                keyPassword = signingValue("keyPassword", "CREDITWATCH_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            signingConfig =
                if (hasReleaseKey) {
                    signingConfigs.getByName("release")
                } else {
                    logger.warn(
                        "WARNING: no release keystore (android/key.properties). This APK is " +
                            "signed with the DEBUG key and cannot update an installed release.",
                    )
                    signingConfigs.getByName("debug")
                }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // FileProvider, used to hand a downloaded update APK to the system installer.
    implementation("androidx.core:core:1.13.1")
}

flutter {
    source = "../.."
}
