plugins {
    id("com.android.library") version "9.1.1"
}

group = "org.vergegroup.stategraph"

android {
    namespace = "org.vergegroup.stategraph.compose"
    compileSdk = 36
    defaultConfig {
        minSdk = 28
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
}

dependencies {
    api("androidx.compose.runtime:runtime:1.9.2")
    androidTestImplementation("androidx.test.ext:junit:1.3.0")
    androidTestImplementation("androidx.test:runner:1.7.0")
}
