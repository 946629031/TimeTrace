#!/usr/bin/env node
// 假的 Chrome Native Messaging 客户端：不依赖 Chrome，直接把一串标签页事件
// 按 Chrome 规定协议（4 字节 LE 长度 + UTF-8 JSON）灌给 host，用于验收
// “host → Unix socket → 主 App → page_usage”的完整链路。
//
// 用法：
//   node scripts/fake-native-client.mjs \
//     --host "./TimeTrace.app/Contents/MacOS/TimeTraceNativeHost" \
//     --socket "/tmp/timetrace-phase2.sock"
//
// 主 App 需以相同 TIMETRACE_SOCKET_PATH 运行，并且 Chrome 处于前台
// （否则 TabMonitor 按设计不累加标签页时长）。
//
// 可选参数：
//   --bad-origin   用错误 origin 启动 host，验证 origin 校验（host 应退出码 3）
//   --fast         把每步间隔缩短到 0.5 秒（只验证链路，不验证时长）
//   --single       只发一条 tab-activated（用于验证“进入闲置时封口当前标签页”）

"use strict";

import { spawn } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));

function parseArgs(argv) {
  const args = { host: path.join(__dirname, "..", "TimeTrace.app", "Contents", "MacOS", "TimeTraceNativeHost") };
  for (let i = 2; i < argv.length; i += 1) {
    const key = argv[i];
    if (key === "--host") args.host = argv[++i];
    else if (key === "--socket") args.socket = argv[++i];
    else if (key === "--bad-origin") args.badOrigin = true;
    else if (key === "--fast") args.fast = true;
    else if (key === "--single") args.single = true;
    else if (key === "--help" || key === "-h") {
      console.log("用法: node scripts/fake-native-client.mjs [--host host路径] [--socket socket路径] [--bad-origin] [--fast] [--single]");
      process.exit(0);
    } else {
      console.error(`未知参数：${key}`);
      process.exit(2);
    }
  }
  return args;
}

const EXTENSION_ID = "dfdhmnbnckefaeeiiphdblpenkmignkj";
const GOOD_ORIGIN = `chrome-extension://${EXTENSION_ID}/`;
const BAD_ORIGIN = "chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/";

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function domainOf(url) {
  try {
    const host = new URL(url).hostname.toLowerCase().replace(/\.$/, "");
    return host.startsWith("www.") ? host.slice(4) : host;
  } catch (_error) {
    return "";
  }
}

function frame(message) {
  const payload = Buffer.from(JSON.stringify(message), "utf8");
  const header = Buffer.alloc(4);
  header.writeUInt32LE(payload.length, 0);
  return Buffer.concat([header, payload]);
}

function makeEvent(type, tabId, windowId, url, title) {
  return {
    type,
    tabId,
    windowId,
    url,
    title,
    domain: domainOf(url),
    ts: new Date().toISOString(),
  };
}

async function main() {
  const args = parseArgs(process.argv);
  const host = path.resolve(args.host);
  if (!fs.existsSync(host)) {
    console.error(`找不到 host：${host}（先运行 ./build.sh）`);
    process.exit(2);
  }
  const socket = args.socket || process.env.TIMETRACE_SOCKET_PATH || "";
  if (!socket) {
    console.error("缺少 --socket（必须与主 App 的 TIMETRACE_SOCKET_PATH 一致）");
    process.exit(2);
  }

  const origin = args.badOrigin ? BAD_ORIGIN : GOOD_ORIGIN;
  const child = spawn(host, [origin], {
    env: { ...process.env, TIMETRACE_SOCKET_PATH: socket },
    stdio: ["pipe", "pipe", "pipe"],
  });

  let stderr = "";
  child.stderr.on("data", (chunk) => {
    stderr += chunk.toString();
  });
  const exited = new Promise((resolve) => {
    child.on("exit", (code, signal) => resolve({ code, signal }));
  });

  if (args.badOrigin) {
    child.stdin.end();
    const result = await exited;
    console.log(`错误 origin 测试：host 退出码 ${result.code}，stderr=${stderr.trim()}`);
    process.exit(result.code === 3 ? 0 : 1);
  }

  const wait = args.fast ? 500 : null;
  const plan = args.single
    ? [["tab-activated", 201, "https://www.example.com/idle-check", "Idle Check Page"]]
    : [
        ["startup", 101, "https://www.example.com/alpha", "Example Alpha"],
        ["tab-activated", 102, "https://news.ycombinator.com/item?id=1", "Hacker News"],
        ["tab-activated", 103, "https://developer.mozilla.org/zh-CN/docs/Web", "MDN Web Docs"],
      ];
  const gaps = wait === null ? [3000, 2000, 2000] : [wait, wait, wait];

  for (let i = 0; i < plan.length; i += 1) {
    const [type, tabId, url, title] = plan[i];
    const event = makeEvent(type, tabId, 1, url, title);
    child.stdin.write(frame(event));
    console.log(`发送 ${event.type} tab=${event.tabId} domain=${event.domain}`);
    await sleep(gaps[i]);
  }

  // 窗口失焦：主 App 应立即封口当前标签页。--single 时故意不发，让闲置来封口。
  if (!args.single) {
    const blur = makeEvent("window-blur", 103, 1, "https://developer.mozilla.org/zh-CN/docs/Web", "MDN Web Docs");
    child.stdin.write(frame(blur));
    console.log("发送 window-blur");
    await sleep(1000);
  }

  child.stdin.end();
  const result = await exited;
  console.log(`host 退出：code=${result.code} signal=${result.signal}`);
  if (stderr.trim()) console.log(`host stderr：\n${stderr.trim()}`);
  process.exit(result.code === 0 ? 0 : 1);
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
