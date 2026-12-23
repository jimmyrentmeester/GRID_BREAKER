// The rules and the screens of the Android app on a plain computer: no Android SDK, no phone.
// `gradle run --args=check` replays the recorded games, `--args="shots <folder>"` draws every screen.
plugins {
    kotlin("jvm") version "2.5.0"
    id("org.jetbrains.kotlin.plugin.compose") version "2.5.0"
    application
}

kotlin.sourceSets["main"].kotlin.srcDirs("../app/src/main/kotlin/nl/gridbreaker/core", "../app/src/main/kotlin/nl/gridbreaker/ui",
    "../app/src/main/kotlin/nl/gridbreaker/sound")

dependencies {
    // The last Compose for desktop that needs nothing outside Maven Central.
    val compose = "1.5.12"
    implementation("org.jetbrains.compose.foundation:foundation-desktop:$compose")
    implementation("org.jetbrains.compose.ui:ui-desktop:$compose")
    implementation("org.jetbrains.skiko:skiko-awt-runtime-linux-x64:0.7.85.4")
    implementation("org.json:json:20240303")
}

application { mainClass.set("DeskKt") }
kotlin { compilerOptions { freeCompilerArgs.add("-Xcontext-sensitive-resolution") } }
