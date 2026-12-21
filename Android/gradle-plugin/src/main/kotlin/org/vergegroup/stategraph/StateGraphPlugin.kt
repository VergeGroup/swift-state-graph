package org.vergegroup.stategraph

import com.android.build.api.dsl.ApplicationExtension
import com.android.build.api.variant.ApplicationAndroidComponentsExtension
import org.gradle.api.Plugin
import org.gradle.api.Project
import org.gradle.api.file.DirectoryProperty
import org.gradle.api.file.RegularFileProperty
import org.gradle.api.provider.Property
import org.gradle.api.tasks.Exec
import org.gradle.kotlin.dsl.create
import org.gradle.kotlin.dsl.getByType
import org.gradle.kotlin.dsl.register

abstract class StateGraphExtension {
    abstract val packageDirectory: DirectoryProperty
    abstract val model: RegularFileProperty
    abstract val libraryName: Property<String>
}

/** Generate delegates and package the Swift library for the app's selected ABIs. */
class StateGraphPlugin : Plugin<Project> {
    override fun apply(project: Project) = with(project) {
        val integration = gradle.includedBuild("stategraph-android").projectDir
        val config = extensions.create<StateGraphExtension>("stateGraph")
        config.packageDirectory.convention(rootProject.layout.projectDirectory)
        val generated = layout.buildDirectory.dir("generated/stategraph")
        val components = extensions.getByType<ApplicationAndroidComponentsExtension>()

        // The included build supplies the runtime used by the generated Kotlin code.
        dependencies.add("implementation", "org.vergegroup.stategraph:stategraph-compose")

        components.finalizeDsl { android: ApplicationExtension ->
            val namespace = requireNotNull(android.namespace) { "StateGraph requires an Android namespace" }
            val abis = android.defaultConfig.ndk.abiFilters
            if (abis.isEmpty()) abis.addAll(listOf("arm64-v8a", "x86_64"))

            val consumer = config.packageDirectory.get().asFile
            val model = config.model.get().asFile
            val library = config.libraryName.get()
            val buildSwift = tasks.register<Exec>("buildSwift") {
                group = "build"
                description = "Generate StateGraph bindings and build the Swift model for Android"
                // SwiftPM builds the consumer, the Android integration and StateGraph Core.
                for (pkg in listOf(consumer, integration, integration.parentFile)) {
                    inputs.files(pkg.resolve("Package.swift"), pkg.resolve("Package.resolved"))
                    inputs.files(fileTree(pkg.resolve("Sources")) {
                        include("**/*.swift")
                        exclude("**/*.generated.swift")
                    })
                }
                val script = integration.resolve("build-swift.sh")
                inputs.file(script)
                inputs.file(model)
                inputs.property("kotlinPackage", namespace)
                inputs.property("nativeLibrary", library)
                inputs.property("abis", abis)
                listOf("ANDROID_NDK_HOME", "SWIFT_SDKS_PATH", "SWIFT_ANDROID_SDK", "SWIFT_BIN").forEach {
                    inputs.property(it, providers.environmentVariable(it).orElse(""))
                }
                outputs.dir(generated)
                outputs.file(model.resolveSibling("Bindings.generated.swift"))
                workingDir(consumer)
                commandLine("bash", script, model, namespace, library, generated.get().asFile, *abis.toTypedArray())
            }

            val main = android.sourceSets.getByName("main")
            main.jniLibs.directories.add(generated.get().dir("jniLibs").asFile.path)
            main.kotlin.directories.add(generated.get().dir("kotlin").asFile.path)
            tasks.named("preBuild").configure { dependsOn(buildSwift) }
        }
    }
}
