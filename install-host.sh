#!/usr/bin/env bash
# 安装时迹的 Chrome Native Messaging host 清单。可重复执行（幂等）。
#
# 用法：
#   ./build.sh && ./install-host.sh
#
# 只写本机 Chrome 的 NativeMessagingHosts 目录，不联网、不修改 Chrome 其他设置。
set -euo pipefail
cd "$(dirname "$0")"

HOST_NAME="com.timetrace.timetrace"
# 优先用 /Applications 里的安装副本：它不会在重建时被删掉，Chrome 拉 host 不会撞上空档。
# 安装副本的目录名是中文「时迹.app」（聚焦能按中文搜到），老的 ASCII 名兼容一下。
if [ -x "/Applications/时迹.app/Contents/MacOS/TimeTraceNativeHost" ]; then
  APP_DIR="/Applications/时迹.app"
elif [ -x "/Applications/TimeTrace.app/Contents/MacOS/TimeTraceNativeHost" ]; then
  APP_DIR="/Applications/TimeTrace.app"
else
  APP_DIR="$PWD/TimeTrace.app"
fi
HOST_PATH="$APP_DIR/Contents/MacOS/TimeTraceNativeHost"
MANIFEST_DIR="$HOME/Library/Application Support/Google/Chrome/NativeMessagingHosts"
MANIFEST_PATH="$MANIFEST_DIR/$HOST_NAME.json"
MANIFEST_JSON="$PWD/chrome-extension/manifest.json"
EXTENSION_ID="dfdhmnbnckefaeeiiphdblpenkmignkj"

if [ ! -x "$HOST_PATH" ]; then
  echo "error: 找不到 $HOST_PATH" >&2
  echo "       请先运行 ./build.sh 生成 TimeTrace.app。" >&2
  exit 1
fi

if [ ! -f "$MANIFEST_JSON" ]; then
  echo "error: 找不到扩展清单 $MANIFEST_JSON" >&2
  exit 1
fi

# 从 manifest.key（RSA 公钥 DER base64）推导扩展 ID，防止密钥换了脚本没跟上。
if command -v node >/dev/null 2>&1; then
  DERIVED_ID="$(node -e '
const fs = require("fs");
const crypto = require("crypto");
const manifest = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
if (!manifest.key) process.exit(2);
const der = Buffer.from(manifest.key, "base64");
const hex = crypto.createHash("sha256").update(der).digest("hex").slice(0, 32);
process.stdout.write(hex.split("").map(c => String.fromCharCode(97 + parseInt(c, 16))).join(""));
' "$MANIFEST_JSON")"
  if [ -n "$DERIVED_ID" ] && [ "$DERIVED_ID" != "$EXTENSION_ID" ]; then
    echo "error: manifest.json 的 key 推导出的扩展 ID 是 $DERIVED_ID，" >&2
    echo "       但脚本/代码里固定的是 $EXTENSION_ID。请同步 ChromeIntegration.swift 与 install-host.sh。" >&2
    exit 1
  fi
fi

mkdir -p "$MANIFEST_DIR"
cat > "$MANIFEST_PATH" <<JSON
{
  "name": "$HOST_NAME",
  "description": "时迹 TimeTrace 标签页记录 Native Messaging host",
  "path": "$HOST_PATH",
  "type": "stdio",
  "allowed_origins": [
    "chrome-extension://$EXTENSION_ID/"
  ]
}
JSON
chmod 0644 "$MANIFEST_PATH"

echo "==> Native Messaging host 清单已写入（幂等覆盖）："
echo "    ${MANIFEST_PATH}"
echo "    path = ${HOST_PATH}"
echo "    allowed_origins = chrome-extension://${EXTENSION_ID}/"
echo
echo "下一步（Chrome 需要手动加载一次扩展）："
echo "  1. 打开 Chrome → 地址栏输入 chrome://extensions"
echo "  2. 打开右上角「开发者模式」"
echo "  3. 点「加载已解压的扩展程序」，选择：${PWD}/chrome-extension"
echo "  4. 确认扩展 ID 为 ${EXTENSION_ID}，并启用扩展"
echo "  5. 完全退出 Chrome（Cmd+Q）再打开，让 Native Messaging host 注册生效"
echo "  6. 浏览几个网页，切 3 个标签页；时迹主窗口「网站排行」出现域名即成功"
