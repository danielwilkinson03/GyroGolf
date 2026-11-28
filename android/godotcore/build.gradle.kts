plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

// Godot Android plugin for the phone-only game (app.gyrogolf): 200 Hz gyro, the JavaScript game
// core (swing detector, physics, rules, rooms) in a headless WebView, Cast button + cast detection,
// thermal/battery. Built as an AAR and dropped into godot/addons/gyrogolf/bin by the build.
android {
    namespace = "app.gyrogolf.core"
    compileSdk = 35
    defaultConfig { minSdk = 26 }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    lint { checkReleaseBuilds = false }
    // Share the server/API/discovery code with the old apps without a second AAR.
    sourceSets["main"].java.srcDirs("src/main/java", rootProject.file("common/src/main/java"))
}

dependencies {
    compileOnly("org.godotengine:godot:4.5.1.stable")
    // Also declared to the Godot export (addons/gyrogolf/export_plugin.gd) so they're in the app.
    implementation("org.java-websocket:Java-WebSocket:1.5.7")
    implementation("androidx.webkit:webkit:1.12.1")
    implementation("androidx.mediarouter:mediarouter:1.7.0")
}

val copyAar by tasks.registering(Copy::class) {
    from(layout.buildDirectory.file("outputs/aar/godotcore-release.aar"))
    into(rootProject.file("../godot/addons/gyrogolf/bin"))
    rename { "gyrogolf-core.aar" }
}
tasks.matching { it.name == "assembleRelease" }.configureEach { finalizedBy(copyAar) }
