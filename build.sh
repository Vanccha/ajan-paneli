#!/bin/zsh
set -e
cd "${0:A:h}"
A=Deckless.app/Contents
mkdir -p $A/MacOS $A/Resources
cp Icon.icns $A/Resources/
swiftc -O -swift-version 5 -target $(uname -m)-apple-macos14.0 main.swift -o $A/MacOS/Deckless
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Deckless</string>
<key>CFBundleIdentifier</key><string>io.github.vanccha.deckless</string>
<key>CFBundleName</key><string>Deckless</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Icon</string>
<key>NSAppleEventsUsageDescription</key><string>Brings the Terminal window of the agent you click to the front.</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - Deckless.app
