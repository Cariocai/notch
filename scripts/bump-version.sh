#!/bin/bash
# 用法：bump-version.sh [版本号] [build号]
# 不传参数时：build 号 +1，版本号不变。
set -euo pipefail
cd "$(dirname "$0")/.."

CUR_VER=$(sed -n '1p' VERSION)
CUR_BUILD=$(sed -n '2p' VERSION)
NEW_VER=${1:-$CUR_VER}
NEW_BUILD=${2:-$((CUR_BUILD + 1))}

printf '%s\n%s\n' "$NEW_VER" "$NEW_BUILD" > VERSION
echo "版本: $CUR_VER ($CUR_BUILD) -> $NEW_VER ($NEW_BUILD)"
echo "记得在 CHANGELOG.md 添加 $NEW_VER 的改动记录，然后运行 scripts/build-xcode.sh"
