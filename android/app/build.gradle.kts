import groovy.json.JsonSlurper

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// CI uses the minimal Android client settings from the Firebase project.
val firebaseConfig = file("google-services.json").takeIf { it.isFile }
    ?: file("firebase-client.json")
check(System.getenv("MANZINI_REQUIRE_FIREBASE") != "true" || firebaseConfig.isFile) {
    "Firebase client settings are required for the Android release."
}
val firebase = if (firebaseConfig.isFile) JsonSlurper().parse(firebaseConfig) as Map<*, *> else null

android {
    namespace = "com.manzinifamily.manzini"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion
    buildFeatures { resValues = true }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.manzinifamily.manzini"
        firebase?.let { config ->
            val project = config["project_info"] as Map<*, *>
            val clients = config["client"] as List<*>
            val client = clients.map { it as Map<*, *> }.firstOrNull {
                val info = it["client_info"] as? Map<*, *>
                val androidInfo = info?.get("android_client_info") as? Map<*, *>
                androidInfo?.get("package_name") == "com.manzinifamily.manzini"
            } ?: error("google-services.json must include com.manzinifamily.manzini")
            val info = client["client_info"] as Map<*, *>
            val api = (client["api_key"] as List<*>).first() as Map<*, *>
            resValue("string", "google_app_id", info["mobilesdk_app_id"]!!.toString())
            resValue("string", "gcm_defaultSenderId", project["project_number"]!!.toString())
            resValue("string", "google_api_key", api["current_key"]!!.toString())
            resValue("string", "project_id", project["project_id"]!!.toString())
        }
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

    buildTypes {
        release {
            // Release artifacts from CI are signed with the Manzini key before publishing.
            if (System.getenv("MANZINI_BUILD_UNSIGNED_APK") != "true") {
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

dependencies {
    implementation("com.google.firebase:firebase-messaging:24.1.2")
}
