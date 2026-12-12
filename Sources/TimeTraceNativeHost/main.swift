import Foundation
import Darwin
import TimeTraceCore

// Chrome Native Messaging host。
//
// 职责很窄：
// 1. 校验 Chrome 传入的扩展 origin（官方要求；不匹配立即退出）。
// 2. 从 stdin 按 Chrome 协议（4 字节 LE 长度 + JSON）读取标签页事件。
// 3. 通过本机 Unix domain socket 转发给时迹主 App。
//
// 不联网、不写 stdout（stdout 是 Chrome 协议通道）、不读取页面内容。
// 主 App 没运行时静默丢弃并限频告警，等下次事件重连。

signal(SIGPIPE, SIG_IGN)

private let errorPrefix = "[timetrace-native-host] "

@inline(__always)
private func logError(_ message: String) {
    FileHandle.standardError.write(Data((errorPrefix + message + "\n").utf8))
}

private func readExactly(_ fd: Int32, _ count: Int) -> Data? {
    var data = Data(capacity: count)
    var remaining = count
    while remaining > 0 {
        var buffer = [UInt8](repeating: 0, count: min(remaining, 64 * 1024))
        let readCount = read(fd, &buffer, buffer.count)
        if readCount == 0 { return nil }
        if readCount < 0 {
            if errno == EINTR { continue }
            return nil
        }
        data.append(contentsOf: buffer[0..<readCount])
        remaining -= readCount
    }
    return data
}

/// 与主 App 的 Unix socket 连接。断线后下一条消息自动重连。
final class LocalRelay {
    private let path: String
    private var fd: Int32 = -1
    private var failureCount = 0

    init(path: String) {
        self.path = path
    }

    deinit {
        closeConnection()
    }

    func send(_ payload: Data) {
        var line = payload
        line.append(0x0A)
        guard ensureConnected() else {
            failureCount += 1
            if failureCount == 1 || failureCount % 100 == 0 {
                logError("时迹主 App 未运行或 socket 不可用（已丢弃 \(failureCount) 条事件）")
            }
            return
        }
        if !writeAll(line) {
            closeConnection()
            // 主 App 可能刚重启：重连一次再试，失败就丢弃。
            if ensureConnected(), writeAll(line) {
                failureCount = 0
                return
            }
            failureCount += 1
            logError("转发标签页事件失败（已丢弃 \(failureCount) 条）")
        } else {
            failureCount = 0
        }
    }

    private func ensureConnected() -> Bool {
        if fd >= 0 { return true }
        let socketFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard socketFD >= 0 else { return false }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        guard path.utf8.count < 104 else {
            close(socketFD)
            return false
        }
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 104) { destination in
                _ = strlcpy(destination, path, 104)
            }
        }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                connect(socketFD, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else {
            close(socketFD)
            return false
        }
        fd = socketFD
        return true
    }

    private func writeAll(_ data: Data) -> Bool {
        guard fd >= 0 else { return false }
        var offset = 0
        return data.withUnsafeBytes { raw -> Bool in
            guard let base = raw.baseAddress else { return true }
            while offset < data.count {
                let written = write(fd, base.advanced(by: offset), data.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    return false
                }
                if written == 0 { return false }
                offset += written
            }
            return true
        }
    }

    private func closeConnection() {
        if fd >= 0 {
            close(fd)
            fd = -1
        }
    }
}

// MARK: - main

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    logError("缺少扩展 origin 参数，退出")
    exit(2)
}
guard ChromeIntegration.isAllowedOrigin(arguments[1]) else {
    logError("扩展 origin 不匹配：\(arguments[1])，退出")
    exit(3)
}

let relay = LocalRelay(path: ChromeIntegration.socketPath())
let decoder = JSONDecoder()
let encoder = JSONEncoder()

while true {
    guard let header = readExactly(STDIN_FILENO, 4) else { break }   // stdin 关闭 → Chrome 断开
    let length: Int
    do {
        length = try NativeMessaging.parseLength(header, maxBytes: NativeMessaging.maxChromeToHostBytes)
    } catch {
        logError("非法消息长度：\(error)")
        exit(4)
    }
    guard let body = readExactly(STDIN_FILENO, length) else {
        logError("消息体截断，退出")
        exit(5)
    }
    do {
        let event = try TabEvent.decode(from: body, decoder: decoder)
        let canonical = try encoder.encode(event)
        relay.send(canonical)
    } catch {
        // 单条坏消息不拖垮整条连接；记 stderr 后继续。
        logError("标签页事件无效，已跳过：\(error)")
    }
}
