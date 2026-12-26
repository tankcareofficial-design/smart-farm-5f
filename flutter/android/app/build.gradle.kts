import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val keyProps = Properties()
val keyFile = rootProject.file("key.properties")
if (keyFile.exists()) {
    keyFile.inputStream().use { stream: java.io.InputStream -> keyProps.load(stream) }
}

android {
    namespace = "com.boraibicec.smartfarm"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // flutter_local_notifications ต้องใช้ (Android รุ่นเก่า)
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.boraibicec.smartfarm"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    // ลงนามด้วยคีย์ตัวเดียวเสมอ เพื่อให้ติดตั้งทับเวอร์ชันเก่าได้ (ต้องเก็บ keystore ไว้ให้ดี)
    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = rootProject.file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (keyFile.exists()) signingConfigs.getByName("release")
            else signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}

flutter {
    source = "../.."
}

// Firebase: ใช้ plugin เฉพาะเมื่อมี google-services.json
// ถ้าไม่มีไฟล์ แอป build ได้ตามปกติและบัญชีจะอยู่โหมดออฟไลน์ (ดู docs/FIREBASE_SETUP_TH.md)
if (file("google-services.json").exists()) {
    apply(plugin = "com.google.gms.google-services")
}
