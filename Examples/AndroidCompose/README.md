# StateGraph in Jetpack Compose

This proof of concept generates a Kotlin class from a Swift model. The screen
reads and writes ordinary Kotlin properties. Compose observes each property
without a tracking wrapper around the screen.

```kotlin
@Composable
fun PowerControl() {
    val light = rememberReadingLight()
    Switch(checked = light.isEnabled, onCheckedChange = { light.isEnabled = it })
    Text(light.status)
}
```

The generated class also exposes the Compose states directly.

```kotlin
val power: MutableState<Boolean> = light.isEnabledState
val status: State<String> = light.statusState
var brightness by light.brightnessState
```

Try changing the brightness, then tap **Fade out in 5 seconds**. A Swift
`Task` dims the lamp and turns the switch off. The Kotlin screen has no
timer or polling loop.

## Run the app

The example was built with JDK 21, Android SDK Platform 36, Build Tools 36,
NDK r28c, and the matching open-source Swift 6.4.2 toolchain and Swift SDK
for Android. Follow the [Swift SDK setup guide](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html)
to install the toolchain and link the SDK to the NDK. Put that toolchain's
`swift` on your `PATH`. Set `ANDROID_HOME` to your Android SDK directory.

From the repository root, with an ARM64 or x86_64 device running API 28 or later
connected to adb, run

```sh
cd Examples/AndroidCompose
export ANDROID_NDK_HOME="$ANDROID_HOME/ndk/28.2.13676358"
./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb shell am start -n org.vergegroup.stategraph.light/org.vergegroup.stategraph.MainActivity
```

The default APK contains both ABIs. Use `-Pabi=arm64-v8a` or `-Pabi=x86_64`
to build just one. For a custom Swift installation, set `SWIFT_BIN` to the
Swift executable, `SWIFT_SDKS_PATH` to the directory containing the
`.artifactbundle`, and `SWIFT_ANDROID_SDK` to its identifier, e.g.
`swift-6.4.2-RELEASE_android`.

Run the host tests and the Compose instrumentation tests from this directory.

```sh
swift test
./gradlew :app:connectedDebugAndroidTest
```

## How the binding works

1. Edit [ReadingLight.swift](Sources/ComposeBridge/ReadingLight.swift). It
   imports only StateGraph. The Gradle `buildSwift` task runs
   [GenerateBindings](Sources/GenerateBindings/main.swift) on the host, then
   cross-compiles the bridge and packages the required runtime libraries.
2. The generator writes `Sources/ComposeBridge/Bindings.generated.swift` and
   `app/build/generated/stategraph/kotlin/Bindings.kt`. Public writable
   `@GraphStored` properties become `var` delegates backed by `MutableState`.
   `@GraphComputed` and restricted setters become `val` delegates backed by
   `State`. Public actions become Kotlin methods.
3. [ComposeBinding.swift](Sources/ComposeBridge/ComposeBinding.swift) tracks
   one computed snapshot per model. [SwiftBinding.kt](app/src/main/kotlin/org/vergegroup/stategraph/SwiftBinding.kt)
   reads back each Kotlin edit synchronously. Swift changes enqueue a refresh
   on Android's main looper. Each refresh reads the latest snapshot, so a
   delayed callback cannot replay an old value. Each field uses
   `derivedStateOf` with structural equality to limit recomposition.

## Scope

- The generator reads one default-constructible, `Sendable` class with simple
  identifiers, explicitly typed properties and synchronous parameterless actions
  with no return clause. Swift `Bool` maps to Kotlin `Boolean`, `Int32` to
  `Int`, and `Int` and `Int64` to `Long` on both supported 64-bit ABIs.
  `Float`, `Double` and `String` keep their names.
  The input path and Kotlin package are fixed for this example.
- Create, mutate and close models on the Android main thread.
  `rememberReadingLight()` releases the native subscription and model when
  the composition forgets or abandons it. Recreating the screen starts fresh.
  A manually constructed `ReadingLight()` must be closed by its owner.
- Each model eagerly projects all exported values. The example targets
  small models and debug builds. It does not configure R8 obfuscation.
