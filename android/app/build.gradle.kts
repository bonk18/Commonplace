plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val releaseKeystore = System.getenv("COMMONPLACE_KEYSTORE")

android {
    namespace = "com.example.notification_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.example.notification_app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (!releaseKeystore.isNullOrBlank()) {
            create("commonplaceRelease") {
                storeFile = file(releaseKeystore)
                storePassword = System.getenv("COMMONPLACE_STORE_PASSWORD")
                keyAlias = System.getenv("COMMONPLACE_KEY_ALIAS")
                keyPassword = System.getenv("COMMONPLACE_KEY_PASSWORD")
            }
        }
    }

    buildTypes {
        release {
            // Without a private key, produce an unsigned build, not a debug-signed release.
            signingConfig = signingConfigs.findByName("commonplaceRelease")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
