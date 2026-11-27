plugins {
    id("com.android.library")
    id("org.jetbrains.kotlin.android")
}

// Native pieces both apps share: the LAN game server, course storage + fetch proxy, network
// discovery, memory stats and the phone -> TV video stream protocol.
android {
    namespace = "app.gyrogolf.common"
    compileSdk = 35
    defaultConfig { minSdk = 26 }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }
    lint { checkReleaseBuilds = false }
}

dependencies {
    api("org.java-websocket:Java-WebSocket:1.5.7")
    api("androidx.webkit:webkit:1.12.1")
}
