plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "com.aikido.antrenamente"
    compileSdk = 36

    defaultConfig {
        applicationId = "com.aikido.antrenamente"
        minSdk = 26
        targetSdk = 36
        versionCode = 5
        versionName = "1.4"
    }

    // The upload key and its passwords live in ~/.gradle/gradle.properties, never in the repo.
    signingConfigs {
        create("upload") {
            val storePath = providers.gradleProperty("AIKIDO_UPLOAD_STORE_FILE").orNull
            if (storePath != null) {
                storeFile = file(storePath)
                storePassword = providers.gradleProperty("AIKIDO_UPLOAD_STORE_PASSWORD").get()
                keyAlias = providers.gradleProperty("AIKIDO_UPLOAD_KEY_ALIAS").get()
                keyPassword = providers.gradleProperty("AIKIDO_UPLOAD_KEY_PASSWORD").get()
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("upload")
        }
    }

    buildFeatures {
        compose = true
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2025.12.00"))
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.material:material-icons-core")
    implementation("androidx.activity:activity-compose:1.10.1")
    implementation("androidx.core:core-ktx:1.16.0")
    implementation("androidx.work:work-runtime:2.10.5")

    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
}
