#!/bin/zsh
# 编译 MicBar 并安装到 /Applications，然后启动。
# 卸载：先在应用里关掉“登录时自动启动”并退出，再把 /Applications/MicBar.app 移到废纸篓。
set -euo pipefail

src=${0:A:h}
app=/Applications/MicBar.app
build=$(mktemp -d)
trap 'rm -rf "$build"' EXIT
new="$build/MicBar.app"

mkdir -p "$new/Contents/MacOS"
swiftc -O "$src"/*.swift -o "$new/Contents/MacOS/MicBar"
cat > "$new/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.qyc.micbar</string>
  <key>CFBundleName</key><string>MicBar</string>
  <key>CFBundleExecutable</key><string>MicBar</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
EOF
codesign --force --sign - "$new"

pkill -x MicBar 2>/dev/null && sleep 1 || true
rm -rf "$app"
mv "$new" "$app"
open "$app"
echo "已安装并启动：$app"
