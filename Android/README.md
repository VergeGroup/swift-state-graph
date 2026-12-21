# StateGraph for Android

This experimental integration exposes Swift models as ordinary Compose state.
It builds from a local checkout with SwiftPM and an included Gradle build.
The core Swift package has no Android integration dependencies.

- [StateGraphAndroid](Sources/StateGraphAndroid/AndroidBinding.swift) owns the Swift
  observation, native handle and JNI callback.
- [stategraph-compose](stategraph-compose/src/main/kotlin/org/vergegroup/stategraph/compose/SwiftBinding.kt)
  publishes each field as Compose state and releases the binding on disposal.
- [StateGraphBindings](Sources/StateGraphBindings) runs on the host and generates
  both sides of the model-specific JNI interface.
- The [Gradle plugin](gradle-plugin/src/main/kotlin/org/vergegroup/stategraph/StateGraphPlugin.kt)
  runs the generator, cross-compiles the app's Swift library and packages its
  native dependencies.

The [reading light example](../Examples/AndroidCompose) includes a complete
app, setup instructions and emulator tests.

## Use in another app

These snippets assume a checkout at `../swift-state-graph` relative to the
app's Gradle root, with the app's Swift package at that root.

### Swift

Create a dynamic library product in the app's `Package.swift`. Use Swift 6.4
and a matching Swift SDK for Android linked to the NDK.

```swift
// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "CounterApp",
  platforms: [.macOS(.v14)],
  products: [.library(name: "CounterNative", type: .dynamic, targets: ["CounterNative"])],
  dependencies: [
    .package(name: "StateGraph", path: "../swift-state-graph"),
    .package(name: "StateGraphAndroid", path: "../swift-state-graph/Android"),
  ],
  targets: [
    .target(name: "CounterNative", dependencies: [
      .product(name: "StateGraph", package: "StateGraph"),
      .product(name: "StateGraphAndroid", package: "StateGraphAndroid"),
    ])
  ]
)
```

Define the model in `Sources/CounterNative/Counter.swift`.

```swift
import StateGraph

public final class Counter: Sendable {
  @GraphStored public var count: Int32 = 0
  @GraphComputed public var isEven: Bool { count.isMultiple(of: 2) }

  public init() {}
  public func reset() { count = 0 }
}
```

### Gradle

Include the Android build at the top level of `settings.gradle.kts`, outside
`pluginManagement`, so Gradle can resolve both the plugin and the local AAR.

```kotlin
includeBuild("../swift-state-graph/Android") { name = "stategraph-android" }
```

In the Compose application module, apply the plugin after the Android
application plugin. Keep the app's existing Compose compiler and UI setup.
The plugin automatically adds `stategraph-compose` from the same included
build to the app's `implementation` dependencies.

```kotlin
plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
    id("org.vergegroup.stategraph")
}

stateGraph {
    model.set(rootProject.file("Sources/CounterNative/Counter.swift"))
    libraryName.set("CounterNative")
}
```

The plugin uses the Android namespace as the Kotlin package. It builds for
`arm64-v8a` and `x86_64` by default. Select a subset with the app's
`defaultConfig.ndk.abiFilters`. If the Swift package is elsewhere, set
`stateGraph.packageDirectory` to its directory. Set `ANDROID_NDK_HOME` to the
NDK linked to your Swift SDK, then build the app with Gradle.

The `buildSwift` task creates `Bindings.generated.swift` beside the model and
`build/generated/stategraph/kotlin/Bindings.kt` under the app module.
Reserve these paths for generated code and ignore them in version control.

### Compose

```kotlin
@Composable
fun CounterScreen() {
    val counter = rememberCounter()
    Button(onClick = { counter.count++ }) {
        Text(counter.count.toString())
    }
    Text(if (counter.isEven) "Even" else "Odd")
    Button(onClick = counter::reset) { Text("Reset") }
}
```

Public writable `@GraphStored` properties expose `MutableState<T>` and a
delegated `var`. Computed properties and restricted setters expose `State<T>`
and a delegated `val`. For example, `var count by counter.countState` and
`val even: State<Boolean> = counter.isEvenState` use the same snapshot.

## Lifetime and current limits

- Create, mutate and close models on the Android main thread. The generated
  `rememberCounter()` releases its model when forgotten or abandoned. Use
  `Counter().use { … }` or explicitly close a manually created instance.
- Kotlin writes synchronously read back the committed Swift result. Swift
  changes coalesce on the main looper. Each notification reads the latest
  snapshot. Structural equality on each projected field limits recomposition.
- The generator supports one default-constructible `Sendable` class with
  explicitly typed scalar fields and synchronous, parameterless public actions
  with no return clause. `Bool` maps to `Boolean`, `Int32` to `Int`, and
  `Int` and `Int64` to `Long`. `Float`, `Double` and `String` keep their names.
- Each model eagerly projects all exported fields. The integration targets
  small models and debug builds on API 28 or later. R8 rules and publishing
  to a package registry are outside this PoC.

## Test the libraries

From the checkout root, use the example's Gradle wrapper to run the Android
build independently. The last task requires a connected device or emulator.

```sh
swift test --package-path Android
Examples/AndroidCompose/gradlew -p Android :stategraph-compose:assembleDebug :gradle-plugin:validatePlugins
Examples/AndroidCompose/gradlew -p Android :stategraph-compose:connectedDebugAndroidTest
```
