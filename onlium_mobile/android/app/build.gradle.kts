plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

import java.io.FileInputStream
import java.util.Properties

val keyPropertiesFile = rootProject.file("key.properties")
val keyProperties = Properties()
if (keyPropertiesFile.exists()) {
    keyProperties.load(FileInputStream(keyPropertiesFile))
}

android {
    namespace = "com.onlium.mobile"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.onlium.mobile"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            val isReleaseTask = gradle.startParameter.taskNames.any {
                it.contains("release", ignoreCase = true)
            }
            if (isReleaseTask) {
                val requiredKeys = listOf("storeFile", "storePassword", "keyPassword", "keyAlias")
                val missingKeys = requiredKeys.filter { keyProperties.getProperty(it).isNullOrBlank() }
                if (missingKeys.isNotEmpty()) {
                    throw GradleException(
                        "Missing release signing configuration: ${missingKeys.joinToString()}. " +
                            "Create android/key.properties and provide a private release keystore."
                    )
                }
            }

            if (keyPropertiesFile.exists()) {
                signingConfig = signingConfigs.create("release").apply {
                    storeFile = file(keyProperties.getProperty("storeFile"))
                    storePassword = keyProperties.getProperty("storePassword")
                    keyAlias = keyProperties.getProperty("keyAlias")
                    keyPassword = keyProperties.getProperty("keyPassword")
                }
            } else {
                signingConfig = null
            }
        }
    }
}

flutter {
    source = "../.."
}
