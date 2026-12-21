plugins {
    `kotlin-dsl`
}

dependencies {
    compileOnly("com.android.tools.build:gradle-api:9.1.1")
}

gradlePlugin {
    plugins {
        create("stateGraph") {
            id = "org.vergegroup.stategraph"
            implementationClass = "org.vergegroup.stategraph.StateGraphPlugin"
        }
    }
}
