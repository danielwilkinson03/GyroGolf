import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

// Signing: one keystore for both apps, committed to this private repo so every CI build is signed
// identically and updates install over the top (see INSTALL.md for the trade-off).
val keystoreProps = Properties().apply {
    rootProject.file("keystore/keystore.properties").inputStream().use { load(it) }
}
// Version code increases with every CI run so updates always install cleanly.
val runNumber = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()

android {
    namespace = "app.gyrogolf.phone"
    compileSdk = 35

    defaultConfig {
        applicationId = "app.gyrogolf.phone"
        minSdk = 26
        targetSdk = 35
        versionCode = runNumber
        versionName = "0.2.$runNumber"
    }

    signingConfigs {
        create("gyrogolf") {
            storeFile = rootProject.file(keystoreProps.getProperty("storeFile"))
            storePassword = keystoreProps.getProperty("storePassword")
            keyAlias = keystoreProps.getProperty("keyAlias")
            keyPassword = keystoreProps.getProperty("keyPassword")
        }
    }

    buildTypes {
        getByName("release") {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("gyrogolf")
        }
        getByName("debug") {
            signingConfig = signingConfigs.getByName("gyrogolf")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    kotlinOptions { jvmTarget = "17" }

    // The game's web code is bundled from ../public + ../shared by scripts/build-web.mjs.
    sourceSets["main"].assets.srcDirs(rootProject.file("../build/web/phone"))
    buildFeatures { buildConfig = true }
    // Lint runs locally if wanted; skipping it keeps CI builds fast.
    lint { checkReleaseBuilds = false }
    // android.util.Log etc. return defaults in JVM unit tests.
    testOptions { unitTests.isReturnDefaultValues = true }
}

val buildWeb by tasks.registering(Exec::class) {
    description = "Bundle the shared JavaScript game code into assets"
    workingDir = rootProject.file("..")
    commandLine("npm", "run", "build:web", "--", "phone")
    inputs.dir(rootProject.file("../shared"))
    inputs.dir(rootProject.file("../public"))
    inputs.dir(rootProject.file("../courses"))
    outputs.dir(rootProject.file("../build/web/phone"))
}
tasks.named("preBuild") { dependsOn(buildWeb) }

dependencies {
    implementation("androidx.activity:activity-ktx:1.9.3")
    implementation("androidx.core:core-ktx:1.13.1")
    implementation(project(":common"))
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20240303")
    implementation("com.journeyapps:zxing-android-embedded:4.3.0")
}
