#!/bin/zsh
# Builds everything and installs "Xbox + Mac.app" (into /Applications, or $APP_DIR).
# Needs macOS 26 or later on Apple Silicon and the Command Line Tools (xcode-select --install).
set -e
cd "${0:A:h}"
APP="${APP_DIR:-/Applications}/Xbox + Mac.app"
CONF="$HOME/.config/xbox-mac/config.sh"

clang -O2 -o ddc ddc.c -framework IOKit -framework CoreFoundation
swiftc -O -parse-as-library app.swift -o XboxMac
swiftc -O xbl.swift -o xbl

[[ -e "$APP" ]] && mv "$APP" ~/.Trash/"Xbox + Mac $(date +%s).app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
mv XboxMac "$APP/Contents/MacOS/"
cp ddc xbl monitor.sh "$APP/Contents/Resources/"
cp icon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Xbox + Mac</string>
<key>CFBundleIdentifier</key><string>io.github.emanueletech.xbox-mac</string>
<key>CFBundleExecutable</key><string>XboxMac</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSLocalNetworkUsageDescription</key><string>Used to see whether the Xbox is on and to turn it on.</string>
</dict></plist>
PLIST
codesign --force --deep -s - "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"

if [[ ! -f "$CONF" ]]; then
  mkdir -p "${CONF:h}" && cp config.example.sh "$CONF"
  echo "Created $CONF: set XBOX_ID and XBL_CLIENT_ID there to turn the Xbox on and off from the app."
fi
echo "Installed $APP"
