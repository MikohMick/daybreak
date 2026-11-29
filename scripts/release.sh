#!/bin/zsh
# Builds a universal Release copy of Daybreak, signed ad-hoc (no personal certificate), and zips it into dist/.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=$(grep -m1 'CFBundleShortVersionString' project.yml | sed -E 's/.*"([^"]+)".*/\1/')
CONFIGURATION=Release SIGN_IDENTITY=- ./scripts/build-app.sh
mkdir -p dist
ZIP="dist/Daybreak-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent build/Build/Products/Release/Daybreak.app "$ZIP"
shasum -a 256 "$ZIP"
echo "Release: $ZIP"
