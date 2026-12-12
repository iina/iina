#!/bin/bash
# Build IINA.app with Command Line Tools only (no Xcode).
#
# Same mechanism as Pearcleaner's Scripts/build-app-clt.sh:
#   - swiftc (CLT) compiles the app sources; vendored prebuilt artifacts
#     fill what CLT cannot build (compiled nibs, Assets.car, Sparkle,
#     OpenInIINA.appex, Info.plist)
#   - hand-assembled .app bundle: Contents/{MacOS,Frameworks,Resources,PlugIns}
#   - ad-hoc signed deepest first
#
# Vendoring rules:
#   - Resources (nibs, Assets.car, lproj, icns, strings, config) come from the
#     seed Xcode Release product; CLT has no ibtool/actool so they cannot be
#     regenerated. The seed lives in this worktree under
#     build/DerivedData/Build/Products/Release/IINA.app.
#   - Sparkle.framework, OpenInIINA.appex, youtube-dl are also vendored from
#     the seed (unchanged by feature work on app sources).
#   - iina-cli and iina-plugin compile from source; their SPM deps build in a
#     scratch SwiftPM package so CLT swiftc accepts the modules.
#   - Just, PromiseKit and GRMustache (Mustache) are linked into the main
#     executable from the same scratch SwiftPM build.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$PWD"

die() { echo "error: $*" >&2; exit 1; }

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Library/Developer/CommandLineTools}"
SCRATCH="${IINA_CLT_SCRATCH:-$HOME/.jcode/scratch/iina-clt-build}"
DEPS="$SCRATCH/deps"
DEPS_BUILD="$DEPS/.build/release"
INTERM="$DEPS/.build/out/Intermediates.noindex"
OUT="build/clt/IINA.app"
APP_BUILD="184"

SEED="$REPO/build/DerivedData/Build/Products/Release/IINA.app"
[ -d "$SEED" ] || die "seed product missing: $SEED (vendored nibs/Assets/Sparkle/appex cannot be rebuilt without Xcode)"

SDK="$(xcrun --show-sdk-path)"
[ -d "$SDK" ] || die "no macOS SDK under CLT; is xcode-select pointing at /Library/Developer/CommandLineTools?"
[ -d deps/lib ] || die "deps/lib missing (run other/download_libs.sh)"
[ -d deps/include ] || die "deps/include missing"
[ -d iina ] || die "run from the iina repo root"

# Deployment.xcconfig sets MACOSX_DEPLOYMENT_TARGET = 12; the seed binary was
# linked with minos 12.0 and Just's module requires 12.0.
MACOS_MIN=12.0

# --- 1. scratch SwiftPM build of the SPM dependencies --------------------
# The deps package clones the repos once and always builds them with CLT
# swiftc, so the .o files and swiftmodules are accepted by the app compile
# below (CLT's linker only links swiftmodules its own compiler stamped).
if [ ! -f "$DEPS/Package.swift" ]; then
    mkdir -p "$DEPS"
    cat > "$DEPS/Package.swift" <<'EOF'
// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "IINADeps",
    platforms: [.macOS(.v10_15)],
    products: [.library(name: "IINADeps", targets: ["IINADeps"])],
    dependencies: [
        .package(name: "Just", path: "Just"),
        .package(name: "PromiseKit", path: "PromiseKit"),
        .package(name: "GRMustache", path: "GRMustache"),
        .package(name: "Sparkle", path: "Sparkle"),
    ],
    targets: [
        .target(name: "IINADeps", dependencies: [
            .product(name: "Just", package: "Just"),
            .product(name: "PromiseKit", package: "PromiseKit"),
            .product(name: "Mustache", package: "GRMustache"),
            .product(name: "Sparkle", package: "Sparkle"),
        ])
    ]
)
EOF
fi
for dep in Just PromiseKit GRMustache Sparkle; do
    if [ ! -f "$DEPS/$dep/Package.swift" ]; then
        case "$dep" in
            Just) url=https://github.com/dduan/Just; ref=0.8.0 ;;
            PromiseKit) url=https://github.com/mxcl/PromiseKit; ref=6.22.1 ;;
            GRMustache) url=https://github.com/groue/GRMustache.swift; ref=4.2.0 ;;
            Sparkle) url=https://github.com/sparkle-project/Sparkle; ref=2.9.6 ;;
        esac
        git clone --depth 1 -b "$ref" "$url" "$DEPS/$dep" \
            || git -c http.proxy=socks5h://127.0.0.1:1080 clone --depth 1 -b "$ref" "$url" "$DEPS/$dep" \
            || die "cannot clone $url (direct and socks5h://127.0.0.1:1080 both failed)"
    fi
done
mkdir -p "$DEPS/Sources/IINADeps"
if [ ! -f "$DEPS/Sources/IINADeps/lib.swift" ]; then
    printf 'import Just\nimport PromiseKit\nimport Mustache\nimport Sparkle\n' > "$DEPS/Sources/IINADeps/lib.swift"
fi
( cd "$DEPS" && swift build -c release ) \
    || die "swift build of deps failed in $DEPS"

