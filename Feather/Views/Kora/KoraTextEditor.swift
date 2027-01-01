import SwiftUI
import CryptoKit

struct KoraTextEditor: View {
    let folder: URL
    let original: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Ghi chú.txt"
    @State private var text = ""
    @State private var previous: Data?
    @State private var search = ""
    @State private var replacement = ""
    @State private var find = false
    @State private var errorText = ""
    @State private var ready = false
    @State private var binary = false
    @State private var initial = ""
    @AppStorage("Kora.editor.size") private var size = 15.0

    private var isPlist: Bool { ["plist","entitlements"].contains((name as NSString).pathExtension.lowercased()) }
    var body: some View {
        VStack(spacing: 8) {
            if original == nil {
                HStack {
                    TextField("Tên tệp", text: $name).autocorrectionDisabled().textInputAutocapitalization(.never)
                    Menu("Mẫu") {
                        Button("Văn bản") { name = "Ghi chú.txt" }
                        Button("JSON") { name = "DuLieu.json"; if text.isEmpty { text = "{\n\n}" } }
                        Button("Plist") {
                            name = "DuLieu.plist"
                            if text.isEmpty, let xml = try? PropertyListSerialization.data(fromPropertyList: [String:String](), format: .xml, options: 0) {
                                text = String(decoding: xml, as: UTF8.self)
                            }
                        }
                    }
                }.padding(.horizontal)
            }
            HStack {
                Button { find.toggle() } label: { Label("Tìm và thay", systemImage: "magnifyingglass") }
                Spacer()
                if isPlist { Text(binary ? "Plist nhị phân" : "Plist XML").font(.caption) }
                Stepper("Cỡ chữ", value: $size, in: 11...32).labelsHidden()
            }.padding(.horizontal)
            if find {
                HStack {
                    TextField("Tìm", text: $search)
                    TextField("Thay bằng", text: $replacement)
                    Button("Thay tất cả") {
                        let count = text.components(separatedBy: search).count - 1
                        if text.utf8.count + count * (replacement.utf8.count - search.utf8.count) > 2097152 {
                            errorText = "Nội dung thay thế vượt 2 MB."
                        } else { text = text.replacingOccurrences(of: search, with: replacement) }
                    }.disabled(search.isEmpty)
                }.textFieldStyle(.roundedBorder).padding(.horizontal).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            if !errorText.isEmpty { Text(errorText).font(.footnote).foregroundColor(.red).padding(.horizontal) }
            TextEditor(text: $text).font(.system(size: CGFloat(size), design: .monospaced))
                .textInputAutocapitalization(.never).autocorrectionDisabled().padding(.horizontal, 8).disabled(!ready)
            Text("\(text.count) ký tự · UTF-8").font(.caption).foregroundStyle(.secondary)
        }
        .navigationTitle(original?.lastPathComponent ?? "Tệp mới")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Lưu") { save() }.disabled(!ready) }
        }
        .interactiveDismissDisabled(text != initial)
        .task {
            do {
                if let original {
                    name = original.lastPathComponent
                    try KoraFileRules.check(original, root: .documentsDirectory)
                    let raw = try Self.load(original)
                    previous = raw
                    binary = isPlist && raw.starts(with: Data("bplist".utf8))
                    let content = binary ? try KoraFileRules.plist(raw, as: .xml) : raw
                    guard let result = String(data: content, encoding: .utf8), !result.contains("\0") else {
                        throw KoraToolError("Văn bản không ở dạng UTF-8. Có thể dùng Xem HEX.")
                    }
                    text = result; initial = result
                }
                ready = true
            } catch { errorText = error.localizedDescription }
        }
    }

    nonisolated static func load(_ url: URL) throws -> Data {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        guard try fh.seekToEnd() <= 2097152 else { throw KoraToolError("Trình soạn thảo hỗ trợ tối đa 2 MB.") }
        try fh.seek(toOffset: 0)
        return try fh.read(upToCount: 2097153) ?? Data()
    }

    private func save() {
        do {
            let target = try original ?? KoraFileRules.destination(folder, name)
            guard KoraFileAction.text(target) else { throw KoraToolError("Hãy dùng đuôi tệp văn bản, .json hoặc .plist.") }
            var bytes = Data(text.utf8)
            guard bytes.count <= 2097152 else { throw KoraToolError("Tệp vượt 2 MB.") }
            if isPlist {
                let validated = try KoraFileRules.plist(bytes, as: binary ? .binary : .xml)
                if binary { bytes = validated }
            } else if target.pathExtension.lowercased() == "json" {
                _ = try JSONSerialization.jsonObject(with: bytes, options: .fragmentsAllowed)
            }
            if let original, let previous {
                try KoraFileRules.check(original, root: .documentsDirectory)
                guard try Self.load(original) == previous else { throw KoraToolError("Tệp vừa thay đổi. Hãy mở lại để tránh ghi đè.") }
                if initial != text { try bytes.write(to: target, options: .atomic) }
            } else { try bytes.write(to: target, options: .withoutOverwriting) }
            dismiss()
        } catch { errorText = error.localizedDescription }
    }
}

struct KoraReader: View {
    let file: URL
    @AppStorage("Kora.reader.size") private var size = 19.0
    @AppStorage("Kora.reader.serif") private var serif = true
    @State private var pages: [String] = []
    @State private var page = 0
    @State private var mark: Int?
    @State private var message = ""
    private var key: String {
        let route = file.pathComponents.dropFirst(URL.documentsDirectory.pathComponents.count).joined(separator: "/")
        return "Kora.page." + SHA256.hash(data: Data(route.utf8)).map { String(format:"%02x", $0) }.joined()
    }
    var body: some View {
        VStack {
            if !message.isEmpty { Text(message).foregroundStyle(.secondary) }
            HStack {
                Button(serif ? "Serif" : "Mặc định") { serif.toggle() }
                Spacer()
                Stepper("Cỡ chữ", value: $size, in: 12...40).labelsHidden()
                Button {
                    mark = page; UserDefaults.standard.set(page, forKey: key)
                } label: { Label("Đánh dấu", systemImage: mark == page ? "bookmark.fill" : "bookmark").labelStyle(.iconOnly) }
            }
            if pages.indices.contains(page) {
                ScrollView {
                    Text(verbatim: pages[page]).frame(maxWidth: .infinity, alignment: .leading)
                        .font(.system(size: CGFloat(size), design: serif ? .serif : .default)).lineSpacing(5).textSelection(.enabled)
                }.id(page)
                HStack {
                    Button("Trước") { page -= 1 }.disabled(page < 1)
                    Spacer()
                    Button("\(page + 1) / \(pages.count)") { if let mark { page = mark } }.disabled(mark == nil)
                    Spacer()
                    Button("Sau") { page += 1 }.disabled(page + 1 >= pages.count)
                }
            }
        }.padding().navigationTitle(file.lastPathComponent)
        .task {
            do {
                let input = file
                pages = try await Task.detached {
                    let raw = try KoraTextEditor.load(input)
                    guard let str = String(data: raw, encoding: .utf8), !str.isEmpty else { throw KoraToolError("Không có văn bản UTF-8 để đọc.") }
                    var result = [String]()
                    var part = str[...]
                    while !part.isEmpty {
                        let slice = part.prefix(2500)
                        result.append(String(slice))
                        part = part[slice.endIndex...]
                    }
                    return result
                }.value
                if let last = UserDefaults.standard.object(forKey: key) as? Int, pages.indices.contains(last) { page = last; mark = last }
            } catch { message = error.localizedDescription }
        }
    }
}
