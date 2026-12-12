import Foundation

// MARK: - Native Messaging 协议
//
// Chrome 规定：每条消息 = 4 字节 little-endian 无符号长度 + UTF-8 JSON（或任意字节），
// 不使用换行分隔。单条消息上限：
// - Chrome → host：64 MB
// - host → Chrome：1 MB
// 这里集中实现长度编解码与边界校验，主 App、host、自测共用，避免三处各写一遍。

public enum NativeMessagingError: Error, CustomStringConvertible, Equatable {
    case headerTooShort(Int)
    case invalidLength(UInt32)
    case payloadTooLarge(Int)
    case truncatedPayload(expected: Int, actual: Int)

    public var description: String {
        switch self {
        case .headerTooShort(let count):
            return "消息长度头不足 4 字节（实际 \(count)）"
        case .invalidLength(let length):
            return "非法消息长度 \(length)（0 或超出协议限制）"
        case .payloadTooLarge(let bytes):
            return "消息体过大：\(bytes) 字节"
        case .truncatedPayload(let expected, let actual):
            return "消息体截断：期望 \(expected) 字节，实际 \(actual) 字节"
        }
    }
}

public enum NativeMessaging {
    /// Chrome → host 单条上限。
    public static let maxChromeToHostBytes = 64 * 1024 * 1024
    /// host → Chrome 单条上限。
    public static let maxHostToChromeBytes = 1 * 1024 * 1024

    /// 4 字节 little-endian 长度头。
    public static func lengthHeader(_ length: Int) -> Data {
        var value = UInt32(truncatingIfNeeded: max(0, length)).littleEndian
        return Data(bytes: &value, count: 4)
    }

    /// 解析 4 字节长度头并校验范围。`maxBytes` 默认按 Chrome → host 的 64 MB。
    public static func parseLength(_ header: Data,
                                   maxBytes: Int = maxChromeToHostBytes) throws -> Int {
        guard header.count == 4 else {
            throw NativeMessagingError.headerTooShort(header.count)
        }
        let bytes = [UInt8](header)
        let length = UInt32(bytes[0])
            | (UInt32(bytes[1]) << 8)
            | (UInt32(bytes[2]) << 16)
            | (UInt32(bytes[3]) << 24)
        guard length > 0 else {
            throw NativeMessagingError.invalidLength(length)
        }
        guard Int(length) <= maxBytes else {
            throw NativeMessagingError.invalidLength(length)
        }
        return Int(length)
    }

    /// 组装一帧（长度头 + payload），并校验方向对应的上限。
    public static func encode(_ payload: Data,
                              maxBytes: Int = maxHostToChromeBytes) throws -> Data {
        guard !payload.isEmpty else {
            throw NativeMessagingError.invalidLength(0)
        }
        guard payload.count <= maxBytes else {
            throw NativeMessagingError.payloadTooLarge(payload.count)
        }
        var frame = lengthHeader(payload.count)
        frame.append(payload)
        return frame
    }

    /// 从已读入的帧数据中取出 payload（测试/内存场景用）。
    public static func payload(fromFrame frame: Data,
                               maxBytes: Int = maxChromeToHostBytes) throws -> Data {
        guard frame.count >= 4 else {
            throw NativeMessagingError.headerTooShort(frame.count)
        }
        let length = try parseLength(frame.prefix(4), maxBytes: maxBytes)
        let body = frame.dropFirst(4)
        guard body.count >= length else {
            throw NativeMessagingError.truncatedPayload(expected: length, actual: body.count)
        }
        return Data(body.prefix(length))
    }
}
