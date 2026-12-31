#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
CONFIG="${1:-release}"
UNIVERSAL="${2:-native}"

echo "==> Building Kacha (${CONFIG})..."
cd "${PROJECT_DIR}"

BIN_PATH=""
if [[ "${CONFIG}" == "release" && "${UNIVERSAL}" == "universal" ]]; then
    if swift build -c release --arch arm64 --arch x86_64; then
        CANDIDATE="${PROJECT_DIR}/.build/apple/Products/Release/Kacha"
        if [[ -f "${CANDIDATE}" ]]; then
            BIN_PATH="${CANDIDATE}"
            echo "==> Built Universal Binary (arm64 + x86_64)"
        fi
    else
        echo "==> Universal build unavailable, falling back to native architecture..."
    fi
fi

if [[ -z "${BIN_PATH}" ]]; then
    swift build -c "${CONFIG}"
    BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path)/Kacha"
fi

APP_DIR="${PROJECT_DIR}/build/Kacha.app"

rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS"
mkdir -p "${APP_DIR}/Contents/Resources"

cp "${BIN_PATH}" "${APP_DIR}/Contents/MacOS/Kacha"
chmod +x "${APP_DIR}/Contents/MacOS/Kacha"
strip -x "${APP_DIR}/Contents/MacOS/Kacha" 2>/dev/null || true

if [[ -f "${PROJECT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${PROJECT_DIR}/Resources/AppIcon.icns" "${APP_DIR}/Contents/Resources/AppIcon.icns"
fi

cat > "${APP_DIR}/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>Kacha</string>
    <key>CFBundleExecutable</key>
    <string>Kacha</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.hayden.kacha</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Kacha</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Kacha 需要屏幕录制权限以捕捉高清屏幕画面与窗口区域。</string>
</dict>
</plist>
PLIST

touch "${APP_DIR}"
codesign --force --deep --sign - --identifier "com.hayden.kacha" "${APP_DIR}"
codesign --verify --deep --strict "${APP_DIR}"
echo "==> Packaged & verified: ${APP_DIR}"
