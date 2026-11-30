plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.tgfn.scratch"
    compileSdk = 35

    defaultConfig {
        applicationId = "com.tgfn.scratch"
        minSdk = 24
        targetSdk = 35
        versionCode = 8
        versionName = "0.8.0"
        ndk {
            abiFilters += listOf("arm64-v8a", "armeabi-v7a", "x86_64", "x86")
        }
    }

    signingConfigs {
        create("release") {
            val storeFilePath = System.getenv("RELEASE_STORE_FILE")
            if (!storeFilePath.isNullOrBlank()) {
                storeFile = file(storeFilePath)
                storePassword = System.getenv("RELEASE_STORE_PASSWORD")
                keyAlias = System.getenv("RELEASE_KEY_ALIAS")
                keyPassword = System.getenv("RELEASE_KEY_PASSWORD")
            }
        }
    }

    packaging {
        // Cần để libbusybox.so / libtermux.so được giải nén ra nativeLibraryDir và chạy được như file thực thi.
        jniLibs {
            useLegacyPackaging = true
        }
    }

    lint {
        // Mã terminal của Termux (vendored) không cần chặn build vì cảnh báo lint.
        abortOnError = false
        checkReleaseBuilds = false
    }

    buildTypes {
        getByName("debug") {
            isMinifyEnabled = false
        }
        getByName("release") {
            isMinifyEnabled = false
            val releaseCfg = signingConfigs.getByName("release")
            if (releaseCfg.storeFile != null) {
                signingConfig = releaseCfg
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }
}

dependencies {
    implementation("androidx.appcompat:appcompat:1.7.0")
    implementation("androidx.annotation:annotation:1.9.0")
    implementation("com.google.android.material:material:1.12.0")
}
