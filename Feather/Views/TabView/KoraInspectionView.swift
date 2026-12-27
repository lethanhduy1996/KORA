import SwiftUI
import UniformTypeIdentifiers
import ZIPFoundation
import QuickLook

struct KoraInspection: Identifiable {
    let id = UUID()
    let url: URL
    static func archive(_ url: URL) -> Bool {
        ["zip","ipa","tipa","jar","apk","epub","docx","xlsx","pptx","cbz","xapk","apks"].contains(url.pathExtension.lowercased())
    }
}

private struct KoraReport {
    struct Failure: LocalizedError {
        let message: String
        init(_ text: String) { message = text }
        var errorDescription: String? { message }
    }
    struct Row: Identifiable {
        let id: Int
        let name: String
        let size: UInt64
        let folder: Bool
    }
    var kind = ""
    var size: UInt64 = 0
    var expanded: UInt64 = 0
    var rows: [Row] = []
    var app: [String] = []
    var note = ""
    var zipped = false
    var count = 0

    static func sizeText(_ bytes: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: bytes), countStyle: .file)
    }
    static func inspect(_ url: URL, output: URL? = nil) throws -> Self {
        let fm = FileManager.default
        var report = Self()
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        let length = try fh.seekToEnd()
        report.size = length
        try fh.seek(toOffset: 0)
        let head = try fh.read(upToCount: 16) ?? Data()
        report.kind = UTType(filenameExtension: url.pathExtension)?.localizedDescription ?? "Dữ liệu"
        guard head.starts(with: [80,75,3,4]) || head.starts(with: [80,75,5,6]) else {
            if output != nil || KoraInspection.archive(url) { throw Failure("Không đọc được cấu trúc ZIP. Hãy kiểm tra định dạng và tải lại tệp nếu cần.") }
            if head.starts(with: [0x37,0x7a,0xbc,0xaf]) || head.starts(with: [82,97,114,33]) {
                report.note = "Chưa hỗ trợ giải nén 7Z hoặc RAR."
            } else if head.starts(with: [0x62,0x70,0x6c,0x69,0x73,0x74]) {
                report.kind = "Property List nhị phân"
            } else if head.starts(with: [0xcf,0xfa,0xed,0xfe]) {
                report.kind = "Mach-O 64 bit"
            }
            return report
        }
        report.zipped = true
        report.kind = ["", "zip"].contains(url.pathExtension.lowercased()) ? "ZIP" : url.pathExtension.uppercased() + " · ZIP"
        let invalid = Failure("Không đọc được danh mục ZIP. Hãy kiểm tra xem đã tải đủ gói chưa.")
        try fh.seek(toOffset: length > 65557 ? length - 65557 : 0)
        let tail = [UInt8](try fh.readToEnd() ?? Data())
        func word(_ i: Int) -> Int { Int(tail[i]) + Int(tail[i+1]) * 256 }
        guard tail.count >= 22, let end = stride(from: tail.count - 22, through: 0, by: -1).first(where: {
            word($0) == 0x4b50 && word($0 + 2) == 0x0605 && $0 + 22 + word($0 + 20) == tail.count
        }), word(end + 4) == 0, word(end + 6) == 0, word(end + 8) == word(end + 10) else { throw invalid }
        let expected = word(end + 10)
        guard expected <= 50000 else { throw Failure("Gói vượt giới hạn 50.000 mục.") }
        guard let archive = try? ZIPFoundation.Archive(url: url, accessMode: .read) else { throw invalid }
        let limit: UInt64 = 8 * 1024 * 1024 * 1024
        // Standardize both sides identically, including /var vs /private/var on iOS.
        let base = output?.resolvingSymlinksInPath().standardizedFileURL
        let rootParts = base?.pathComponents ?? []
        var nameBytes = 0
        var skipped = 0
        var scanned = 0
        for entry in archive {
            try Task.checkCancellation()
            scanned += 1
            let name = entry.path
            let parts = name.split(separator: "/", omittingEmptySubsequences: true)
            nameBytes += name.utf8.count
            guard scanned <= expected, nameBytes <= 16000000, name.utf8.count <= 1024,
                  !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0"),
                  !parts.isEmpty, parts.count <= 64, !parts.contains(".."), !parts.contains(".")
            else { throw Failure("Đường dẫn trong gói không hợp lệ hoặc quá dài.") }
            if entry.type == .symlink { skipped += 1; continue }
            let folder = entry.type == .directory
            let bytes = entry.uncompressedSize
            guard bytes <= limit - report.expanded else { throw Failure("Dung lượng sau giải nén vượt 8 GB.") }
            report.expanded += bytes
            report.rows.append(Row(id: scanned, name: name, size: bytes, folder: folder))
            if !folder { report.count += 1 }
            let plist = parts.count == 3 && parts[0] == "Payload" && parts[1].hasSuffix(".app") && parts[2] == "Info.plist" && bytes <= 1048576 && report.app.isEmpty
            if output == nil && !plist { continue }
            do {
                var file: FileHandle?
                if let output = base {
                    var target = output
                    for (index, part) in parts.enumerated() {
                        target.appendPathComponent(String(part), isDirectory: folder || index < parts.count - 1)
                    }
                    // A directory URL can already end with "/". Compare components, never string prefixes.
                    let actual = target.standardizedFileURL.pathComponents
                    guard actual.count == rootParts.count + parts.count, actual.starts(with: rootParts) else {
                        throw Failure("Đường dẫn không hợp lệ trong gói.")
                    }
                    try fm.createDirectory(at: folder ? target : target.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if folder { continue }
                    try Data().write(to: target, options: .withoutOverwriting)
                    file = try FileHandle(forWritingTo: target)
                }
                defer { try? file?.close() }
                var data = Data()
                var written: UInt64 = 0
                let crc = try archive.extract(entry, bufferSize: 65536) { chunk in
                    try Task.checkCancellation()
                    guard UInt64(chunk.count) <= bytes - written else { throw Failure("Dữ liệu vượt kích thước đã khai báo.") }
                    if chunk.isEmpty { return }
                    written += UInt64(chunk.count)
                    if plist { data.append(chunk) }
                    try file?.write(contentsOf: chunk)
                }
                try file?.close()
                file = nil
                guard written == bytes else { throw Failure("Chỉ đọc được \(written)/\(bytes) byte.") }
                guard crc == entry.checksum else { throw Failure("Mã kiểm tra CRC không khớp. Hãy thử tải lại tệp.") }
                if plist, let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] {
                    report.app = [dict["CFBundleDisplayName"] as? String ?? dict["CFBundleName"] as? String,
                                  dict["CFBundleIdentifier"] as? String, dict["CFBundleShortVersionString"] as? String,
                                  (dict["MinimumOSVersion"] as? String).map { "iOS " + $0 + "+" }].compactMap { $0 }
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                let reason = error is ZIPFoundation.Archive.ArchiveError
                    ? "Không giải nén được mục này (\(String(describing: error)))."
                    : error.localizedDescription
                throw Failure("Mục \(scanned)/\(expected) · \(name)\n\(reason)")
            }
        }
        guard scanned == expected else { throw Failure("Chỉ đọc được \(scanned)/\(expected) mục. Kiểm tra mật khẩu và định dạng gói.") }
        if skipped > 0 { report.note = "Bỏ qua \(skipped) liên kết tượng trưng." }
        return report
    }
    static func unpack(_ url: URL) throws -> URL {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        _ = try inspect(url, output: staging)
        try Task.checkCancellation()
        let stem = String(url.deletingPathExtension().lastPathComponent.prefix(60))
        let parent = url.deletingLastPathComponent()
        for i in 1...10000 {
            let name = "Giải nén " + stem + (i == 1 ? "" : " (\(i))")
            let dest = parent.appendingPathComponent(name, isDirectory: true)
            if fm.fileExists(atPath: dest.path) { continue }
            try fm.moveItem(at: staging, to: dest)
            return dest
        }
        throw Failure("Không tạo được thư mục mới.")
    }
}

