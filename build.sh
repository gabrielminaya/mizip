#!/bin/zsh
# Builds, signs and installs MiZip into /Applications.
set -e
cd "$(dirname "$0")"
APP=build/MiZip.app
ID="${SIGN_ID:-A514F3CAAF91740B7C7762FBC849A929D5AA86FA}"
rm -rf build && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
swiftc -swift-version 5 -O -target arm64-apple-macos14.0 Sources/*.swift -o $APP/Contents/MacOS/MiZip
cp vendor/7zz $APP/Contents/MacOS/
cp Info.plist $APP/Contents/
cp AppIcon.icns $APP/Contents/Resources/
cp vendor/License.txt $APP/Contents/Resources/7zip-License.txt
# Stable identity, so folder permissions survive rebuilds.
codesign --force --options runtime --sign "$ID" $APP/Contents/MacOS/7zz
codesign --force --options runtime --sign "$ID" $APP
pkill -x MiZip 2>/dev/null && sleep 1 || true
rm -rf /Applications/MiZip.app && ditto $APP /Applications/MiZip.app
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/MiZip.app
echo "Instalado en /Applications/MiZip.app"
