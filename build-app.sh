#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="PlanBar"
INSTALL_DIR="$HOME/Applications"
APP_BUNDLE="$INSTALL_DIR/$APP_NAME.app"

SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"
if [ ! -d "$SDK_PATH" ]; then
  SDK_PATH="$(xcrun --show-sdk-path)"
fi

echo "[1/5] Building $APP_NAME (Swift 6 Release, macOS 14+, SDK: $(basename "$SDK_PATH"))..."
cd "$PROJECT_DIR"
SDKROOT="$SDK_PATH" swift build -c release --sdk "$SDK_PATH"

BIN_DIR="$(SDKROOT="$SDK_PATH" swift build -c release --sdk "$SDK_PATH" --show-bin-path)"
EXECUTABLE="$BIN_DIR/$APP_NAME"
MCP_EXECUTABLE="$BIN_DIR/planbar-mcp"

echo "[2/5] Generating crisp native macOS app icon..."
ICONSET_DIR="/tmp/PlanBar.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift -e '
import AppKit
let sizes = [16, 32, 64, 128, 256, 512, 1024]
let outDir = URL(fileURLWithPath: "/tmp/PlanBar.iconset")
for s in sizes {
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    let inset = CGFloat(s) * 0.08
    let card = rect.insetBy(dx: inset, dy: inset)
    let radius = card.width * 0.225
    let path = NSBezierPath(roundedRect: card, xRadius: radius, yRadius: radius)

    // Clean warm charcoal-glass Apple squircle
    let grad = NSGradient(
        starting: NSColor(calibratedRed: 0.16, green: 0.16, blue: 0.18, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.09, green: 0.09, blue: 0.10, alpha: 1.0)
    )
    grad?.draw(in: path, angle: -90)
    NSColor.white.withAlphaComponent(0.16).setStroke()
    path.lineWidth = max(1.0, CGFloat(s) * 0.015)
    path.stroke()

    // Crisp concentric focus ring + accent arc
    let center = NSPoint(x: CGFloat(s)/2, y: CGFloat(s)/2)
    let ringR = card.width * 0.27
    let track = NSBezierPath()
    track.appendArc(withCenter: center, radius: ringR, startAngle: 0, endAngle: 360)
    NSColor.white.withAlphaComponent(0.22).setStroke()
    track.lineWidth = max(1.5, CGFloat(s) * 0.065)
    track.stroke()

    let arc = NSBezierPath()
    arc.appendArc(withCenter: center, radius: ringR, startAngle: 90, endAngle: -140, clockwise: true)
    NSColor.systemBlue.setStroke()
    arc.lineWidth = max(1.5, CGFloat(s) * 0.065)
    arc.lineCapStyle = .round
    arc.stroke()

    // Inner dot
    let dotR = card.width * 0.06
    let dot = NSBezierPath(ovalIn: NSRect(x: center.x - dotR, y: center.y - dotR, width: dotR*2, height: dotR*2))
    NSColor.white.withAlphaComponent(0.92).setFill()
    dot.fill()

    img.unlockFocus()
    if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
        let map: [(Int, String)] = [
            (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
            (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
            (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
            (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
            (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png")
        ]
        for (sz, name) in map where sz == s {
            try? png.write(to: outDir.appendingPathComponent(name))
        }
    }
}
' >/dev/null 2>&1 || true

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
if [ -f "$ICONSET_DIR/icon_512x512.png" ]; then
  iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns" || true
fi
rm -rf "$ICONSET_DIR"

echo "[3/5] Packaging clean $APP_BUNDLE (GUI + embedded planbar-mcp, zero personal plans)..."
cp -f "$EXECUTABLE" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp -f "$MCP_EXECUTABLE" "$APP_BUNDLE/Contents/MacOS/planbar-mcp"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/planbar-mcp"

# Install convenient CLI / MCP symlink into ~/.local/bin
mkdir -p "$HOME/.local/bin"
ln -sf "$APP_BUNDLE/Contents/MacOS/planbar-mcp" "$HOME/.local/bin/planbar-mcp"

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>zh_CN</string>
  <key>CFBundleExecutable</key>
  <string>PlanBar</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>app.planbar.desktop</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>PlanBar</string>
  <key>CFBundleDisplayName</key>
  <string>PlanBar</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

echo "[4/5] Signing ad-hoc..."
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "[5/5] Creating PlanBar.dmg..."
DIST_DIR="$PROJECT_DIR/dist"
STAGE_DIR="$PROJECT_DIR/.dmg-stage"
DMG_PATH="$DIST_DIR/PlanBar.dmg"
rm -rf "$STAGE_DIR" "$DMG_PATH"
mkdir -p "$DIST_DIR" "$STAGE_DIR"
cp -R "$APP_BUNDLE" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"
cat > "$STAGE_DIR/首次打开说明.txt" <<'TXT'
PlanBar 安装说明（macOS 14+ Apple Silicon）
==========================================
1. 将 PlanBar.app 拖入右侧 Applications（应用程序）文件夹。
2. 由于未购买 $99/年 Apple 开发者公证，首次打开如提示「无法验证开发者」或「已损坏」：
   在「终端」运行一次下面这行命令即可正常打开：

   xattr -cr /Applications/PlanBar.app

3. 如需让 Claude Code / Cursor / Codex 等 Agent 通过 MCP 自动导入学习计划，
   在 PlanBar 左上角菜单点击「复制 Agent MCP 配置」即可。
TXT

hdiutil create -volname "PlanBar" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
rm -rf "$STAGE_DIR"

echo "Built successfully:"
echo "  App: $APP_BUNDLE"
echo "  DMG: $DMG_PATH"
