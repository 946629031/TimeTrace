#!/usr/bin/env bash
# 把项目里的构建产物安装到 /Applications，让「时迹」出现在启动台、聚焦（Cmd+Space）与应用程序列表里。
# 幂等，可重复执行。通常由 ./build.sh 自动调用；也可以单独跑：
#   ./install-app.sh
#
# 安装后的 bundle 目录名用中文「时迹.app」：聚焦/启动台按文件名就能命中中文搜索，
# 内部可执行文件仍叫 TimeTrace，bundle id 不变，数据目录不迁移。
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="TimeTrace"
BUNDLE_NAME="时迹"
SRC="$PWD/$APP_NAME.app"
DEST="/Applications/$BUNDLE_NAME.app"
LEGACY_DEST="/Applications/$APP_NAME.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

if [ ! -x "$SRC/Contents/MacOS/$APP_NAME" ]; then
  echo "error: 找不到 $SRC，请先运行 ./build.sh" >&2
  exit 1
fi

RUNNING_PID="$(pgrep -x "$APP_NAME" 2>/dev/null | head -1 || true)"
if [ -n "$RUNNING_PID" ] && [ -d "$DEST" ]; then
  echo "note: 时迹正在运行（pid=${RUNNING_PID}），安装副本替换后需要重新打开才会生效"
fi

echo "==> 安装到 $DEST"
# 先同级临时目录再整体换位，避免换到一半留下半个 bundle。
TMP_DEST="/Applications/.$BUNDLE_NAME.app.installing"
rm -rf "$TMP_DEST"
ditto "$SRC" "$TMP_DEST"
xattr -dr com.apple.quarantine "$TMP_DEST" 2>/dev/null || true
rm -rf "$DEST"
mv "$TMP_DEST" "$DEST"

# 让 LaunchServices 立刻认到新副本（启动台/聚焦/「打开方式」列表）。
if [ -x "$LSREGISTER" ]; then
  "$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
  # 项目里的构建产物保留给自测脚本用，但从应用列表里注销，避免出现两个同名「时迹」。
  "$LSREGISTER" -u "$SRC" >/dev/null 2>&1 || true
fi

# 0.3.0 时代装过 ASCII 名字的副本，清掉，不然启动台里会出现两个「时迹」。
if [ -d "$LEGACY_DEST" ]; then
  echo "==> 清理旧副本：$LEGACY_DEST"
  [ -x "$LSREGISTER" ] && "$LSREGISTER" -u "$LEGACY_DEST" >/dev/null 2>&1 || true
  rm -rf "$LEGACY_DEST"
fi

echo "==> 完成：$DEST"
echo "    启动台里是「时迹」，聚焦输入「时迹」或「TimeTrace」都能找到。"
echo "    项目内的 $SRC 仍保留（自测脚本用），重建时不会出现在应用列表里。"
