#!/usr/bin/env bash
# Build an unsigned arm64e Release IPA for AltStore/TrollStore/Sideloadly.
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${CONFIG:-Release}"
DERIVED="$PWD/build/DerivedData"
APP_PATH="$DERIVED/Build/Products/${CONFIG}-iphoneos/Facet.app"
mkdir -p build
if command -v xcodegen >/dev/null 2>&1; then
  xcodegen generate --spec project.yml
fi

xcodebuild \
  -project Facet.xcodeproj \
  -scheme Facet \
  -configuration "$CONFIG" \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  CODE_SIGNING_ALLOWED=NO \
  build

if [ ! -d "$APP_PATH" ]; then
  echo "error: $APP_PATH not found" >&2
  exit 1
fi
if [ ! -f Vendor/XPF/libxpf.dylib ]; then
  echo "error: Vendor/XPF/libxpf.dylib is missing" >&2
  exit 1
fi
mkdir -p "$APP_PATH/Frameworks"
ditto Vendor/XPF/libxpf.dylib "$APP_PATH/Frameworks/libxpf.dylib"
chmod 0755 "$APP_PATH/Frameworks/libxpf.dylib"
# Keep the nested parser ad-hoc signed; the outer IPA remains unsigned for the
# user's preferred sideloading/signing flow.
if command -v ldid >/dev/null 2>&1; then
  ldid -S "$APP_PATH/Frameworks/libxpf.dylib"
fi

VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_PATH/Info.plist")
IPA_OUT="$PWD/build/Facet-${VERSION}.ipa"
IPA_LATEST="$PWD/build/Facet.ipa"
STAGE=$(mktemp -d -t facet-ipa)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/Payload"
ditto "$APP_PATH" "$STAGE/Payload/Facet.app"
# Do not ship local panic/chain logs accidentally left in resource folders.
find "$STAGE/Payload" -type f \( -name '*.ips' -o -name 'chain-*.log' -o -name 'Terminus.log' \) -delete
rm -f "$IPA_OUT" "$IPA_LATEST"
( cd "$STAGE" && zip -qry "$IPA_OUT" Payload )
( cd "$PWD/build" && ln -s "Facet-${VERSION}.ipa" Facet.ipa )

echo "==> wrote $IPA_OUT ($(du -h "$IPA_OUT" | cut -f1))"
echo "==> latest $IPA_LATEST -> Facet-${VERSION}.ipa"
