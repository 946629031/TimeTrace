// 时迹 TimeTrace — Chrome 标签页上报 service worker（Manifest V3）。
//
// 只上报：当前活动标签页的 tabId / windowId / url / title / domain / 时间。
// 不读取页面正文、表单、截图、history/cookies/webRequest，不联网。
//
// 可靠性要点：
// - service worker 会被 Chrome 挂起：当前状态写 chrome.storage.session，唤醒后补发。
// - Native Messaging 断线（时迹重启/Chrome 回收）自动重连，指数退避。
// - 固定扩展 ID（manifest.key），host 的 allowed_origins 才能匹配。

type ReportType = "tab-activated" | "tab-updated" | "window-focus" | "window-blur" | "startup";

interface TabState {
  tabId: number;
  windowId: number;
  url: string;
  title: string;
  domain: string;
}

interface TabReport extends TabState {
  type: ReportType;
  ts: string;
}

const HOST_NAME = "com.timetrace.timetrace";
const STATE_KEY = "timetrace.lastTab.v1";
const FOCUS_KEY = "timetrace.windowFocused.v1";
const MIN_RETRY_MS = 1_000;
const MAX_RETRY_MS = 30_000;

const sessionArea: ChromeStorageArea = chrome.storage.session ?? chrome.storage.local;

let port: ChromePort | null = null;
let reconnectTimer: ReturnType<typeof setTimeout> | null = null;
let retryDelay = MIN_RETRY_MS;
let pendingReport: TabReport | null = null;
let lastTab: TabState | null = null;
let lastReportKey = "";
let windowFocused = true;
let focusedWindowId: number = chrome.windows.WINDOW_ID_NONE;
let initialized = false;

// MARK: - Native Messaging 连接

function ensurePort(): boolean {
  if (port) return true;
  try {
    const connected = chrome.runtime.connectNative(HOST_NAME);
    port = connected;
    retryDelay = MIN_RETRY_MS;
    connected.onMessage.addListener(() => {
      // host 当前不回消息；保留监听避免 port 因未消费消息而异常。
    });
    connected.onDisconnect.addListener(() => {
      if (port === connected) port = null;
      // 读掉 lastError，避免 Chrome 在控制台反复报未检查错误。
      void chrome.runtime.lastError;
      scheduleReconnect();
    });
    return true;
  } catch (_error) {
    port = null;
    scheduleReconnect();
    return false;
  }
}

function scheduleReconnect(): void {
  if (reconnectTimer !== null) return;
  const delay = retryDelay;
  retryDelay = Math.min(MAX_RETRY_MS, retryDelay * 2);
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    if (ensurePort()) flushPending();
  }, delay);
}

function flushPending(): void {
  if (!pendingReport) return;
  if (!ensurePort() || !port) return;
  const report = pendingReport;
  try {
    port.postMessage(report);
    pendingReport = null;
  } catch (_error) {
    port = null;
    scheduleReconnect();
  }
}

function stateKey(state: TabState): string {
  return `${state.tabId}|${state.windowId}|${state.url}|${state.title}`;
}

function sendReport(report: TabReport, force: boolean): void {
  const key = `${report.tabId}|${report.windowId}|${report.url}|${report.title}`;
  if (!force && report.type !== "startup" && key === lastReportKey) {
    return;
  }
  lastReportKey = key;
  pendingReport = report;
  flushPending();
}

// MARK: - 状态与持久化

function stateFromTab(tab: ChromeTab): TabState | null {
  if (tab.id === undefined || tab.id < 0) return null;
  const url = tab.url ?? tab.pendingUrl ?? "";
  let domain = "";
  try {
    const parsed = new URL(url);
    if (parsed.protocol === "http:" || parsed.protocol === "https:") {
      domain = parsed.hostname.toLowerCase().replace(/\.$/, "");
      if (domain.startsWith("www.")) domain = domain.slice(4);
    }
  } catch (_error) {
    domain = "";
  }
  return {
    tabId: tab.id,
    windowId: tab.windowId,
    url,
    title: tab.title ?? "",
    domain,
  };
}

