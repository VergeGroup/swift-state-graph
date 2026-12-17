plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

val abis = providers.gradleProperty("abi").orElse("arm64-v8a,x86_64").get().split(",")
val generated = layout.buildDirectory.dir("generated/stategraph")

val buildSwift by tasks.registering(Exec::class) {
    inputs.files(rootProject.files("Package.swift", "Package.resolved", "build-swift.sh", "../../Package.swift"))
    inputs.files(rootProject.fileTree("Sources") {
        include("**/*.swift")
        exclude("**/*.generated.swift")
    })
    inputs.files(rootProject.fileTree("../../Sources") { include("**/*.swift") })
    inputs.property("abis", abis)
    listOf("ANDROID_NDK_HOME", "SWIFT_SDKS_PATH", "SWIFT_ANDROID_SDK", "SWIFT_BIN").forEach {
        inputs.property(it, providers.environmentVariable(it).orElse(""))
    }
    outputs.dir(generated)
    outputs.file(rootProject.file("Sources/ComposeBridge/Bindings.generated.swift"))
    workingDir(rootDir)
    commandLine("bash", "build-swift.sh", generated.get().asFile, *abis.toTypedArray())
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
        ndk { abiFilters += abis }
    }

    buildFeatures { compose = true }
    sourceSets.getByName("main").jniLibs.directories.add(generated.get().dir("jniLibs").asFile.path)
    sourceSets.getByName("main").kotlin.directories.add(generated.get().dir("kotlin").asFile.path)
}

tasks.named("preBuild") { dependsOn(buildSwift) }

dependencies {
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
