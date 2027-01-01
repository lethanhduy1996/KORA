//
//  KoraLog.swift
//  KORA
//
//  Nhật ký chẩn đoán: giữ trong bộ nhớ (600 dòng gần nhất) và ghi thêm ra
//  Documents/KORA/kora-diagnostic.log để xuất ra tệp khi cần gửi hỗ trợ.
//  Không bao giờ ghi mật khẩu, p12 hay nội dung chứng chỉ.
//

import Foundation

final class KoraLog: @unchecked Sendable {
    static let shared = KoraLog()

    private let queue = DispatchQueue(label: "kora.diagnostics.log", qos: .utility)
    private let stamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private var buffer: [String] = []
    private let capacity = 600
    private let maxFileSize = 1_000_000
    private let fileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("KORA", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("kora-diagnostic.log")
    }

    static func info(_ tag: String, _ message: String) { shared.write("INFO", tag, message) }
    static func warn(_ tag: String, _ message: String) { shared.write("WARN", tag, message) }
    static func error(_ tag: String, _ message: String) { shared.write("ERR ", tag, message) }

    private func write(_ level: String, _ tag: String, _ message: String) {
        guard KoraSettings.diagnosticsEnabled else { return }
        queue.async { [weak self] in
            guard let self else { return }
            let line = "\(self.stamp.string(from: Date())) [\(level)] \(tag) · \(message)"
            self.buffer.append(line)
            if self.buffer.count > self.capacity {
                self.buffer.removeFirst(self.buffer.count - self.capacity)
            }
            self.appendFile(line)
        }
    }

    private func appendFile(_ line: String) {
        guard let data = (line + "\n").data(using: .utf8) else { return }
        let manager = FileManager.default

        if let attributes = try? manager.attributesOfItem(atPath: fileURL.path),
           let size = (attributes[.size] as? NSNumber)?.intValue,
           size > maxFileSize {
            try? manager.removeItem(at: fileURL)
            buffer.removeAll(keepingCapacity: true)
        }

        if manager.fileExists(atPath: fileURL.path),
           let handle = try? FileHandle(forWritingTo: fileURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func snapshot() -> [String] {
        queue.sync { buffer }
    }

    func clear() {
        queue.sync {
            buffer.removeAll(keepingCapacity: true)
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    /// Xuất toàn bộ nhật ký ra một tệp .txt trong Documents để chia sẻ.
    func export() throws -> URL {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "-"
        let build = info["CFBundleVersion"] as? String ?? "-"

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"

        var text = """
        KORA · nhật ký chẩn đoán
        phiên bản: \(version) (\(build))
        xuất lúc: \(stamp.string(from: Date()))
        thiết bị: \(UIDeviceInfo.summary)

        """

        let lines = snapshot()
        text += lines.isEmpty ? "(chưa có dòng nào)" : lines.joined(separator: "\n")
        text += "\n"

        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("KORA-diagnostics-\(formatter.string(from: Date())).txt")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

/// Thông tin máy tối thiểu, không chứa định danh cá nhân.
enum UIDeviceInfo {
    static var summary: String {
        let info = ProcessInfo.processInfo
        return "iOS \(info.operatingSystemVersionString) · \(machine)"
    }

    private static var machine: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        return mirror.children.reduce(into: "") { result, element in
            guard let value = element.value as? Int8, value != 0 else { return }
            result.append(Character(UnicodeScalar(UInt8(bitPattern: value))))
        }
    }
}
