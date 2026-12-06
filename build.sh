#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="${SCRIPT_DIR}/build/Release"

cd "${SCRIPT_DIR}"

xcodebuild \
  -workspace Phoenix.xcworkspace \
  -scheme Phoenix \
  -configuration Release \
  MARKETING_VERSION="4.0.1-fast-ax" \
  CURRENT_PROJECT_VERSION="4011" \
  GCC_TREAT_WARNINGS_AS_ERRORS=NO \
  ENABLE_HARDENED_RUNTIME=NO \
  CODE_SIGN_IDENTITY="-" \
  CODE_SIGNING_REQUIRED=NO \
  CONFIGURATION_BUILD_DIR="${OUT_DIR}" \
  build

# Re-sign the app and embedded frameworks (Sparkle.framework) with matching ad-hoc signature
codesign --force --deep --sign - "${OUT_DIR}/Phoenix.app"

echo ""
echo "Built: ${OUT_DIR}/Phoenix.app (Version 4.0.1-fast-ax / 4011)"
echo "Note: Launch Phoenix.app directly (ignore Launcher.app — that is just the internal login-item helper)."
