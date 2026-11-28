#!/bin/bash
# 把构建好的 app 安装到 /Applications，并在目标位置清理 xattr、由内到外重签。
# 必须在目标位置重签：ditto 复制回 /Applications 时 FileProvider 会给嵌套
# appex 盖 FinderInfo，导致 codesign --verify --deep 失败、widget 不被加载。
set -euo pipefail
cd "$(dirname "$0")/.."
SRC=".build/release/NotificationIsland.app"
APP="/Applications/Notification Island.app"
WIDGET_ID="com.local.notification-island.widget"
SIGN_IDENTITY="Notification Island Local Signing"

[ -d "$SRC" ] || { echo "先运行 scripts/build-app.sh"; exit 1; }

pkill -9 -x NotificationIsland 2>/dev/null || true
sleep 1
[ -d "$APP" ] && mv "$APP" "/tmp/NotificationIsland.backup.$(date +%s).app"

ditto "$SRC" "$APP"
xattr -cr "$APP"

APPEX="$APP/Contents/PlugIns/NotificationIslandWidget.appex"
if security find-identity -p codesigning 2>/dev/null | grep -q "$SIGN_IDENTITY"; then
  codesign --force --sign "$SIGN_IDENTITY" --identifier "$WIDGET_ID" \
    --entitlements scripts/widget.entitlements "$APPEX"
  codesign --force --sign "$SIGN_IDENTITY" --identifier com.local.notification-island \
    --entitlements scripts/app.entitlements "$APP"
else
  codesign --force --sign - --identifier "$WIDGET_ID" \
    --entitlements scripts/widget.entitlements "$APPEX"
  codesign --force --sign - --identifier com.local.notification-island \
    --entitlements scripts/app.entitlements "$APP"
fi

codesign --verify --deep --strict "$APP"
echo "Installed and verified: $APP"
open "$APP"
