import SwiftUI
import ZIPFoundation

enum KoraDisk {
    struct Issue: LocalizedError {
        let message: String
        var errorDescription: String? { message }
        init(_ s: String) { message = s }
    }

    static func unused(_ original: URL) throws -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: original.path) { return original }
        let ext = original.pathExtension
        let suffix = ext.isEmpty ? "" : "." + ext
        let name = original.deletingPathExtension().lastPathComponent
        for i in 1...10000 {
            let next = original.deletingLastPathComponent().appendingPathComponent("\(name) (\(i))" + suffix)
            if !fm.fileExists(atPath: next.path) { return next }
        }
        throw Issue("Không tạo được tên mới.")
    }

    static func compress(_ items: [URL], into folder: URL, project: Bool = false) throws -> URL {
        guard let first = items.first else { throw Issue("Hãy chọn tệp.") }
        let fm = FileManager.default
        let name = items.count == 1 ? String(first.lastPathComponent.prefix(48)) : "Tệp KORA"
        let stage = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
        defer { try? fm.removeItem(at: stage) }
        var count = 0
        var bytes: Int64 = 0
        do {
            let archive = try ZIPFoundation.Archive(url: stage, accessMode: .create)
            func add(_ path: String, _ file: URL, depth: Int) throws {
                try Task.checkCancellation()
                let info = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .fileSizeKey])
                guard info.isSymbolicLink == false, info.isDirectory == true || info.isRegularFile == true,
                      !path.contains("\\"), depth <= 64, path.utf8.count < 1024 else { throw Issue("Không thể nén \(path)") }
                count += 1
                bytes += Int64(info.fileSize ?? 0)
                guard count <= 50000, bytes <= 8_589_934_592 else { throw Issue("Gói vượt 50.000 mục hoặc 8 GB.") }
                if info.isDirectory == true {
                    try archive.addEntry(with: path + "/", fileURL: file)
                    for child in try fm.contentsOfDirectory(at: file, includingPropertiesForKeys: nil) {
                        try add(path + "/" + child.lastPathComponent, child, depth: depth + 1)
                    }
                } else {
                    try archive.addEntry(with: path, fileURL: file, compressionMethod: .deflate, bufferSize: 65536)
                }
            }
            for item in items { try add((project ? "Payload/" : "") + item.lastPathComponent, item, depth: 1) }
        }
        let check = try ZIPFoundation.Archive(url: stage, accessMode: .read)
        guard check.reduce(0, { n,_ in n + 1 }) == count else { throw Issue("ZIP chưa đủ tệp.") }
        let dest = try unused(folder.appendingPathComponent(name + (project ? ".ipa" : ".zip")))
        try fm.moveItem(at: stage, to: dest)
        return dest
    }

    static func paste(_ source: URL, to dest: URL, copy: Bool, replace: Bool) throws {
        let fm = FileManager.default
        let a = source.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let b = dest.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        guard !b.starts(with: a), !a.starts(with: b) else { throw Issue("Hãy chọn thư mục khác.") }
        if replace {
            let sourceID = try source.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            let destID = try dest.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier
            guard let sourceID, let destID, !sourceID.isEqual(destID) else {
                throw Issue("Không thể ghi đè khi chưa xác định được hai tệp khác nhau.")
            }
            for url in [source, dest] {
                let info = try url.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey])
                guard info.isRegularFile == true, info.isSymbolicLink == false else { throw Issue("Chỉ ghi đè tệp thông thường.") }
            }
            let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? fm.removeItem(at: temp) }
            try fm.copyItem(at: source, to: temp)
            _ = try fm.replaceItemAt(dest, withItemAt: temp)
            if !copy { try fm.removeItem(at: source) }
        } else if copy { try fm.copyItem(at: source, to: dest) }
        else { try fm.moveItem(at: source, to: dest) }
    }
}

struct KoraTextFile: Identifiable {
    let url: URL
    var id: URL { url }
    static func editable(_ url: URL) -> Bool {
        ["txt","md","log","json","plist","xml","csv","yaml","yml","ini","strings","html","css"].contains(url.pathExtension.lowercased())
    }
}

struct KoraTextEditor: View {
    let file: URL
    let refresh: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var value = ""
    @State private var original: Data?
    @State private var format: PropertyListSerialization.PropertyListFormat = .xml
    @State private var issue = ""
    @State private var discard = false
    @State private var initial = ""
    private var plist: Bool { file.pathExtension.lowercased() == "plist" }
    var body: some View {
        NavigationStack {
            VStack {
                if !issue.isEmpty { Text(issue).foregroundStyle(.red).font(.footnote) }
                if original != nil {
                    TextEditor(text: $value).font(.system(.footnote, design: .monospaced))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                }
            }
            .padding(.horizontal)
            .navigationTitle(file.lastPathComponent).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { if initial == value { dismiss() } else { discard = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") { save() }.disabled(original == nil || value == initial)
                }
            }
            .confirmationDialog("Bỏ thay đổi?", isPresented: $discard) {
                Button("Bỏ thay đổi", role: .destructive) { dismiss() }
            }
            .onAppear { if original == nil { read() } }
        }.interactiveDismissDisabled(value != initial)
    }
    private func read() {
        do {
            let meta = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
            guard meta.isRegularFile == true, meta.isSymbolicLink == false, (meta.fileSize ?? Int.max) <= 1048576 else {
                throw KoraDisk.Issue("Chỉ sửa tệp văn bản tối đa 1 MB.")
            }
            let bytes = try Data(contentsOf: file)
            var shown = bytes
            if plist {
                var inputFormat = PropertyListSerialization.PropertyListFormat.xml
                let object = try PropertyListSerialization.propertyList(from: bytes, options: [], format: &inputFormat)
                format = inputFormat
                guard format == .xml || format == .binary else { throw KoraDisk.Issue("Chỉ hỗ trợ plist XML hoặc nhị phân.") }
                shown = try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
            }
            guard let text = String(data: shown, encoding: .utf8), !text.contains("\0") else { throw KoraDisk.Issue("Không đọc được văn bản UTF-8.") }
            value = text
            initial = text
            original = bytes
        } catch { issue = error.localizedDescription }
    }
    private func save() {
        do {
            guard let original, try Data(contentsOf: file) == original else { throw KoraDisk.Issue("Tệp đã thay đổi. Hãy mở lại trước khi lưu.") }
            var out = Data(value.utf8)
            guard out.count <= 1048576 else { throw KoraDisk.Issue("Nội dung vượt 1 MB.") }
            if plist {
                let obj = try PropertyListSerialization.propertyList(from: out, options: [], format: nil)
                out = try PropertyListSerialization.data(fromPropertyList: obj, format: format, options: 0)
            } else if file.pathExtension.lowercased() == "json" {
                _ = try JSONSerialization.jsonObject(with: out, options: .fragmentsAllowed)
            }
            try out.write(to: file, options: .atomic)
            refresh()
            dismiss()
        } catch { issue = error.localizedDescription }
    }
}
