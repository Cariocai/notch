#!/bin/bash
# 用 Xcode 正规构建产物安装。相比手工 swiftc 打包，Xcode 生成完整 Info.plist
# 元数据（DTSDKName 等）并用 lsregister -R -trusted 注册 appex，
# 这是 widget 能被系统组件库发现的关键。
set -euo pipefail
cd "$(dirname "$0")/.."

SRC="/tmp/ni-derived/Build/Products/Release/NotificationIsland.app"
APP="/Applications/Notch.app"
SIGN_IDENTITY="Notification Island Local Signing"

if [ ! -d "$SRC" ]; then
  echo "找不到 Xcode 构建产物，先运行 scripts/build-xcode.sh"
  exit 1
fi

pkill -9 -x NotificationIsland 2>/dev/null || true
sleep 1
[ -d "$APP" ] && mv "$APP" "/tmp/NotificationIsland.backup.$(date +%s).app"

# 复制到目标位置。ditto 保留 bundle 结构和代码签名。
ditto "$SRC" "$APP"
# FileProvider 会给嵌套 appex 盖 FinderInfo xattr，导致 codesign --verify --deep 失败。
xattr -cr "$APP"

# 在目标位置由内到外重签。构建期去掉了 entitlements 以绕开自签证书 + App Group
# 触发的 provisioning profile 检查；完整 entitlements 在重签阶段注入：
#   - widget: app-sandbox + application-groups（沙盒，读共享容器）
#   - app:    application-groups（非沙盒，保住 AX 权限，写共享容器）
APPEX="$APP/Contents/PlugIns/NotificationIslandWidget.appex"
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none \
  --entitlements scripts/widget.entitlements "$APPEX"
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none \
  --entitlements scripts/app.entitlements "$APP"

codesign --verify --deep --strict "$APP"

# 关键：用 lsregister -trusted 注册 app 及其 PlugIns，系统据此发现 widget。
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREG" -f -R -trusted "$APP"
pluginkit -a "$APPEX" 2>/dev/null || true

echo "Installed + registered: $APP"
open "$APP"
