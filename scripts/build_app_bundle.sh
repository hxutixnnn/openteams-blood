#!/bin/sh
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUNDLE_ID="io.github.hxutixnnn.openteams-blood"
SKIP_BUILD=0
INSTALL=0
INSTALL_DIR="/Applications"
SIGN_IDENTITY="${OPENTEAMS_SIGN_IDENTITY:-}"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --install)
            INSTALL=1
            shift
            ;;
        --install-dir)
            INSTALL_DIR="$2"
            shift 2
            ;;
        --sign-identity)
            SIGN_IDENTITY="$2"
            shift 2
            ;;
        *)
            echo "unknown option: $1" >&2
            exit 2
            ;;
    esac
done

INSTALL_APP="$INSTALL_DIR/OpenTeams Blood.app"

if [ -z "$SIGN_IDENTITY" ] && [ -d "$INSTALL_APP" ]; then
    SIGN_IDENTITY="$(codesign -dv "$INSTALL_APP" 2>&1 | sed -n 's/^Authority=\(Apple Development:.*\)$/\1/p' | head -n 1 || true)"
fi

if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -n 1 || true)"
fi

if [ -z "$SIGN_IDENTITY" ]; then
    SIGN_IDENTITY="-"
fi

if [ "$SKIP_BUILD" -eq 0 ]; then
    (cd "$ROOT" && "$HOME/.blood/bin/blood" build openteams_blood.main -o ./openteams-blood)
fi

codesign --force --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$ROOT/openteams-blood"
codesign --verify --strict "$ROOT/openteams-blood"

APP_DIR="$ROOT/build/OpenTeams Blood.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$ROOT/openteams-blood" "$APP_DIR/Contents/MacOS/openteams-blood"
cp "$ROOT/native/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
chmod 755 "$APP_DIR/Contents/MacOS/openteams-blood"

cat > "$APP_DIR/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>openteams-blood</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>OpenTeams Blood</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>Microsoft Teams</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>msteams</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

codesign --force --sign "$SIGN_IDENTITY" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"
echo "bundle ok: $APP_DIR ($SIGN_IDENTITY)"

if [ "$INSTALL" -eq 1 ]; then
    rm -rf "$INSTALL_APP"
    ditto "$APP_DIR" "$INSTALL_APP"
    codesign --verify --deep --strict "$INSTALL_APP"
    echo "installed ok: $INSTALL_APP ($SIGN_IDENTITY)"
fi
