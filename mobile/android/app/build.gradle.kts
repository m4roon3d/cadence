plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android Gradle plugin.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyFile = System.getenv("CADENCE_KEYSTORE")

android {
    namespace = "dev.m4roon3d.cadence"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "dev.m4roon3d.cadence"
        minSdk = 26
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyFile != null) create("release") {
            storeFile = file(keyFile)
            storePassword = System.getenv("CADENCE_KEY_PASSWORD")
            keyAlias = "cadence"
            keyPassword = System.getenv("CADENCE_KEY_PASSWORD")
        }
    }

    buildTypes {
        release {
            // Without the signing secrets, builds use a throwaway key and can't update each other.
            signingConfig = signingConfigs.getByName(if (keyFile != null) "release" else "debug")
        }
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
