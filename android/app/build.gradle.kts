import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Podpis vydání: android/key.properties + android/classmate-native-release.jks (oba mimo git, zálohovat!).
// Bez nich se release podepíše ladicím klíčem, takže jde sestavit i na jiném počítači (ale ne vydat jako aktualizaci).
val keyFile = rootProject.file("key.properties")
val keyProps = Properties().apply { if (keyFile.exists()) keyFile.reader().use { load(it) } }

android {
    namespace = "cz.classmate.app"
    // oznámení (flutter_local_notifications) potřebují compileSdk 37 a desugaring
    compileSdk = maxOf(flutter.compileSdkVersion, 37)
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "cz.classmate.app"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keyFile.exists()) {
            create("release") {
                storeFile = file(keyProps.getProperty("storeFile"))
                storePassword = keyProps.getProperty("storePassword")
                keyAlias = keyProps.getProperty("keyAlias")
                keyPassword = keyProps.getProperty("keyPassword")
            }
        }
    }

    // vydání (release) podepsané ladicím klíčem by nešlo nainstalovat přes oficiální aplikaci: bez klíče se sestavení zastaví
    // (jen výslovně: -PallowDebugSigning=true pro zkušební build)
    gradle.taskGraph.whenReady {
        val release = allTasks.any { it.name.contains("Release", ignoreCase = true) && (it.name.startsWith("assemble") || it.name.startsWith("bundle") || it.name.startsWith("package")) }
        if (release && !keyFile.exists() && !project.hasProperty("allowDebugSigning")) {
            throw GradleException("Chybí android/key.properties s podpisovým klíčem. Release se nesmí podepsat ladicím klíčem (zkušební build: -PallowDebugSigning=true).")
        }
    }

    buildTypes {
        release {
            signingConfig = if (keyFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")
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
