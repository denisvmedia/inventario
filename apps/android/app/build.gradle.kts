import java.util.Properties

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("org.jetbrains.kotlin.plugin.compose")
}
val releaseVersion = Properties().apply {
    rootProject.file("version.properties").inputStream().use(::load)
}

val licenseAssets = layout.buildDirectory.dir("generated/license-assets")
val bundleLicenses = tasks.register<Sync>("bundleLicenses") {
    from(rootProject.file("LICENSE"))
    from(rootProject.file("THIRD_PARTY_NOTICES"))
    into(licenseAssets)
}
tasks.named("preBuild") { dependsOn(bundleLicenses) }

android {
    sourceSets.named("main") { assets.srcDir(licenseAssets) }
    namespace = "uk.vojt.denis.inventario"
    compileSdk = 36

    defaultConfig {
        applicationId = "uk.vojt.denis.inventario"
        minSdk = 26
        targetSdk = 36
        versionCode = releaseVersion.getProperty("versionCode").toInt()
        versionName = releaseVersion.getProperty("versionName")
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        resourceConfigurations += listOf("en", "cs", "ru")
    }
    // Two apps from one code base: one for inventories, one for the people who run a server.
    flavorDimensions += "app"
    productFlavors {
        create("inventory") { isDefault = true }
        create("admin") { applicationIdSuffix = ".admin" }
    }
    buildTypes {
        debug {
            applicationIdSuffix = ".debug"
        }
    }
    buildFeatures {
        buildConfig = true
        compose = true
    }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    testOptions {
        unitTests.all {
            it.systemProperty("inventario.swagger", rootProject.file("../../go/docs/swagger.json").absolutePath)
            val vectors = rootProject.file("../parity/vectors")
            it.systemProperty("inventario.vectors", vectors.absolutePath)
            it.inputs.dir(vectors).withPathSensitivity(PathSensitivity.RELATIVE)
        }
    }
}

kotlin {
    jvmToolchain(17)
}

dependencies {
    val compose = platform("androidx.compose:compose-bom:2026.05.00")
    val camera = "1.6.2"
    implementation(compose)
    implementation("androidx.activity:activity-compose:1.13.1")
    implementation("androidx.browser:browser:1.10.0")
    implementation("androidx.camera:camera-camera2:$camera")
    implementation("androidx.camera:camera-compose:$camera")
    implementation("androidx.camera:camera-lifecycle:$camera")
    implementation("androidx.compose.animation:animation")
    implementation("androidx.compose.foundation:foundation")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.compose.ui:ui")
    implementation("androidx.core:core-ktx:1.17.0")
    implementation("androidx.exifinterface:exifinterface:1.4.2")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.10.0")
    implementation("androidx.navigation:navigation-compose:2.9.8")
    implementation("com.google.zxing:core:3.5.4")
    implementation("com.squareup.okhttp3:okhttp:5.3.2")
    implementation("me.saket.telephoto:zoomable:0.19.0")
    testImplementation("junit:junit:4.13.2")
    testImplementation("org.json:json:20250517")
    testImplementation("com.squareup.okhttp3:mockwebserver:5.3.2")
    androidTestImplementation(compose)
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    // Compose brings an older Espresso, which does not start on Android 17.
    androidTestImplementation("androidx.test.espresso:espresso-core:3.7.0")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    androidTestImplementation("androidx.test.uiautomator:uiautomator:2.3.0")
    androidTestImplementation("com.squareup.okhttp3:mockwebserver:5.3.2")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
