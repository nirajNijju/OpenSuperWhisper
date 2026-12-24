#!/bin/bash
# Builds the Release app, signs it and replaces the copy in /Applications.
# History, settings and the Gemini key are kept. If any step before the final
# swap fails, the installed app is left untouched.
#
# Usage:  ./update_local.sh
#         CODE_SIGN_IDENTITY="<name or hash>" ./update_local.sh
#
# See "Updating the installed app" in Readme.md for details and troubleshooting.
set -euo pipefail
cd "$(dirname "$0")"

BUNDLE_ID="ru.starmel.OpenSuperWhisper"
INSTALLED="/Applications/OpenSuperWhisper.app"
STAGED="/Applications/.OpenSuperWhisper-new.app"
BUILT="build/Build/Products/Release/OpenSuperWhisper.app"
DATA="$HOME/Library/Application Support/$BUNDLE_ID"
LOG="build/update_local.log"

fail() { echo "FAILED: $1" >&2; exit 1; }

# macOS ties permissions to the certificate, so always sign with the same one.
IDENTITY="${CODE_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')}"
[ -n "$IDENTITY" ] || fail "no Apple Development certificate found (Xcode > Settings > Accounts)"

build() {
    [ -f asian-autocorrect/autocorrect/Cargo.toml ] && [ -f libwhisper/whisper.cpp/CMakeLists.txt ] \
        || git submodule update --init --recursive
    cmake -G Xcode -B libwhisper/build -S libwhisper
    CARGO_PROFILE_RELEASE_LTO=true \
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 \
    CARGO_PROFILE_RELEASE_STRIP=symbols \
    CARGO_PROFILE_RELEASE_PANIC=abort \
    cargo build -p autocorrect-swift --release --target aarch64-apple-darwin --manifest-path=libautocorrect/Cargo.toml
    cp -f libautocorrect/target/aarch64-apple-darwin/release/libautocorrect_swift.dylib build/
    cp -f /opt/homebrew/opt/libomp/lib/libomp.dylib build/
    for lib in libautocorrect_swift libomp; do
        chmod u+w "build/$lib.dylib"
        install_name_tool -id "@rpath/$lib.dylib" "build/$lib.dylib"
        codesign --force --sign - "build/$lib.dylib"
    done
    # A leftover app from an earlier build must never be installed by mistake.
    rm -rf "$BUILT"
    xcodebuild -scheme OpenSuperWhisper -configuration Release -jobs 8 -quiet \
        -derivedDataPath build -clonedSourcePackagesDirPath SourcePackages \
        -destination 'platform=macOS,arch=arm64' \
        -skipPackagePluginValidation -skipMacroValidation \
        CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= build
}

mkdir -p build
echo "Building (log: $LOG)..."
# Not "build || fail": bash ignores set -e inside a function called that way,
# so a failed early step would go unnoticed.
set +e
(set -e; build) > "$LOG" 2>&1
status=$?
set -e
if [ $status -ne 0 ]; then
    grep -E 'error:' "$LOG" | sort -u | head -20 >&2 || true
    fail "build, see $LOG"
fi
[ -d "$BUILT" ] || fail "build produced no app, see $LOG"

echo "Signing..."
sign() { codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$@" 2>> "$LOG" || fail "signing, see $LOG"; }
for lib in "$BUILT"/Contents/Frameworks/*.dylib; do sign "$lib"; done
sign --entitlements OpenSuperWhisper/OpenSuperWhisper.entitlements "$BUILT"
codesign --verify --deep --strict "$BUILT" || fail "signature check"

rm -rf "$STAGED"
ditto "$BUILT" "$STAGED"
# Otherwise Spotlight lists the build output as a second app.
rm -rf "$BUILT"

if pgrep -x OpenSuperWhisper > /dev/null; then
    echo "Closing the running app..."
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" > /dev/null || true
    for _ in $(seq 30); do pgrep -x OpenSuperWhisper > /dev/null || break; sleep 1; done
    if pgrep -x OpenSuperWhisper > /dev/null; then
        rm -rf "$STAGED"
        fail "the app did not quit; close it and run this again"
    fi
fi

if [ -f "$DATA/recordings.sqlite" ]; then
    echo "Backing up history..."
    sqlite3 -readonly "$DATA/recordings.sqlite" ".backup '$DATA/recordings.backup.sqlite'" \
        || { rm -rf "$STAGED"; open "$INSTALLED"; fail "history backup"; }
fi

rm -rf "$INSTALLED"
mv "$STAGED" "$INSTALLED"
open "$INSTALLED"
echo "Updated and restarted $INSTALLED"