struct KoraInspectionView: View {
    let url: URL
    let opened: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var report: KoraReport?
    @State private var message = ""
    @State private var query = ""
    @State private var preview: URL?
    @State private var extracting = false
    @State private var job: Task<URL, Error>?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(url.lastPathComponent).font(.headline).textSelection(.enabled)
                    if let result = report {
                        LabeledContent("Định dạng", value: result.kind)
                        LabeledContent("Dung lượng", value: KoraReport.sizeText(result.size))
                        if result.zipped {
                            LabeledContent("Sau giải nén", value: KoraReport.sizeText(result.expanded))
                            LabeledContent("Nội dung", value: "\(result.count) tệp · \(result.rows.count - result.count) thư mục")
                        }
                        if !result.note.isEmpty { Text(result.note).foregroundStyle(.secondary) }
                    } else if message.isEmpty { ProgressView("Đang phân tích…") }
                }
                if !message.isEmpty { Text(message).foregroundStyle(.red) }
                if let result = report {
                    if !result.app.isEmpty {
                        Section("Ứng dụng") {
                            Text(result.app.joined(separator: "\n")).textSelection(.enabled)
                        }
                    }
                    if result.zipped {
                        Section {
                            if extracting {
                                ProgressView("Đang giải nén…")
                                Button("Hủy giải nén", role: .cancel) { job?.cancel() }
                            } else {
                                Button { unpack() } label: { Label("Giải nén và mở thư mục", systemImage: "archivebox") }
                            }
                        }
                        Section("Bên trong") {
                            TextField("Tìm tên, đường dẫn hoặc đuôi tệp", text: $query).autocorrectionDisabled()
                            entries(result)
                        }
                    } else if QLPreviewController.canPreview(url as NSURL) {
                        Button("Xem trước") { preview = url }
                    }
                }
            }
            .navigationTitle("Phân tích tệp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Xong") { dismiss() }.disabled(extracting)
                }
            }
            .quickLookPreview($preview)
        }
        .interactiveDismissDisabled(extracting)
        .task {
            let source = url
            let reader = Task.detached(priority: .userInitiated) { try KoraReport.inspect(source) }
            do {
                report = try await withTaskCancellationHandler(operation: { try await reader.value }, onCancel: { reader.cancel() })
            } catch { message = error.localizedDescription }
        }
    }

    private func entries(_ result: KoraReport) -> some View {
        let matches = query.isEmpty ? result.rows : result.rows.filter { $0.name.localizedCaseInsensitiveContains(query) }
        return ForEach(matches) { row in
            HStack {
                Image(systemName: row.folder ? "folder.fill" : "doc").foregroundStyle(.tint)
                Text(row.name).font(.caption).textSelection(.enabled)
                Spacer()
                if !row.folder { Text(KoraReport.sizeText(row.size)).font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }

    private func unpack() {
        guard !extracting else { return }
        extracting = true
        message = ""
        let source = url
        let worker = Task.detached(priority: .userInitiated) { try KoraReport.unpack(source) }
        job = worker
        Task {
            defer { extracting = false; job = nil }
            do {
                let folder = try await worker.value
                opened(folder)
                dismiss()
            } catch is CancellationError { message = "Đã hủy giải nén." }
            catch { message = error.localizedDescription }
        }
    }
}
