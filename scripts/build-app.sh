#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# 部分终端环境里 SwiftPM 无法 apply 自己的沙盒，显式关闭以保证脚本可重复执行。
swift build -c release --disable-sandbox

# 工作区目录由 FileProvider 托管，FinderInfo xattr 会反复恢复导致 codesign 报
# "detritus not allowed"。在干净的临时目录里打包签名，再整体复制回目标位置。
STAGE="${TMPDIR:-/tmp}/notification-island-stage-$$"
trap 'rm -rf "$STAGE"' EXIT
STAGED_APP="$STAGE/NotificationIsland.app"
mkdir -p "$STAGED_APP/Contents/MacOS"
cp .build/release/NotificationIsland "$STAGED_APP/Contents/MacOS/NotificationIsland"
cat > "$STAGED_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>NotificationIsland</string>
  <key>CFBundleIdentifier</key><string>com.local.notification-island</string>
  <key>CFBundleName</key><string>Notification Island</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>CFBundleURLTypes</key>
  <array>
    <dict>
      <key>CFBundleURLName</key><string>com.local.notification-island</string>
      <key>CFBundleURLSchemes</key>
      <array><string>notificationisland</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

# Widget 扩展：swiftc 直接编译 WidgetKit 二进制，手工包成 .appex 塞进 PlugIns。
WIDGET_ID="com.local.notification-island.widget"
APPEX="$STAGED_APP/Contents/PlugIns/NotificationIslandWidget.appex"
mkdir -p "$APPEX/Contents/MacOS"
echo "Compiling widget extension..."
xcrun swiftc -parse-as-library -target arm64-apple-macosx14.0 -O \
  Sources/NotificationIslandWidget/NotificationIslandWidget.swift \
  -o "$APPEX/Contents/MacOS/NotificationIslandWidget"
cat > "$APPEX/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>NotificationIslandWidget</string>
  <key>CFBundleIdentifier</key><string>$WIDGET_ID</string>
  <key>CFBundleName</key><string>NotificationIslandWidget</string>
  <key>CFBundleDisplayName</key><string>Notification Island</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSExtension</key>
  <dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
  </dict>
</dict>
</plist>
PLIST

# 用本地自签身份签名：TCC 的辅助功能授权按证书锚定，重建后不会失效。
# 没有证书的环境降级为 ad-hoc，保证脚本在任何机器上都能跑。
xattr -cr "$STAGED_APP"
SIGN_IDENTITY="Notification Island Local Signing"
if security find-identity -p codesigning 2>/dev/null | grep -q "$SIGN_IDENTITY"; then
  # 先签嵌套的扩展，再签外层 app（由内到外）。
  # WidgetKit 要求扩展沙盒化；不带 app-sandbox entitlement 会被系统直接忽略（widget 库里找不到）。
  codesign --force --sign "$SIGN_IDENTITY" --identifier "$WIDGET_ID" \
    --entitlements scripts/widget.entitlements "$APPEX"
  # 主 App 只声明 application-groups，不声明 app-sandbox：保持非沙盒以保留 AX 读取能力，
  # 同时拿到 App Group 共享容器的访问权（实测验证中）。
  codesign --force --sign "$SIGN_IDENTITY" --identifier com.local.notification-island \
    --entitlements scripts/app.entitlements "$STAGED_APP"
  echo "Signed with $SIGN_IDENTITY"
else
  codesign --force --sign - --identifier "$WIDGET_ID" \
    --entitlements scripts/widget.entitlements "$APPEX"
  codesign --force --sign - --identifier com.local.notification-island \
    --entitlements scripts/app.entitlements "$STAGED_APP"
  echo "Signing identity not found; signed ad-hoc (TCC grant will reset on rebuild)"
fi

APP=".build/release/NotificationIsland.app"
rm -rf "$APP"
ditto "$STAGED_APP" "$APP"
echo "Built $APP (with widget extension)"

# 可选：安装到 /Applications 后，FileProvider 会给嵌入的 appex 重新盖上
# FinderInfo xattr，导致 codesign --verify --deep 失败、widget 被系统拒绝加载。
# 用 install-app.sh 完成复制 + 清理 + 由内到外重签。
