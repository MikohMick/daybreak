#!/bin/zsh
# Builds Daybreak.app and signs it with this Mac's Apple Development certificate (if there is one), so macOS
# keeps its Automation and Accessibility permissions between builds. Falls back to ad-hoc signing.
set -euo pipefail
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
# Release builds are universal (Apple Silicon and Intel).
DESTINATION=()
[ "${CONFIGURATION:-Debug}" = "Release" ] && DESTINATION=(-destination "generic/platform=macOS")
xcodebuild -scheme Daybreak -configuration "${CONFIGURATION:-Debug}" -derivedDataPath build "${DESTINATION[@]}" \
  CODE_SIGNING_ALLOWED=NO build | grep -E "error:|warning: |BUILD (SUCCEEDED|FAILED)" | sort -u || true
APP="build/Build/Products/${CONFIGURATION:-Debug}/Daybreak.app"
[ -d "$APP" ] || { echo "Build failed"; exit 1; }
# SIGN_IDENTITY=- forces ad-hoc signing (release builds: a development certificate's signature carries the
# developer's Apple ID email).
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | grep -m1 "Apple Development" | awk '{print $2}' || true)}"
[ "$IDENTITY" = "-" ] && IDENTITY=""
# iCloud keeps re-adding Finder attributes inside Desktop/Documents, which makes codesign refuse the app, so sign
# a clean copy in a temporary folder and copy it back.
STAGE="$(mktemp -d)/Daybreak.app"
ditto --norsrc --noextattr "$APP" "$STAGE"
codesign --force --deep --sign "${IDENTITY:--}" "$STAGE"
rm -rf "$APP"
ditto --norsrc --noextattr "$STAGE" "$APP"
rm -rf "$(dirname "$STAGE")"
echo "Built $APP (signed: ${IDENTITY:+Apple Development certificate}${IDENTITY:-ad-hoc})"
