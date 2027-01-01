import Foundation
import ZIPFoundation

enum KoraPack {
    static func create(_ items: [URL], target: URL, root: URL, compress: Bool) throws {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("zip")
        defer { try? fm.removeItem(at: temp) }
        guard !items.isEmpty else { throw KoraToolError("Chưa chọn tệp.") }
        let folder = target.deletingLastPathComponent()
        let prefix = folder.standardizedFileURL.pathComponents
        var paths = [String]()
        func collect(_ item: URL) throws {
            try Task.checkCancellation()
            try KoraFileRules.check(item, root: root)
            let parts = item.standardizedFileURL.pathComponents
            let relative = parts.dropFirst(prefix.count).joined(separator: "/")
            guard parts.starts(with: prefix), !relative.isEmpty, relative.utf8.count <= 1024,
                  !relative.contains("\\"), parts.count <= prefix.count + 64, paths.count < 50000 else {
                throw KoraToolError("Đường dẫn không hợp lệ hoặc vượt giới hạn 50.000 mục.")
            }
            let flags = try item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            guard flags.isDirectory == true || flags.isRegularFile == true else { throw KoraToolError("Kiểu tệp không được hỗ trợ.") }
            paths.append(relative)
            if flags.isDirectory == true {
                for child in try fm.contentsOfDirectory(at: item, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
                    try collect(child)
                }
            }
        }
        for item in items { try collect(item) }
        do {
            let zip = try ZIPFoundation.Archive(url: temp, accessMode: .create)
            for path in paths {
                try Task.checkCancellation()
                try zip.addEntry(with: path, relativeTo: folder, compressionMethod: compress ? .deflate : .none)
            }
        }
        try Task.checkCancellation()
        try fm.moveItem(at: temp, to: target)
    }
}
