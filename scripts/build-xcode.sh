#!/bin/bash
# 用正规 Xcode 工程构建（含 WidgetKit extension）。
# 项目由 scripts/gen_xcodeproj.py 生成，源码仍是一份，SwiftPM 测试不受影响。
set -euo pipefail
cd "$(dirname "$0")/.."

# 每次都重新生成工程，确保 VERSION 里的版本号同步进构建设置
python3 scripts/gen_xcodeproj.py

# 同步 Info.plist 版本号（与 VERSION 保持一致）
VER=$(sed -n '1p' VERSION)
BUILD=$(sed -n '2p' VERSION)
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" Info-App.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" Info-App.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VER" Info-Widget.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" Info-Widget.plist

rm -rf /tmp/ni-derived
xcodebuild -project NotificationIsland.xcodeproj \
  -scheme NotificationIsland \
  -configuration Release \
  -derivedDataPath /tmp/ni-derived \
  build

echo "Built /tmp/ni-derived/Build/Products/Release/NotificationIsland.app"
