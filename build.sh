#!/bin/bash
set -e
cd "$(dirname "$0")"

echo "Compiling webcam_capture..."
swiftc -O -o webcam_capture webcam_capture.swift \
    -framework AVFoundation \
    -framework CoreImage \
    -framework CoreMedia \
    -framework ImageIO

# Create a minimal app bundle so macOS shows camera permission dialog
APP_DIR="WebcamCapture.app/Contents"
mkdir -p "$APP_DIR/MacOS"

# Symlink the binary into the bundle
ln -sf "$(pwd)/webcam_capture" "$APP_DIR/MacOS/webcam_capture"

# Write Info.plist with camera usage description
cat > "$APP_DIR/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>com.claude.webcam-capture</string>
    <key>CFBundleName</key>
    <string>WebcamCapture</string>
    <key>CFBundleExecutable</key>
    <string>webcam_capture</string>
    <key>CFBundleVersion</key>
    <string>1.0</string>
    <key>NSCameraUsageDescription</key>
    <string>Claude Code needs camera access to capture photos from the webcam.</string>
</dict>
</plist>
PLIST

echo "Done: $(pwd)/webcam_capture"
echo "App bundle: $(pwd)/WebcamCapture.app"
