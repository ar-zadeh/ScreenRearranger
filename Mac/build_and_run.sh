#!/usr/bin/env bash
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_CONFIG="${1:-debug}"   # pass "release" as first arg for release build
BINARY_NAME="ScreenRearrangeMac"
APP_NAME="${BINARY_NAME}.app"
APP_DIR="${SCRIPT_DIR}/${APP_NAME}/Contents"

echo "==> Building (${BUILD_CONFIG})..."
cd "$SCRIPT_DIR"
if [ "$BUILD_CONFIG" = "release" ]; then
    swift build -c release 2>&1
    BINARY_PATH="${SCRIPT_DIR}/.build/release/${BINARY_NAME}"
else
    swift build 2>&1
    BINARY_PATH="${SCRIPT_DIR}/.build/debug/${BINARY_NAME}"
fi

echo "==> Assembling .app bundle..."
mkdir -p "${APP_DIR}/MacOS"
mkdir -p "${APP_DIR}/Resources"

cp "$BINARY_PATH"             "${APP_DIR}/MacOS/${BINARY_NAME}"
cp "${SCRIPT_DIR}/Info.plist" "${APP_DIR}/Info.plist"

echo "==> Launching ${APP_NAME}..."
# Kill any previous instance first
pkill -x "$BINARY_NAME" 2>/dev/null || true
open "${SCRIPT_DIR}/${APP_NAME}"

echo "Done. Look for the display icon in your menu bar."
