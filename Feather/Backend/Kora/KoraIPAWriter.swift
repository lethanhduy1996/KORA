import Foundation
import Minizip
import ZIPFoundation

struct KoraInstallMetadata {
    let identifier: String
    let title: String
    let build: String
    let executable: String
    init(info: Data) throws {
        guard let values = try PropertyListSerialization.propertyList(from: info, options: [], format: nil) as? [String: Any],
              let id = values["CFBundleIdentifier"] as? String, !id.isEmpty,
              let exe = values["CFBundleExecutable"] as? String, !exe.isEmpty, !exe.contains("/"), !exe.hasPrefix("."),
              let number = (values["CFBundleVersion"] as? String) ?? (values["CFBundleVersion"] as? NSNumber)?.stringValue,
              !number.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw KoraToolError("Info.plist thiếu Bundle ID, số build hoặc tên tệp thực thi.")
        }
        identifier = id
        executable = exe
        build = number
        let name = (values["CFBundleDisplayName"] as? String) ?? (values["CFBundleName"] as? String) ?? id
        title = name.isEmpty ? id : name
    }
}

// Keep the compression settings in KORA. Include POSIX type and permissions,
// UTF-8 names and a ZIP64 size when required. No extraction outside staging.
enum KoraIPAWriter {
    private struct Item {
        let url: URL
        let path: String
        let length: Int64
        let mode: UInt32
        let link: Data?
    }

