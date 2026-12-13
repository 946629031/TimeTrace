#!/usr/bin/env bash
# 构建 TimeTrace.app。用法：./build.sh  （或 make）
set -euo pipefail
cd "$(dirname "$0")"

CONFIG="${CONFIG:-release}"
APP_NAME="TimeTrace"
BUNDLE_ID="com.timetrace.TimeTrace"
APP_DIR="$PWD/$APP_NAME.app"
VERSION="0.8.4"

export MACOSX_DEPLOYMENT_TARGET=14.0

echo "==> swift build -c $CONFIG"
# CLT-only 环境里 SwiftPM 的 sandbox-exec 可能拿不到权限，显式关掉（不影响编译产物）。
swift build -c "$CONFIG" --disable-sandbox --product "$APP_NAME"
swift build -c "$CONFIG" --disable-sandbox --product "TimeTraceNativeHost"

BIN_DIR="$(swift build -c "$CONFIG" --disable-sandbox --show-bin-path)"
BIN="$BIN_DIR/$APP_NAME"
HOST_BIN="$BIN_DIR/TimeTraceNativeHost"
if [ ! -x "$BIN" ]; then
  echo "error: 找不到可执行文件 $BIN" >&2
  exit 1
fi
if [ ! -x "$HOST_BIN" ]; then
  echo "error: 找不到 Native Messaging host $HOST_BIN" >&2
  exit 1
fi

# 图标产物已提交；万一被删掉或换了机器没带过来，就地重新画一份。
if [ ! -f "Resources/AppIcon.icns" ]; then
  echo "==> 缺少 Resources/AppIcon.icns，按 scripts/make-app-icon.swift 重新生成"
  ./scripts/make-icon.sh
fi

echo "==> 组装 $APP_NAME.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN" "$APP_DIR/Contents/MacOS/$APP_NAME"
cp "$HOST_BIN" "$APP_DIR/Contents/MacOS/TimeTraceNativeHost"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>时迹</string>
    <key>CFBundleDisplayName</key>
    <string>时迹 TimeTrace</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticTermination</key>
    <false/>
    <key>NSSupportsSuddenTermination</key>
    <false/>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2026 TimeTrace. 本地数据，不上传。</string>
</dict>
</plist>
PLIST

# 没有 CFBundleIconFile 时系统只能显示空白占位图标（启动台/聚焦/程序坞都是）。
if [ -f "Resources/AppIcon.icns" ]; then
  cp "Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP_DIR/Contents/Info.plist" >/dev/null
else
  echo "warning: 缺 Resources/AppIcon.icns，图标会显示成空白占位" >&2
fi

# 聚焦/启动台/程序坞读的是本地化后的显示名。没有 .lproj 时 Spotlight 会退回文件名
# 「TimeTrace」，中文搜「时迹」搜不到，所以补一份 zh_CN 的 InfoPlist.strings。
mkdir -p "$APP_DIR/Contents/Resources/zh_CN.lproj"
cat > "$APP_DIR/Contents/Resources/zh_CN.lproj/InfoPlist.strings" <<'STRINGS'
"CFBundleName" = "时迹";
"CFBundleDisplayName" = "时迹";
STRINGS

# Ad-hoc 签名：本机构建、本机运行，足够；也便于 TCC/通知等系统服务识别。
if command -v codesign >/dev/null 2>&1; then
  codesign --force --identifier "$BUNDLE_ID" --sign - "$APP_DIR" >/dev/null 2>&1 \
    && echo "==> ad-hoc codesign 完成" \
    || echo "warning: ad-hoc codesign 失败（不影响本机运行）" >&2
fi

echo "==> 构建产物：$APP_DIR"

# 默认同步一份到 /Applications，这样启动台/聚焦能直接找到「时迹」。
# 只想要构建产物（例如打 CI、跑自测）时用 INSTALL_APP=0 ./build.sh。
if [ "${INSTALL_APP:-1}" != "0" ]; then
  ./install-app.sh
else
  echo "==> 跳过安装（INSTALL_APP=0）"
fi

echo "    无签名/下载来源被 Gatekeeper 拦时：xattr -dr com.apple.quarantine \"$APP_DIR\""
