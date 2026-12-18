#!/usr/bin/env bash
set -euo pipefail

# Run in the consuming Swift package. Gradle supplies the app's configuration.
if (( $# < 5 )); then
  echo "Usage: build-swift.sh model.swift kotlin.package NativeLibrary output-dir abi [abi ...]" >&2
  exit 1
fi
integration=$(cd "$(dirname "$0")" && pwd)
model=$1
package=$2
library=$3
out=$4
shift 4
[[ "$model" = /* ]] || model="$PWD/$model"
[[ "$out" = /* ]] || out="$PWD/$out"
if [[ ! -f "$model" || ! -f Package.swift ]]; then
  echo "Run from the Swift package containing $model." >&2
  exit 1
fi
swift_bin=${SWIFT_BIN:-swift}
version=$("$swift_bin" --version | awk '/Swift version / {sub(/.*Swift version /, ""); print $1; exit}')
sdk=${SWIFT_ANDROID_SDK:-swift-$version-RELEASE_android}
if [[ "$(uname -s)" == Darwin ]]; then
  default_sdks=$HOME/Library/org.swift.swiftpm/swift-sdks
else
  default_sdks=${XDG_DATA_HOME:-$HOME/.local/share}/swiftpm/swift-sdks
fi
sdks=${SWIFT_SDKS_PATH:-$default_sdks}
resources="$sdks/$sdk.artifactbundle/swift-android/swift-resources/usr/lib"
if [[ ! -d "$resources" ]]; then
  echo "Missing $sdk in $sdks. See $integration/README.md." >&2
  exit 1
fi
ndk=( "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to the NDK linked to the Swift SDK}"/toolchains/llvm/prebuilt/* )
if [[ ! -x "${ndk[0]}/bin/llvm-readelf" ]]; then
  echo "Cannot find llvm-readelf under ANDROID_NDK_HOME=$ANDROID_NDK_HOME" >&2
  exit 1
fi
mkdir -p "$out/kotlin"
"$swift_bin" run --package-path "$integration" StateGraphBindings \
  "$package" "$library" "$model" "$(dirname "$model")/Bindings.generated.swift" "$out/kotlin/Bindings.kt"

# Only package libraries reachable from the bridge. System libraries are supplied by Android.
copy_library() {
  local file=$1 dependency
  [[ ! -f "$dest/${file##*/}" ]] || return 0
  cp "$file" "$dest/"
  local needed
  needed=$("${ndk[0]}/bin/llvm-readelf" -d "$file" | awk -F'[][]' '/NEEDED/ {print $2}')
  for dependency in $needed; do
    if [[ -f "$bin/$dependency" ]]; then
      copy_library "$bin/$dependency"
    elif [[ -f "$runtime/$dependency" ]]; then
      copy_library "$runtime/$dependency"
    elif [[ "$dependency" == libc++_shared.so ]]; then
      copy_library "${ndk[0]}/sysroot/usr/lib/$arch-linux-android/$dependency"
    fi
  done
}

for abi in "$@"; do
  case $abi in
    arm64-v8a) arch=aarch64 ;;
    x86_64) arch=x86_64 ;;
    *) echo "Unsupported Android ABI: $abi" >&2; exit 1 ;;
  esac
  build=("$swift_bin" build --swift-sdks-path "$sdks" --swift-sdk "$sdk" --triple "$arch-unknown-linux-android28")
  "${build[@]}" --product "$library"
  bin=$("${build[@]}" --show-bin-path)
  runtime="$resources/swift-$arch/android"
  dest="$out/jniLibs/$abi"
  mkdir -p "$dest"
  rm -f "$dest"/*.so
  copy_library "$bin/lib$library.so"
done
