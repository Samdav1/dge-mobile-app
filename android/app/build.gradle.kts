import groovy.json.JsonSlurper
import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

val dartDefines = providers.gradleProperty("dart-defines").orNull
    ?.split(",")
    ?.map { String(Base64.getDecoder().decode(it), Charsets.UTF_8) }
    .orEmpty()

fun dartDefine(name: String): String? = dartDefines
    .firstOrNull { it.startsWith("$name=") }
    ?.substringAfter("=")
    ?.trim()

val googleMapsKey = dartDefine("DGE_GOOGLE_MAPS_KEY")
val googleRidesKey = dartDefine("DGE_GOOGLE_RIDES_KEY")
val localDevMaps = providers.fileContents(
    rootProject.layout.projectDirectory.file("../config/maps.dev.local.json"),
).asText.map { JsonSlurper().parseText(it) as? Map<*, *> ?: emptyMap<Any, Any>() }
    .orElse(emptyMap<Any, Any>())

android {
    namespace = "com.example.dge_app"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.dge.app"
        manifestPlaceholders["dgeGoogleMapsKey"] = googleMapsKey.orEmpty()
        manifestPlaceholders["dgeLocalRidesKey"] = ""
        manifestPlaceholders["appAuthRedirectScheme"] = "com.dge.app"
        manifestPlaceholders["dgeResetLinkHost"] =
            providers.environmentVariable("DGE_RESET_LINK_HOST").orElse("reset.dge.invalid").get()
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
        create("production") {
            storeFile = providers.environmentVariable("DGE_ANDROID_KEYSTORE").orNull?.let { file(it) }
            storePassword = providers.environmentVariable("DGE_ANDROID_STORE_PASSWORD").orNull
            keyAlias = providers.environmentVariable("DGE_ANDROID_KEY_ALIAS").orNull
            keyPassword = providers.environmentVariable("DGE_ANDROID_KEY_PASSWORD").orNull
        }
    }

    buildTypes {
        release {
            signingConfig = null
        }
    }

    flavorDimensions += "environment"

    productFlavors {
        create("dev") {
            dimension = "environment"
            applicationIdSuffix = ".dev"
            manifestPlaceholders["appAuthRedirectScheme"] = "com.dge.app.dev"
            signingConfig = signingConfigs.getByName("debug")
        }
        create("staging") {
            dimension = "environment"
            applicationIdSuffix = ".staging"
            manifestPlaceholders["appAuthRedirectScheme"] = "com.dge.app.staging"
        }
        create("prod") {
            dimension = "environment"
            manifestPlaceholders["appAuthRedirectScheme"] = "com.dge.app"
            signingConfig = signingConfigs.getByName("production")
        }
    }
}

androidComponents {
    onVariants(selector().withBuildType("debug").withFlavor("environment" to "dev")) { variant ->
        if (googleMapsKey == null) {
            variant.manifestPlaceholders.put("dgeGoogleMapsKey", localDevMaps.map {
                (it["DGE_GOOGLE_MAPS_KEY"] as? String)?.trim().orEmpty()
            })
        }
        if (googleRidesKey == null) {
            variant.manifestPlaceholders.put("dgeLocalRidesKey", localDevMaps.map {
                (it["DGE_GOOGLE_RIDES_KEY"] as? String)?.trim().orEmpty()
            })
        }
    }

    beforeVariants(selector().withBuildType("release").withFlavor("environment" to "prod")) {
        val signingVariables = listOf(
            "DGE_ANDROID_KEYSTORE",
            "DGE_ANDROID_STORE_PASSWORD",
            "DGE_ANDROID_KEY_ALIAS",
            "DGE_ANDROID_KEY_PASSWORD",
        )
        it.enable = signingVariables.all { name ->
            !providers.environmentVariable(name).orNull.isNullOrBlank()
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
