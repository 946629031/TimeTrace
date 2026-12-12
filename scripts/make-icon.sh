#!/usr/bin/env bash
# 重新生成 app 图标: Resources/AppIcon.icns
#
# 只有在换了图标设计时才需要手动跑; 产物已提交, 平时 ./build.sh 直接复制它.
# build.sh 发现 icns 缺失时也会自动调本脚本。
#
# 来源优先: 有 Resources/AppIcon-source.png 就用它 (位图方案), 否则回落到
# scripts/make-app-icon.swift 的矢量绘制。
set -euo pipefail
cd "$(dirname "$0")/.."

ICONSET="$(mktemp -d)/AppIcon.iconset"
trap 'rm -rf "$(dirname "$ICONSET")"' EXIT

# 必须用系统 swift: build.sh 用的 PATH shim 会把 --disable-sandbox 插到
# 脚本名和参数之间, 这里会被当成输出目录. 画图不写 build 目录, 不需要那个开关.
SWIFT_BIN="${SWIFT_BIN:-/usr/bin/swift}"

if [ -f "Resources/AppIcon-source.png" ]; then
  echo "==> 图标来源: Resources/AppIcon-source.png"
  "$SWIFT_BIN" scripts/make-icon-photo.swift "$ICONSET"
else
  echo "==> 图标来源: scripts/make-app-icon.swift (矢量绘制)"
  "$SWIFT_BIN" scripts/make-app-icon.swift "$ICONSET"
fi

iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns

echo "==> 完成: Resources/AppIcon.icns"
ls -la Resources/AppIcon.icns
sips -g pixelWidth -g pixelHeight Resources/AppIcon.icns 2>/dev/null | tail -2