rm -rf build/clt
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Frameworks" \
         "$OUT/Contents/Resources" "$OUT/Contents/PlugIns"

# --- 2. vendored artifacts from the seed Xcode product --------------------
# Resources: compiled nibs, Assets.car, lproj, icns, strings, config.
ditto "$SEED/Contents/Resources" "$OUT/Contents/Resources"
# Sparkle and the OpenInIINA extension are binary artifacts; keep them.
ditto "$SEED/Contents/Frameworks/Sparkle.framework" "$OUT/Contents/Frameworks/Sparkle.framework"
ditto "$SEED/Contents/PlugIns/OpenInIINA.appex" "$OUT/Contents/PlugIns/OpenInIINA.appex"
# Info.plist is the Xcode-generated one (build 183); bump CFBundleVersion.
plutil -replace CFBundleVersion -string "$APP_BUILD" \
    "$SEED/Contents/Info.plist" -o "$OUT/Contents/Info.plist"
plutil -remove CFBundleSupportedPlatforms "$OUT/Contents/Info.plist" 2>/dev/null || true
printf 'APPL????' > "$OUT/Contents/PkgInfo"

# --- 3. main executable: whole-module Swift, then ObjC, then link ----------
# FFmpegController.m uses FFmpegLogger, a Swift @objc class exposed to ObjC via
# the Xcode-generated IINA-Swift.h. swiftc cannot generate that header, so a
# scratch one is written with the interface it needs, and the ObjC objects
# link against the Swift objects from the emit-objects pass.
OBJ="$SCRATCH/obj"
rm -rf "$OBJ"; mkdir -p "$OBJ"
SWIFTOBJ="$SCRATCH/swiftobj"
rm -rf "$SWIFTOBJ"; mkdir -p "$SWIFTOBJ"
cat > "$OBJ/IINA-Swift.h" <<'EOF'
#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
// Same ObjC runtime name the Swift @objc class gets (module IINA), matching
// the SWIFT_CLASS macro Xcode emits in IINA-Swift.h; the classref symbol then
// resolves against the Swift-emitted _OBJC_CLASS_$__TtC4IINA12FFmpegLogger.
__attribute__((objc_runtime_name("_TtC4IINA12FFmpegLogger")))
@interface FFmpegLogger : NSObject
+ (void)debug:(NSString *)message;
+ (void)error:(NSString *)message;
+ (void)warn:(NSString *)message;
@end
NS_ASSUME_NONNULL_END
EOF

# Vendored macro plugins: CLT's compiler cannot expand @State (SwiftUIMacros)
# without them. Same mechanism as Pearcleaner's Vendor/SwiftMacroPlugins.
MACRO_PLUGINS="${IINA_MACRO_PLUGINS:-$HOME/Documents/projects/Pearcleaner/Vendor/SwiftMacroPlugins}"
[ -f "$MACRO_PLUGINS/libSwiftUIMacros.dylib" ] || die "libSwiftUIMacros.dylib missing in $MACRO_PLUGINS (set IINA_MACRO_PLUGINS)"

SOURCES=$(find iina -maxdepth 1 -name '*.swift')
# Xcode's GenerateAssetSymbols emits NSImage/NSColor members for the
# imagesets and colorsets in Assets.xcassets; CLT swiftc has no such codegen,
# so the shim is generated from the catalog instead. Xcode's rule: member
# name is the asset name with the first character lowercased.
SHIM="$SCRATCH/AssetSymbolsShim.swift"
find iina/Assets.xcassets \
    \( -name '*.imageset' -o -name '*.colorset' -o -name '*.symbolset' \) \
    | python3 -c '
import os, re, sys
for line in sys.stdin:
    path = line.strip()
    name = re.sub(r"\.(imageset|colorset|symbolset)$", "", os.path.basename(path))
    member = re.sub(r"[-_.](.)", lambda m: m.group(1).upper(), name)
    member = member[0].lower() + member[1:]
    kind = "NSColor" if path.endswith(".colorset") else "NSImage"
    print(f"  static let {member} = {kind}(named: \"{name}\")!")
' | sort -u > "$SCRATCH/asset-members.txt"
{
    echo 'import Cocoa'
    echo
    echo 'extension NSImage {'
    grep 'NSImage' "$SCRATCH/asset-members.txt" || true
    echo '}'
    echo
    echo 'extension NSColor {'
    grep 'NSColor' "$SCRATCH/asset-members.txt" || true
    echo '}'
} > "$SHIM"
swiftc \
    -sdk "$SDK" \
    -target arm64-apple-macosx$MACOS_MIN \
    -swift-version 5 \
    -O -whole-module-optimization \
    -plugin-path /Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing \
    -plugin-path "$MACRO_PLUGINS" \
    -import-objc-header iina/iina-Bridging-Header.h \
    -Xcc -I"$PWD/iina" \
    -Xcc -I"$PWD/deps/include" \
    -L deps/lib \
    -F "$SDK/System/Library/PrivateFrameworks" -framework PIP \
    -F "$SDK/System/Library/Frameworks" -framework CoreDisplay \
    -I "$DEPS_BUILD" \
    -Xcc -fmodule-map-file="$INTERM/GeneratedModuleMaps/GRMustacheKeyAccess.modulemap" \
    -Xcc -I"$INTERM/GeneratedModuleMaps" \
    -emit-object -module-name IINA \
    -emit-module-path "$SWIFTOBJ/iina.swiftmodule" \
    -o "$SWIFTOBJ/iina.o" \
    $SOURCES \
    "$SHIM"

