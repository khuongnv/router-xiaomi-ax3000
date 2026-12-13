import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
val hasReleaseSigning = keystorePropertiesFile.exists()
if (hasReleaseSigning) {
    keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
}

android {
    namespace = "com.khuongnv.mi_wifi_guard"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.khuongnv.mi_wifi_guard"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                val storeFileName = keystoreProperties.getProperty("storeFile")
                    ?: error("Thiếu storeFile trong mobile/android/key.properties")
                storeFile = file(storeFileName)
                storePassword = keystoreProperties.getProperty("storePassword")
                    ?: error("Thiếu storePassword trong mobile/android/key.properties")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                    ?: error("Thiếu keyAlias trong mobile/android/key.properties")
                keyPassword = keystoreProperties.getProperty("keyPassword")
                    ?: error("Thiếu keyPassword trong mobile/android/key.properties")
            }
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigning) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                logger.warn("WARNING: Không tìm thấy mobile/android/key.properties — đang fallback sang debug signing (KHÔNG dùng để phát hành OTA!).")
                signingConfig = signingConfigs.getByName("debug")
            }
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
