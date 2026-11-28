#!/bin/bash
# 发布脚本：构建 App -> 打 DMG -> 生成 appcast.json（更新源）
# 用法：先 bump-version.sh 并写好 CHANGELOG.md，再运行本脚本。
set -euo pipefail
cd "$(dirname "$0")/.."

VER=$(sed -n '1p' VERSION)
BUILD=$(sed -n '2p' VERSION)
echo "打包版本 $VER (build $BUILD)..."

bash scripts/build-xcode.sh >/dev/null
APP=/tmp/ni-derived/Build/Products/Release/NotificationIsland.app
DIST=dist
mkdir -p "$DIST"
rm -f "$DIST/Notch-$VER.dmg"

DMG="$DIST/Notch-$VER.dmg"
hdiutil create -volname "Notch $VER" -srcfolder "$APP" -ov -format UDZO "$DMG"
echo "DMG: $DMG"

# appcast.json 是更新源模板：把 url 换成实际托管地址后放到你的服务器。
cat > "$DIST/appcast.json" <<EOF
{
  "version": "$VER",
  "build": $BUILD,
  "url": "https://example.com/Notch-$VER.dmg",
  "notes": "见 App 内更新日志"
}
EOF
echo "更新源模板: $DIST/appcast.json"
echo "把 DMG 和 appcast.json 托管到可访问的地址，再把 URL 填进 App 设置的「更新源 URL」。"
