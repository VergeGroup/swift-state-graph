# StateGraph in Jetpack Compose

This sample uses the [StateGraph Android integration](../../Android) to
generate a Kotlin class from [ReadingLight.swift](Sources/ComposeBridge/ReadingLight.swift).
The [screen](app/src/main/kotlin/org/vergegroup/stategraph/MainActivity.kt)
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

Run the Swift and Compose tests for the app and the libraries from this directory.

```sh
swift test
swift test --package-path ../../Android
./gradlew :app:connectedDebugAndroidTest
./gradlew -p ../../Android :stategraph-compose:connectedDebugAndroidTest
```

## Change the model

Edit the Swift properties and rebuild the app. The [app's Gradle configuration](app/build.gradle.kts)
selects the model source and Swift product. The plugin adds `stategraph-compose`
automatically and generates the JNI entry points in
`Sources/ComposeBridge/Bindings.generated.swift` and the Kotlin class in
`app/build/generated/stategraph/kotlin/Bindings.kt`. Both files are ignored by Git.

`rememberReadingLight()` owns the model for the lifetime of the composition.
Recreating the screen starts fresh. See the [integration guide](../../Android)
for the supported types, lifecycle and setup in another project.