for m in FFmpegController FixedFontManager ObjcUtils; do
    clang -arch arm64 -mmacosx-version-min=$MACOS_MIN -fobjc-arc \
        -isystem deps/include -I iina -I "$OBJ" \
        -c "iina/$m.m" -o "$OBJ/$m.o"
done

# PIP and CoreDisplay binaries live only in the dyld shared cache on this
# OS; the SDK .tbd stubs provide the symbols and the load commands.
# Sparkle must be linked as well: MainMenu.nib instantiates SPUStandardUpdaterController
# and wires it to AppDelegate.updaterController. Without the link Sparkle's classes never
# register, the nib decodes a bare NSObject placeholder in place of the controller, and
# Settings crashes with NSUnknownKeyException on the "updater" KVC binding.
swiftc \
    -sdk "$SDK" \
    -target arm64-apple-macosx$MACOS_MIN \
    -L deps/lib \
    -F "$SDK/System/Library/PrivateFrameworks" -framework PIP \
    -F "$SDK/System/Library/Frameworks" -framework CoreDisplay \
    -F "$OUT/Contents/Frameworks" -framework Sparkle \
    -framework Accelerate \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -Xlinker -rpath -Xlinker /usr/lib/swift \
    -emit-executable -module-name IINA \
    -o "$OUT/Contents/MacOS/IINA" \
    "$SWIFTOBJ/iina.o" \
    "$OBJ"/FFmpegController.o "$OBJ"/FixedFontManager.o "$OBJ"/ObjcUtils.o \
    "$DEPS_BUILD"/Just.o "$DEPS_BUILD"/PromiseKit.o "$DEPS_BUILD"/Mustache.o \
    "$DEPS_BUILD"/GRMustacheKeyAccess.o \
    deps/lib/libavcodec.63.dylib deps/lib/libavformat.63.dylib deps/lib/libavutil.61.dylib \
    deps/lib/libswscale.10.dylib deps/lib/libswresample.7.dylib deps/lib/libavfilter.12.dylib \
    deps/lib/libavdevice.63.dylib deps/lib/libmpv.2.dylib \
    deps/lib/libssl.4.dylib deps/lib/libcrypto.4.dylib

# --- 4. dylibs from deps/lib into Contents/Frameworks ----------------------
# deps/lib install names are already @rpath-relative; copy everything
# including the symlinks, then drop only the stale versions nothing
# references (the seed product keeps the whole libcurl/libssl/libcrypto set).
ditto deps/lib "$OUT/Contents/Frameworks"
for f in libplacebo.360.dylib libbluray.3.dylib \
         libunibreak.7.dylib; do
    rm -f "$OUT/Contents/Frameworks/$f"
done

# --- 5. helper binaries from source ----------------------------------------
# youtube-dl is a vendored universal binary from deps/executable.
[ -f deps/executable/youtube-dl ] || die "deps/executable/youtube-dl missing"
cp deps/executable/youtube-dl "$OUT/Contents/MacOS/youtube-dl"

swiftc -sdk "$SDK" -target arm64-apple-macosx$MACOS_MIN -swift-version 5 -O \
    -o "$OUT/Contents/MacOS/iina-cli" \
    iina-cli/main.swift iina/Regex.swift

swiftc -sdk "$SDK" -target arm64-apple-macosx$MACOS_MIN -swift-version 5 -O \
    -I "$DEPS_BUILD" \
    -Xcc -fmodule-map-file="$INTERM/GeneratedModuleMaps/GRMustacheKeyAccess.modulemap" \
    -Xcc -I"$INTERM/GeneratedModuleMaps" \
    -o "$OUT/Contents/MacOS/iina-plugin" \
    iina-plugin/main.swift \
    "$DEPS_BUILD/Mustache.o" "$DEPS_BUILD/GRMustacheKeyAccess.o"

# --- 6. ad-hoc sign everything, deepest first ------------------------------
# Loose dylibs keep whatever signature they shipped with; deps/lib dylibs were
# install-name patched on this machine, so re-sign every one of them, then the
# nested bundles, then the outer app. Nothing may touch the bundle after this.
find "$OUT/Contents/Frameworks" -name '*.dylib' -exec codesign --force --sign - {} +
codesign --force --sign - "$OUT/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - "$OUT/Contents/PlugIns/OpenInIINA.appex"
codesign --force --sign - "$OUT"

echo "bundle at: $OUT"
echo "vendored from seed product: Resources (nibs/Assets.car), Sparkle.framework, OpenInIINA.appex, Info.plist"
echo "built: IINA executable (swiftc + 3 ObjC .o), iina-cli, iina-plugin; dylibs from deps/lib"
