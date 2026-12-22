#!/bin/zsh
set -e
cd "${0:A:h}"
A=AjanPaneli.app/Contents
mkdir -p $A/MacOS $A/Resources
cp Simge.icns $A/Resources/
swiftc -O -swift-version 5 -target $(uname -m)-apple-macos14.0 main.swift -o $A/MacOS/AjanPaneli
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AjanPaneli</string>
<key>CFBundleIdentifier</key><string>local.ajanpaneli</string>
<key>CFBundleName</key><string>Ajan Paneli</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Simge</string>
<key>NSAppleEventsUsageDescription</key><string>Tıkladığın ajanın terminal penceresini öne getirmek için.</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - AjanPaneli.app
