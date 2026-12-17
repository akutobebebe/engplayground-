#!/bin/bash
# Build a local, ad hoc signed app for the current Mac with Swift 6 and macOS CLT.
set -euo pipefail
cd "$(dirname "$0")/.."

export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$PWD/.build/ModuleCache}"
mkdir -p "$CLANG_MODULE_CACHE_PATH" dist
swift_build=(xcrun swift build --disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security -c release)
"${swift_build[@]}" --product Lexi
bin=$("${swift_build[@]}" --show-bin-path)

stage=$(mktemp -d "$PWD/dist/.build-XXXXXXXX")
target="$PWD/dist/Lexi.app"
cleanup() {
    if [[ -e "$stage/previous.app" && ! -e "$target" ]]; then
        mv "$stage/previous.app" "$target" || return
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
app="$stage/Lexi.app"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"
install -m 755 "$bin/Lexi" "$app/Contents/MacOS/Lexi"
install -m 644 Artwork/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
ditto --norsrc "$bin/Lexi_Lexi.bundle" "$resources/Lexi_Lexi.bundle"
for asset in Words.tsv Dusk.jpg; do
    if [[ -z "$(find "$resources/Lexi_Lexi.bundle" -type f -name "$asset" -size +0c -print)" ]]; then
        echo "Missing packaged resource: $asset" >&2
        exit 1
    fi
done

install -m 644 Artwork/Lexi.icns "$resources/Lexi.icns"
xattr -cr "$app"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict --verbose=2 "$app"

# Only replace a previous Lexi build after the new one passes verification.
if [[ -e "$target" || -L "$target" ]]; then
    if [[ -L "$target" || ! -d "$target" ]] ||
       [[ "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist" 2>/dev/null)" != local.lexi.Lexi ]]; then
        echo "Refusing to replace an unrelated path: $target" >&2
        exit 1
    fi
    mv "$target" "$stage/previous.app"
fi
mv "$app" "$target"
printf 'Built %s\n' "$target"
