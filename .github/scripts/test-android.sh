#!/usr/bin/env bash
set -euo pipefail

# Run against the selected emulator. Set ANDROID_SERIAL if multiple devices are attached.
case "$(adb shell getprop ro.product.cpu.abi | tr -d '\r')" in
  x86_64) arch=x86_64 ;;
  arm64-v8a) arch=aarch64 ;;
  *) echo "Expected an x86_64 or arm64-v8a emulator" >&2; exit 1 ;;
esac

sdk=swift-6.4.2-RELEASE_android
sdk_root="${SWIFT_SDKS_PATH:?}/$sdk.artifactbundle/swift-android"
runtime="$sdk_root/swift-resources/usr/lib/swift-$arch/android"
ndk="${ANDROID_NDK_HOME:?}/toolchains/llvm/prebuilt"
runner=StateGraphTests-test-runner
build=(swift build --build-system swiftbuild --swift-sdks-path "$SWIFT_SDKS_PATH"
  --swift-sdk "$sdk" --triple "$arch-unknown-linux-android23")

# Select the runtime tests without cross-compiling host-only macro tests.
"${build[@]}" --target "$runner"
bin=$("${build[@]}" --show-bin-path)

remote=$(adb shell 'mktemp -d /data/local/tmp/stategraph.XXXXXXXX' | tr -d '\r')
[[ "$remote" =~ ^/data/local/tmp/stategraph\.[a-zA-Z0-9]+$ ]] || exit 1
trap 'adb shell "rm -rf $remote"' EXIT
adb push "$bin/$runner" "$bin"/*.so "$runtime"/*.so \
  "$ndk"/*/sysroot/usr/lib/"$arch-linux-android"/libc++_shared.so "$remote/"

# The default entry point only runs XCTest. Propagate failures from either runner.
adb shell "cd $remote && chmod +x $runner && mkdir .config .cache &&
  export LD_LIBRARY_PATH=$remote HOME=$remote TMPDIR=$remote XDG_CONFIG_HOME=$remote/.config XDG_CACHE_HOME=$remote/.cache &&
  ./$runner && ./$runner --testing-library swift-testing"
