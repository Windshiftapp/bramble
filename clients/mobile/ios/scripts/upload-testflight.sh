#!/bin/bash
set -euo pipefail

# Archive and upload the Bramble fork's iOS app to TestFlight, using the Windshift
# Apple Developer team (3QGSY282S5) and its App Store Connect API key. Adapted from
# windshift-core/ios/WindshiftiOS/scripts/upload-testflight.sh.
#
#   scripts/upload-testflight.sh --archive-and-upload [BUILD_NUMBER]
#   scripts/upload-testflight.sh /path/to/Bramble.xcarchive
#
# --archive-and-upload rebuilds the web bundle, the native FFI libraries and the
# Capacitor sync first, so the archive is always current.
#
# The API key comes from the environment, or from clients/mobile/ios/.env:
#   ASC_KEY_PATH / AUTH_KEY_PATH   path to the .p8 (relative paths resolve from ios/)
#   ASC_KEY_ID                     key id
#   ASC_ISSUER_ID                  issuer id
# Without a key, signing falls back to a signed-in Xcode account, but automatic
# build numbering needs the key (set BUILD_NUMBER to override).

usage() {
    echo "Usage: $0 /path/to/Bramble.xcarchive | --archive-and-upload [BUILD_NUMBER]" >&2
    exit 2
}

build_number=
archive=
build=false
if [[ $# -ge 1 && $# -le 2 && "$1" == --archive-and-upload ]]; then
    build=true
    build_number="${2:-}"
    if [[ -n "$build_number" && ! "$build_number" =~ ^[1-9][0-9]*$ ]]; then
        usage
    fi
elif [[ $# -eq 1 && "$1" == *.xcarchive && -f "$1/Info.plist" ]]; then
    archive="$1"
else
    usage
fi

ios_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
repo_dir="$(cd "$ios_dir/../../.." && pwd)"
project="$ios_dir/App/App.xcodeproj"
bundle_id="site.realigned.windshift.bramble"

# The Rust core builds with rustup's pinned toolchain (rust-toolchain.toml), not a
# Homebrew rustc. Put ~/.cargo/bin first so cargo/rustup/wasm-pack resolve there.
if [[ -d "$HOME/.cargo/bin" ]]; then
    export PATH="$HOME/.cargo/bin:$PATH"
fi

if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    selected_xcode="$(xcode-select -p 2>/dev/null || true)"
    default_xcode="/Applications/Xcode.app/Contents/Developer"
    if [[ ! -x "$selected_xcode/usr/bin/xcodebuild" && -x "$default_xcode/usr/bin/xcodebuild" ]]; then
        export DEVELOPER_DIR="$default_xcode"
    fi
fi

key_dir="$PWD"
if [[ -z "${ASC_KEY_PATH:-}${AUTH_KEY_PATH:-}${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}" && -f "$ios_dir/.env" ]]; then
    key_dir="$ios_dir"
    source "$key_dir/.env"
fi
key_path="${ASC_KEY_PATH:-${AUTH_KEY_PATH:-}}"
options=(-allowProvisioningUpdates)
if [[ -n "$key_path${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}" ]]; then
    if [[ -n "$key_path" && "$key_path" != /* ]]; then
        key_path="$key_dir/$key_path"
    fi
    if [[ ! -f "$key_path" || ! -r "$key_path" || -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" ]]; then
        echo "Set ASC_KEY_PATH to a readable .p8 file and set ASC_KEY_ID and ASC_ISSUER_ID." >&2
        exit 2
    fi
    options+=(
        -authenticationKeyPath "$key_path"
        -authenticationKeyID "$ASC_KEY_ID"
        -authenticationKeyIssuerID "$ASC_ISSUER_ID"
    )
fi

release_dir="$ios_dir/App/output"
if $build && [[ -z "$build_number" ]]; then
    if [[ -z "$key_path" ]]; then
        echo "Automatic build numbering requires an App Store Connect API key. Set BUILD_NUMBER to override." >&2
        exit 2
    fi
    build_number="$(python3 "$ios_dir/scripts/next-build-number.py" \
        --key-path "$key_path" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" \
        --bundle-id "$bundle_id" --release-dir "$release_dir")"
fi

mkdir -p "$release_dir"
run_dir="$(mktemp -d "$release_dir/run.XXXXXX")"
if $build; then
    echo "Building the web bundle, native FFI libs and Capacitor sync"
    (cd "$repo_dir" && pnpm core:build && pnpm ffi:build:ios)
    (cd "$repo_dir/clients/mobile" && npx cap sync ios)

    archive="$run_dir/Bramble.xcarchive"
    echo "Creating Release archive for build $build_number: $archive"
    xcodebuild archive \
        -project "$project" \
        -scheme App \
        -configuration Release \
        -destination 'generic/platform=iOS' \
        -archivePath "$archive" \
        CURRENT_PROJECT_VERSION="$build_number" \
        "${options[@]}"
fi

echo "Uploading $archive to App Store Connect. Export output: $run_dir/export"
xcodebuild -exportArchive \
    -archivePath "$archive" \
    -exportOptionsPlist "$ios_dir/Config/TestFlightExportOptions.plist" \
    -exportPath "$run_dir/export" \
    "${options[@]}"