async function persist(): Promise<void> {
  try {
    const items: Record<string, unknown> = { [FOCUS_KEY]: windowFocused };
    if (lastTab) items[STATE_KEY] = lastTab;
    await sessionArea.set(items);
  } catch (_error) {
    // 存储失败不影响上报；下次事件会重新写入。
  }
}

async function restore(): Promise<void> {
  try {
    const stored = await sessionArea.get([STATE_KEY, FOCUS_KEY]);
    const tab = stored[STATE_KEY] as TabState | undefined;
    if (tab && typeof tab.tabId === "number" && typeof tab.url === "string") {
      lastTab = tab;
      lastReportKey = stateKey(tab);
    }
    if (typeof stored[FOCUS_KEY] === "boolean") {
      windowFocused = stored[FOCUS_KEY] as boolean;
    }
  } catch (_error) {
    // 没有历史状态时按“无标签页”启动。
  }
}

// MARK: - 上报

function updateAndSend(tab: ChromeTab, type: ReportType, force: boolean): void {
  const state = stateFromTab(tab);
  if (!state) return;
  lastTab = state;
  windowFocused = true;
  focusedWindowId = tab.windowId;
  void persist();
  sendReport({ ...state, type, ts: new Date().toISOString() }, force);
}

function reportBlur(): void {
  windowFocused = false;
  focusedWindowId = chrome.windows.WINDOW_ID_NONE;
  void persist();
  const base: TabState = lastTab ?? { tabId: -1, windowId: -1, url: "", title: "", domain: "" };
  sendReport({ ...base, type: "window-blur", ts: new Date().toISOString() }, true);
}

async function queryActive(windowId?: number): Promise<ChromeTab | null> {
  try {
    const query: Record<string, unknown> = { active: true };
    if (windowId !== undefined && windowId !== chrome.windows.WINDOW_ID_NONE) {
      query.windowId = windowId;
    } else {
      query.lastFocusedWindow = true;
    }
    const tabs = await chrome.tabs.query(query);
    return tabs.length > 0 ? tabs[0] : null;
  } catch (_error) {
    return null;
  }
}

async function reportActive(type: ReportType): Promise<void> {
  const tab = await queryActive();
  if (tab) updateAndSend(tab, type, false);
}

// MARK: - 事件监听

chrome.tabs.onActivated.addListener((info) => {
  windowFocused = true;
  focusedWindowId = info.windowId;
  void (async () => {
    const tab = await queryActive(info.windowId);
    if (tab) updateAndSend(tab, "tab-activated", true);
  })();
});

chrome.tabs.onUpdated.addListener((_tabId, changeInfo, tab) => {
  if (!tab.active) return;
  if (!changeInfo.url && !changeInfo.title && changeInfo.status !== "complete") return;
  if (focusedWindowId !== chrome.windows.WINDOW_ID_NONE && tab.windowId !== focusedWindowId) return;
  updateAndSend(tab, "tab-updated", false);
});

chrome.windows.onFocusChanged.addListener((windowId) => {
  if (windowId === chrome.windows.WINDOW_ID_NONE) {
    reportBlur();
    return;
  }
  windowFocused = true;
  focusedWindowId = windowId;
  void (async () => {
    const tab = await queryActive(windowId);
    if (tab) updateAndSend(tab, "window-focus", true);
    else void persist();
  })();
});

// MARK: - 启动 / 唤醒

async function initialize(): Promise<void> {
  if (initialized) return;
  initialized = true;
  await restore();
  ensurePort();

  const tab = await queryActive();
  if (tab) {
    // 唤醒后主动补发一次，即使内容没变（host 可能刚重连）。
    updateAndSend(tab, "startup", true);
  } else if (lastTab) {
    sendReport({ ...lastTab, type: "startup", ts: new Date().toISOString() }, true);
  }
}

chrome.runtime.onStartup.addListener(() => {
  void initialize();
});
chrome.runtime.onInstalled.addListener(() => {
  void initialize();
});

void initialize();
