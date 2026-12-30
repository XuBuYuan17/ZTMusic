group = "com.zheting.zt_player"
version = "0.1.0"

buildscript {
    // 与 CI 上 `flutter create --platforms=android` 生成的 App 端 settings.gradle.kts 对齐：
    // Flutter 3.50.4 的 gradle_utils.dart 里 templateAndroidGradlePluginVersion=9.3.1、
    // templateKotlinGradlePluginVersion=2.4.20。Flutter 升版后要同步这两个值，
    // 否则插件与宿主 App 会把两个版本的 AGP/KGP 放进同一次构建。
    val agpVersion = "9.3.1"
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:$agpVersion")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "com.zheting.zt_player"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 24
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // 与原 tauri-plugin-zt-player 的 android/build.gradle.kts 对齐（版本一致，避免移植类行为漂移）。
    // media3-session 传递引入 guava（PlaybackService 用 Futures/ListenableFuture）；
    // media3-exoplayer 传递引入 media3-datasource（StreamResolver 的 DataSpec/ResolvingDataSource）；
    // appcompat 供 LyricsOverlayService 的 AppCompatTextView，同时传递引入 androidx.core（ZtShareFileProvider）。
    implementation("androidx.media3:media3-exoplayer:1.10.0")
    implementation("androidx.media3:media3-session:1.10.0")
    implementation("androidx.media3:media3-common:1.10.0")
    implementation("androidx.appcompat:appcompat:1.6.1")
}
