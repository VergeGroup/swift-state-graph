plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.vergegroup.stategraph")
}

stateGraph {
    model.set(rootProject.file("Sources/ComposeBridge/ReadingLight.swift"))
    libraryName.set("ComposeBridge")
}

android {
    namespace = "org.vergegroup.stategraph"
    compileSdk = 36

    defaultConfig {
        applicationId = "org.vergegroup.stategraph.light"
        minSdk = 28
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
        providers.gradleProperty("abi").orNull?.let { ndk.abiFilters += it.split(",") }
    }

    buildFeatures { compose = true }
}

dependencies {
    implementation("org.vergegroup.stategraph:stategraph-compose")
    val compose = platform("androidx.compose:compose-bom:2025.09.01")
    implementation(compose)
    implementation("androidx.activity:activity-compose:1.11.0")
    implementation("androidx.compose.material3:material3")
    androidTestImplementation(compose)
    androidTestImplementation("androidx.compose.ui:ui-test-junit4")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
    debugImplementation("androidx.compose.ui:ui-test-manifest")
}
