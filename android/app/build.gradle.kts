import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "net.sczsoft.glamora"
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
        applicationId = "net.sczsoft.glamora"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // Firma de publicación (Play Store): android/key.properties + el .jks.
    // Ninguno de los dos va al repositorio (ver .gitignore y PUBLICAR-PLAY-STORE.md).
    val keystoreFile = rootProject.file("key.properties")
    val keystore = Properties()
    if (keystoreFile.exists()) {
        keystore.load(FileInputStream(keystoreFile))
    }

    signingConfigs {
        if (keystoreFile.exists()) {
            create("release") {
                keyAlias = keystore["keyAlias"] as String
                keyPassword = keystore["keyPassword"] as String
                storeFile = file(keystore["storeFile"] as String)
                storePassword = keystore["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Con key.properties firma con la clave propia; sin él, con la de
            // debug (sirve para probar, pero Play Store lo rechaza).
            signingConfig = if (keystoreFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

flutter {
    source = "../.."
}
