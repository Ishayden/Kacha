#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
VERSION="1.0.0"

# 1. 构建 Release 版 Kacha.app
"${SCRIPT_DIR}/build_app.sh" release

APP_DIR="${PROJECT_DIR}/build/Kacha.app"
DMG_PATH="${PROJECT_DIR}/build/Kacha-${VERSION}.dmg"
ZIP_PATH="${PROJECT_DIR}/build/Kacha-${VERSION}.zip"
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/kacha_dmg_stage.XXXXXX")"

cleanup() {
    rm -rf "${STAGE_DIR}"
}
trap cleanup EXIT

echo "==> Staging DMG contents..."
cp -R "${APP_DIR}" "${STAGE_DIR}/Kacha.app"
ln -s /Applications "${STAGE_DIR}/Applications"

if [[ -f "${PROJECT_DIR}/Resources/AppIcon.icns" ]]; then
    cp "${PROJECT_DIR}/Resources/AppIcon.icns" "${STAGE_DIR}/.VolumeIcon.icns"
    if command -v SetFile >/dev/null 2>&1; then
        SetFile -c icnC "${STAGE_DIR}/.VolumeIcon.icns" || true
        SetFile -a C "${STAGE_DIR}" || true
    fi
fi

rm -f "${DMG_PATH}" "${ZIP_PATH}"

echo "==> Creating compressed DMG installer..."
hdiutil create \
    -volname "Kacha" \
    -srcfolder "${STAGE_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"

echo "==> Creating signed-preserving ZIP archive..."
ditto -c -k --sequesterRsrc --keepParent "${APP_DIR}" "${ZIP_PATH}"

echo ""
echo "==> Release artifacts ready:"
ls -lh "${DMG_PATH}" "${ZIP_PATH}"
file "${APP_DIR}/Contents/MacOS/Kacha"
