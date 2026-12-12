#!/usr/bin/env bash
# 重新生成 app 图标: Resources/AppIcon.icns
#
# 只有在改了 scripts/make-app-icon.swift 的设计时才需要手动跑; 产物已提交,
# 平时 ./build.sh 直接复制它. build.sh 发现 icns 缺失时也会自动调本脚本。
set -euo pipefail
cd "$(dirname "$0")/.."

ICONSET="$(mktemp -d)/AppIcon.iconset"
trap 'rm -rf "$(dirname "$ICONSET")"' EXIT

# 必须用系统 swift: build.sh 用的 PATH shim 会把 --disable-sandbox 插到
# 脚本名和参数之间, 这里会被当成输出目录. 画图不写 build 目录, 不需要那个开关.
SWIFT_BIN="${SWIFT_BIN:-/usr/bin/swift}"
"$SWIFT_BIN" scripts/make-app-icon.swift "$ICONSET"
iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns

echo "==> 完成: Resources/AppIcon.icns"
ls -la Resources/AppIcon.icns
sips -g pixelWidth -g pixelHeight Resources/AppIcon.icns 2>/dev/null | tail -2
