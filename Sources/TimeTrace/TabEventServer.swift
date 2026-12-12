import Foundation
import Darwin
import TimeTraceCore

/// 主 App 侧的 Unix domain socket 服务器。
///
/// - 只绑定本机文件系统里的 socket（默认在 Application Support），**不监听任何 TCP 端口**。
/// - 协议：一行一个 UTF-8 JSON（`TabEvent`）。Native Messaging host 负责把 Chrome 的
///   长度前缀帧转成这种行协议。
/// - 收到事件后切回主线程交给 `TabMonitor`，与 `MonitorEngine` 保持单线程。
final class TabEventServer {
    private let socketPath: String
    private let onEvent: (TabEvent) -> Void
    private let logger: FileLogger?
    private let acceptQueue = DispatchQueue(label: "com.timetrace.tabs.accept")
    private let clientQueue = DispatchQueue(label: "com.timetrace.tabs.clients", attributes: .concurrent)

    private var listenFD: Int32 = -1
    private var started = false
    private let maxLineBytes = 256 * 1024

    init(socketPath: String, onEvent: @escaping (TabEvent) -> Void, logger: FileLogger?) {
        self.socketPath = socketPath
        self.onEvent = onEvent
        self.logger = logger
    }

    func start() throws {
        guard !started else { return }
        guard socketPath.utf8.count < 104 else {
            throw NSError(domain: "TimeTrace.TabEventServer", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "socket 路径过长：\(socketPath)"])
        }
        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: socketPath).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw posixError("socket") }

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 104) { destination in
                _ = strlcpy(destination, socketPath, 104)
            }
        }

        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            throw posixError("bind")
        }
        chmod(socketPath, S_IRUSR | S_IWUSR)

        guard listen(fd, 8) == 0 else {
            close(fd)
            unlink(socketPath)
            throw posixError("listen")
        }

        listenFD = fd
        started = true
        acceptQueue.async { [weak self] in self?.acceptLoop() }
        logger?.log("标签页 socket 已就绪：\(socketPath)")
    }

    func stop() {
        guard started else { return }
        started = false
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        unlink(socketPath)
        logger?.log("标签页 socket 已关闭")
    }

    deinit {
        stop()
    }

    // MARK: - 内部

    private func acceptLoop() {
        while started, listenFD >= 0 {
            let client = accept(listenFD, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                break
            }
            clientQueue.async { [weak self] in
                self?.readClient(client)
            }
        }
    }

    private func readClient(_ client: Int32) {
        defer { close(client) }
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 16 * 1024)

        while true {
            let count = read(client, &chunk, chunk.count)
            if count <= 0 { break }
            buffer.append(contentsOf: chunk[0..<count])

            while let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                guard !line.isEmpty else { continue }
                deliver(Data(line))
            }
            if buffer.count > maxLineBytes {
                logger?.log("标签页 socket 收到超长行，已丢弃（\(buffer.count) 字节）", tag: "ERROR")
                buffer.removeAll()
            }
        }
    }

    private func deliver(_ data: Data) {
        do {
            let event = try TabEvent.decode(from: data)
            DispatchQueue.main.async { [weak self] in
                self?.onEvent(event)
            }
        } catch {
            logger?.log("标签页事件解码失败：\(error)", tag: "ERROR")
        }
    }

    private func posixError(_ operation: String) -> NSError {
        NSError(domain: "TimeTrace.TabEventServer", code: Int(errno),
                userInfo: [NSLocalizedDescriptionKey: "\(operation) 失败：\(String(cString: strerror(errno)))"])
    }
}