    static func write(app: URL, to output: URL, level: Int32, install: Bool,
                      progress: (Double) -> Void) throws -> KoraInstallMetadata {
        let fm = FileManager.default
        let root = app.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let base = "Payload/" + app.lastPathComponent + "/"
        let infoFile = app.appendingPathComponent("Info.plist")
        let original = try Data(contentsOf: infoFile)
        let metadata = try KoraInstallMetadata(info: original)
        let executable = base + metadata.executable
        var items = [Item]()
        var principals = Set([executable])
        var total: Int64 = 0
        func collect(_ dir: URL, _ path: String, _ depth: Int) throws {
            guard depth < 100 else { throw KoraToolError("Cấu trúc thư mục IPA quá sâu.") }
            if depth > 0, ["framework","appex","app","xpc","bundle"].contains(dir.pathExtension.lowercased()),
               let data = try? Data(contentsOf: dir.appendingPathComponent("Info.plist")),
               let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String:Any],
               let name = dict["CFBundleExecutable"] as? String, !name.contains("/") {
                principals.insert(path + name)
            }
            let list = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            for url in list {
                try Task.checkCancellation()
                let relative = path + url.lastPathComponent
                guard relative.utf8.count < 65535, !relative.contains("\\") else { throw KoraToolError("Tên tệp trong IPA không hợp lệ.") }
                let attrs = try fm.attributesOfItem(atPath: url.path)
                switch attrs[.type] as? FileAttributeType {
                case .typeDirectory:
                    items.append(Item(url: url, path: relative + "/", length: 0, mode: 0o040755, link: nil))
                    try collect(url, relative + "/", depth + 1)
                case .typeRegular:
                    guard let length = (attrs[.size] as? NSNumber)?.int64Value else { throw KoraToolError("Không đọc được kích thước \(relative).") }
                    let perms = (attrs[.posixPermissions] as? NSNumber)?.uint32Value ?? 0o644
                    let runnable = principals.contains(relative) || url.pathExtension.lowercased() == "dylib" || (perms & 0o111) != 0
                    let mode: UInt32 = runnable ? 0o100755 : 0o100644
                    items.append(Item(url: url, path: relative, length: length, mode: mode, link: nil))
                    total += length
                case .typeSymbolicLink:
                    let target = try fm.destinationOfSymbolicLink(atPath: url.path)
                    guard !target.hasPrefix("/"), url.resolvingSymlinksInPath().standardizedFileURL.pathComponents.starts(with: root),
                          fm.fileExists(atPath: url.path) else { throw KoraToolError("Liên kết trong ứng dụng bị hỏng hoặc trỏ ra ngoài gói.") }
                    let data = Data(target.utf8)
                    items.append(Item(url: url, path: relative, length: Int64(data.count), mode: 0o120777, link: data))
                    total += Int64(data.count)
                default: throw KoraToolError("Không đóng gói được \(relative).")
                }
            }
        }
        try collect(app, base, 0)
        guard items.contains(where: { $0.path == executable && $0.length > 0 && $0.mode == 0o100755 }) else {
            throw KoraToolError("Không tìm thấy tệp thực thi hợp lệ của ứng dụng.")
        }
        let profile = "embedded.mobileprovision"
        let seal = "_CodeSignature/CodeResources"
        let important = ["Info.plist", profile, seal]
        var snapshot = [String:Data]()
        for name in important {
            let file = app.appendingPathComponent(name)
            if fm.fileExists(atPath: file.path) {
                guard let entry = items.first(where: { $0.path == base + name }), entry.link == nil, entry.length < 128 * 1024 * 1024 else {
                    throw KoraToolError("Tệp \(name) không hợp lệ.")
                }
                snapshot[name] = try Data(contentsOf: file, options: .mappedIfSafe)
            }
        }
        guard snapshot["Info.plist"] == original else { throw KoraToolError("Info.plist đã thay đổi khi chuẩn bị IPA.") }
        if install && (snapshot[profile]?.isEmpty != false || snapshot[seal]?.isEmpty != false) {
            throw KoraToolError("Gói này thiếu hồ sơ hoặc chữ ký tài nguyên. Hãy ký lại từ dự án gốc bằng chứng chỉ hợp lệ.")
        }
        guard !fm.fileExists(atPath: output.path), let zip = zipOpen(output.path, 0) else { throw KoraToolError("Không tạo được tệp IPA.") }
        var closed = false, done = false
        defer {
            if !closed { _ = zipClose(zip, nil) }
            if !done { try? fm.removeItem(at: output) }
        }
        var written: Int64 = 0
        for item in items {
            try Task.checkCancellation()
            var header = zip_fileinfo()
            header.external_fa = numericCast(item.mode << 16)
            header.tmz_date.tm_year = 2001
            header.tmz_date.tm_mday = 1
            if let d = try? item.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                let c = Calendar(identifier: .gregorian).dateComponents([.year,.month,.day,.hour,.minute,.second], from: d)
                header.tmz_date.tm_year = UInt32(min(2107,max(1980,c.year ?? 2001)))
                header.tmz_date.tm_mon = UInt32((c.month ?? 1)-1)
                header.tmz_date.tm_mday = UInt32(c.day ?? 1)
                header.tmz_date.tm_hour = UInt32(c.hour ?? 0)
                header.tmz_date.tm_min = UInt32(c.minute ?? 0)
                header.tmz_date.tm_sec = UInt32(c.second ?? 0)
            }
            let method: Int32 = level == 0 || item.length == 0 || item.link != nil ? 0 : 8
            let result = zipOpenNewFileInZip4_64(zip, item.path, &header, nil, 0, nil, 0, nil, method,
                method == 0 ? 0 : level, 0, -15, 8, 0, nil, 0, 0x032D, 0x0800, item.length >= 0xFFFFFFFF ? 1 : 0)
            guard result == 0 else { throw KoraToolError("Không mở được mục \(item.path) để đóng gói.") }
            var bytes: Int64 = 0
            func append(_ chunk: Data) throws {
                let code = chunk.withUnsafeBytes { raw in zipWriteInFileInZip(zip, raw.baseAddress, UInt32(raw.count)) }
                guard code == 0 else { throw KoraToolError("Không ghi được IPA. Hãy kiểm tra dung lượng trống.") }
                bytes += Int64(chunk.count)
                written += Int64(chunk.count)
                progress(0.97 * Double(written) / Double(max(1, total)))
            }
            if let link = item.link { try append(link) }
            else if item.length > 0 {
                let handle = try FileHandle(forReadingFrom: item.url)
                defer { try? handle.close() }
                while let chunk = try handle.read(upToCount: 512 * 1024), !chunk.isEmpty {
                    try Task.checkCancellation()
                    try append(chunk)
                }
            }
            guard zipCloseFileInZip(zip) == 0, bytes == item.length else { throw KoraToolError("Đóng gói chưa đủ dữ liệu của \(item.path).") }
        }
        closed = true
        guard zipClose(zip, nil) == 0 else { throw KoraToolError("Không thể hoàn tất IPA.") }
        let archive = try ZIPFoundation.Archive(url: output, accessMode: .read)
        var pending = [String:Int64]()
        for item in items {
            guard pending.updateValue(item.length, forKey: item.path) == nil else {
                throw KoraToolError("Gói chứa tên tệp trùng nhau.")
            }
        }
        for entry in archive {
            guard let size = pending.removeValue(forKey: entry.path), entry.uncompressedSize == UInt64(size) else {
                throw KoraToolError("IPA chứa mục bị trùng hoặc sai dung lượng.")
            }
            if entry.path == executable {
                let mode = (entry.fileAttributes[.posixPermissions] as? NSNumber)?.uint32Value ?? 0
                guard entry.type == .file, (mode & 0o111) != 0 else { throw KoraToolError("Tệp chính mất quyền thực thi khi nén IPA.") }
            }
            guard entry.path.hasPrefix(base), let expected = snapshot[String(entry.path.dropFirst(base.count))] else { continue }
            var read = 0
            let crc = try archive.extract(entry, bufferSize: 256 * 1024) { chunk in
                guard read + chunk.count <= expected.count, expected[read..<(read+chunk.count)] == chunk else {
                    throw KoraToolError("Nội dung \(entry.path) thay đổi trong IPA.")
                }
                read += chunk.count
            }
            guard read == expected.count, crc == entry.checksum else { throw KoraToolError("Không đọc đủ \(entry.path) sau khi nén.") }
        }
        guard pending.isEmpty else { throw KoraToolError("IPA bị thiếu tệp sau khi đóng gói.") }
        done = true
        progress(1)
        return metadata
    }
}
