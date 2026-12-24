plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

android {
    namespace = "nl.gridbreaker"
    compileSdk { version = release(37) { minorApiLevel = 1 } }
    defaultConfig {
        applicationId = "nl.gridbreaker.app"
        minSdk = 26
        targetSdk = 36
        versionCode = 3
        versionName = "2.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }
    // MediaExtractor reads the sounds straight out of the package.
    androidResources { noCompress += "flac" }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures { compose = true; buildConfig = true }
}

// One copy of the sounds, the music and the played examples: the iPhone app's own.
abstract class SharedAssets : DefaultTask() {
    @get:InputFiles @get:PathSensitive(PathSensitivity.RELATIVE) abstract val files: ConfigurableFileCollection
    @get:OutputDirectory abstract val output: DirectoryProperty
    @get:Inject abstract val system: FileSystemOperations

    @TaskAction fun copy() {
        system.sync {
            from(files)
            into(output)
            includeEmptyDirs = false
            // An Xcode asset is a folder with the same file name in every one.
            eachFile { if (name == "art.jpg") { path = "charges/${file.parentFile.name.substringBefore('.')}.jpg" } }
        }
    }
}
val sharedAssets = tasks.register<SharedAssets>("sharedAssets") {
    val ios = rootDir.resolve("../App/GRID_BREAKER")
    files.from(fileTree(ios.resolve("Sounds")) { include("*.flac") }, fileTree(ios.resolve("Music")) { include("*.mp3", "beats.json") }, ios.resolve("takedown_demos.json"),
        fileTree(ios.resolve("Assets.xcassets/Charges")) { include("**/art.jpg") },
        // The font and the icons may be passed on as long as their licences come along.
        fileTree(rootDir.resolve("licenses")))
}
androidComponents.onVariants { it.sources.assets?.addGeneratedSourceDirectory(sharedAssets, SharedAssets::output) }

kotlin { compilerOptions { freeCompilerArgs.add("-Xcontext-sensitive-resolution") } }

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.activity:activity-compose:1.12.0")
}
