import Foundation

struct KoraToolError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum KoraFileRules {
    static let blocked = ["signed", "unsigned", "archives", "certificates", "inbox", "kora files"]
    static func name(_ raw: String) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("."), value.utf8.count <= 240,
              !value.contains("/"), !value.contains("\\"), !value.contains(":"),
              value.rangeOfCharacter(from: .controlCharacters) == nil,
              !blocked.contains(value.lowercased()) else { throw KoraToolError("Tên trống, quá dài, chứa ký tự không hợp lệ hoặc được KORA sử dụng.") }
        return value
    }

    static func destination(_ directory: URL, _ proposed: String) throws -> URL {
        let result = directory.appendingPathComponent(try name(proposed))
        guard !FileManager.default.fileExists(atPath: result.path),
              (try? FileManager.default.destinationOfSymbolicLink(atPath: result.path)) == nil
        else { throw KoraToolError("Đã có mục \(result.lastPathComponent). Hãy chọn tên khác.") }
        return result
    }

    static func renamed(_ file: URL, prefix: String, suffix: String, index: Int?, keep: Bool) -> String {
        let ext = file.hasDirectoryPath ? "" : file.pathExtension
        let stem = ext.isEmpty ? file.lastPathComponent : file.deletingPathExtension().lastPathComponent
        let serial = index.map { String(format: "%03d", $0) } ?? ""
        return prefix + (keep ? stem : "") + serial + suffix + (ext.isEmpty ? "" : "." + ext)
    }

    static func check(_ url: URL, root: URL) throws {
        let real = url.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let base = root.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        guard real.starts(with: base), real.count > base.count,
              !blocked.dropLast().contains(real[base.count].lowercased()),
              !real[base.count].hasPrefix("."),
              !(real.count == base.count + 1 && real.last?.lowercased() == "kora files"),
              try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
        else { throw KoraToolError("Không thể thao tác trên liên kết hoặc thư mục do KORA quản lý.") }
    }

    static func apply(_ plans: [(URL, String)], to directory: URL, root: URL, copy: Bool) throws {
        let fm = FileManager.default
        var names = Set<String>()
        let base = root.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        let here = directory.standardizedFileURL.resolvingSymlinksInPath().pathComponents
        guard here.starts(with: base), here == base || (!blocked.dropLast().contains(here[base.count].lowercased()) && !here[base.count].hasPrefix(".")) else {
            throw KoraToolError("Thư mục đích không hợp lệ.")
        }
        var pairs = [(URL,URL)]()
        for (file, value) in plans {
            try check(file, root: root)
            let original = file.standardizedFileURL.resolvingSymlinksInPath().pathComponents
            if !copy && original.dropLast().elementsEqual(here) && file.lastPathComponent == value { continue }
            let next = try destination(directory, value)
            guard !here.starts(with: original), names.insert(next.lastPathComponent.lowercased()).inserted else {
                throw KoraToolError("Trùng tên hoặc thư mục đích nằm trong mục đã chọn.")
            }
            pairs.append((file, next))
        }
        var moved = [(URL, URL)]()
        do {
            for (file, next) in pairs {
                if copy {
                    try fm.copyItem(at: file, to: next)
                } else {
                    try fm.moveItem(at: file, to: next)
                    moved.append((file, next))
                }
            }
        } catch {
            // Never delete a source or a partial copy after an I/O error.
            var failed = 0
            for (file, next) in moved.reversed() {
                do { try fm.moveItem(at: next, to: file) } catch { failed += 1 }
            }
            if failed > 0 { throw KoraToolError("Còn \(failed) mục ở đích. Hãy kiểm tra cả hai thư mục.") }
            if copy { throw KoraToolError("Sao chép chưa xong. Các mục đã sao chép vẫn còn ở đích. " + error.localizedDescription) }
            throw error
        }
    }

    static func plist(_ data: Data, as format: PropertyListSerialization.PropertyListFormat) throws -> Data {
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return try PropertyListSerialization.data(fromPropertyList: object, format: format, options: 0)
    }

    static func exportName(_ template: String, name: String, version: String, bundle: String, stamp: Int) -> String {
        let values = ["{ten}": name, "{ban}": version, "{id}": bundle, "{gio}": String(stamp)]
        var text = template.isEmpty ? "{ten}_{ban}_{gio}" : String(template.prefix(220))
        for key in values.keys.sorted() { text = text.replacingOccurrences(of: key, with: String((values[key] ?? "").prefix(180))) }
        text = text.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters)).joined(separator: "-")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasSuffix(".ipa") { text.removeLast(4) }
        var result = ""
        for char in text {
            if result.utf8.count + String(char).utf8.count > 200 { break }
            result.append(char)
        }
        return ((try? self.name(result)) ?? "KORA_\(stamp)") + ".ipa"
    }
}
