plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// 测试包使用独立身份，可与普通包并排安装；不传参数时保持原来的身份。
val isTestBuild = providers.gradleProperty("testBuild").orNull == "true"

android {
    namespace = "com.example.flutter_e621_viewer"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.flutter_e621_viewer" + (if (isTestBuild) ".test" else "")
        manifestPlaceholders["appLabel"] =
            if (isTestBuild) "E621浏览器_测试_${flutter.versionName}" else "E621浏览器"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // TODO: Add your own signing config for the release build.
            // Signing with the debug keys for now, so `flutter run --release` works.
            signingConfig = signingConfigs.getByName("debug")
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

// Gradle 9 移除了 archivesBaseName，APK/AAB 文件名改用 base.archivesName。
// 产物输出为 E621浏览器-release.apk / E621浏览器-debug.apk。
base {
    archivesName = "E621浏览器"
}
