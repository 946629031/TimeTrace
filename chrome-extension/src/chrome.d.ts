// 最小化的 chrome API 类型声明。
// 本工程不引入 @types/chrome，避免额外依赖；只声明实际用到的接口。

interface ChromeEvent<T extends (...args: never[]) => void> {
  addListener(callback: T): void;
  removeListener(callback: T): void;
}

interface ChromeTab {
  id?: number;
  windowId: number;
  active: boolean;
  url?: string;
  pendingUrl?: string;
  title?: string;
}

interface ChromeTabChangeInfo {
  status?: string;
  url?: string;
  title?: string;
}

interface ChromeTabActivatedInfo {
  tabId: number;
  windowId: number;
}

interface ChromePort {
  postMessage(message: unknown): void;
  disconnect(): void;
  onMessage: ChromeEvent<(message: unknown) => void>;
  onDisconnect: ChromeEvent<() => void>;
}

interface ChromeStorageArea {
  get(keys?: string | string[] | Record<string, unknown> | null): Promise<Record<string, unknown>>;
  set(items: Record<string, unknown>): Promise<void>;
}

interface ChromeApi {
  tabs: {
    query(queryInfo: Record<string, unknown>): Promise<ChromeTab[]>;
    onActivated: ChromeEvent<(info: ChromeTabActivatedInfo) => void>;
    onUpdated: ChromeEvent<(tabId: number, changeInfo: ChromeTabChangeInfo, tab: ChromeTab) => void>;
  };
  windows: {
    WINDOW_ID_NONE: number;
    onFocusChanged: ChromeEvent<(windowId: number) => void>;
  };
  runtime: {
    connectNative(name: string): ChromePort;
    onStartup: ChromeEvent<() => void>;
    onInstalled: ChromeEvent<() => void>;
    lastError?: { message?: string };
  };
  storage: {
    session?: ChromeStorageArea;
    local: ChromeStorageArea;
  };
}

declare const chrome: ChromeApi;
