import SwiftUI
import AVKit
import CryptoKit

struct KoraFileAction: Identifiable {
    enum Mode { case new, edit, rename, pack, media, inspect, read }
    let id = UUID()
    let mode: Mode
    let folder: URL
    let files: [URL]
    init(_ mode: Mode, _ folder: URL, _ files: [URL] = []) {
        self.mode = mode; self.folder = folder; self.files = files
    }
    static func text(_ file: URL) -> Bool {
        ["txt","log","xml","plist","entitlements","json","md","csv","html","css","js","swift","ini","yaml","yml","conf","strings","srt","vtt"].contains(file.pathExtension.lowercased())
    }
    static func media(_ file: URL) -> Bool {
        ["mp4","mov","m4v","mp3","m4a","aac","caf","wav","aiff","flac"].contains(file.pathExtension.lowercased())
    }
}

struct KoraFileActionView: View {
    let action: KoraFileAction
    @Environment(\.dismiss) private var dismiss
    @State private var prefix = ""
    @State private var suffix = ""
    @State private var keep = true
    @State private var serial = false
    @State private var first = 1
    @State private var name = ""
    @State private var compress = true
    @State private var busy = false
    @State private var error = ""
    @State private var worker: Task<Void, Error>?

    private func renamed(_ i: Int) -> String {
        KoraFileRules.renamed(action.files[i], prefix: prefix, suffix: suffix, index: serial ? first + i : nil, keep: keep)
    }
    var body: some View {
        NavigationStack {
            Group {
                switch action.mode {
                case .new: KoraTextEditor(folder: action.folder, original: nil)
                case .edit: KoraTextEditor(folder: action.folder, original: action.files.first)
                case .read: if let file = action.files.first { KoraReader(file: file) }
                case .inspect: if let file = action.files.first { KoraDataViewer(file: file) }
                case .media: if let file = action.files.first { KoraMediaPlayer(file: file) }
                case .rename, .pack: operations
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(busy ? "Dừng" : "Đóng") {
                        if busy { worker?.cancel() } else { dismiss() }
                    }.disabled(busy && action.mode != .pack)
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private var operations: some View {
        Form {
            if action.mode == .rename {
                Section {
                    TextField("Tiền tố", text: $prefix)
                    Toggle("Giữ phần tên cũ", isOn: $keep)
                    Toggle("Đánh số", isOn: $serial)
                    if serial { Stepper("Bắt đầu từ \(first)", value: $first, in: 0...99999) }
                    TextField("Hậu tố", text: $suffix)
                }
                Section("Xem trước · \(action.files.count) mục") {
                    ForEach(action.files.indices, id: \.self) { i in
                        VStack(alignment: .leading) {
                            Text(action.files[i].lastPathComponent).font(.caption).foregroundStyle(.secondary)
                            Text(renamed(i))
                        }
                    }
                }
            } else {
                Section {
                    TextField("Tên tệp ZIP", text: $name)
                    Toggle("Nén dữ liệu", isOn: $compress)
                } footer: { Text("Tắt để đóng gói nhanh. Tệp gốc được giữ nguyên.") }
                Section("Đã chọn · \(action.files.count)") {
                    ForEach(action.files, id: \.self) { Text($0.lastPathComponent) }
                }
            }
            if !error.isEmpty { Text(error).foregroundColor(.red) }
            if busy { ProgressView("Đang xử lý…") }
        }
        .disabled(busy).autocorrectionDisabled().textInputAutocapitalization(.never)
        .navigationTitle(action.mode == .rename ? "Đổi tên hàng loạt" : "Tạo ZIP")
        .onAppear { if name.isEmpty { name = action.files.count == 1 ? (action.files.first?.lastPathComponent ?? "KORA") : "KORA" } }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Lưu") { execute() }.disabled(busy || action.files.isEmpty)
            }
        }
    }

    private func execute() {
        let work = action
        let plans = action.files.indices.map { (action.files[$0], renamed($0)) }
        let zipName = name.lowercased().hasSuffix(".zip") ? name : name + ".zip"
        let deflate = compress
        busy = true; error = ""
        let task = Task.detached(priority: .userInitiated) {
            if work.mode == .rename {
                try KoraFileRules.apply(plans, to: work.folder, root: .documentsDirectory, copy: false)
            } else {
                let dest = try KoraFileRules.destination(work.folder, zipName)
                try KoraPack.create(work.files, target: dest, root: .documentsDirectory, compress: deflate)
            }
        }
        worker = task
        Task { @MainActor in
            defer { busy = false; worker = nil }
            do { try await task.value; dismiss() }
            catch is CancellationError { self.error = "Đã dừng." }
            catch { self.error = error.localizedDescription }
        }
    }
}

private struct KoraMediaPlayer: View {
    let file: URL
    @State private var player = AVPlayer()
    @State private var speed: Float = 1
    var body: some View {
        VStack {
            VideoPlayer(player: player)
            Picker("Tốc độ", selection: $speed) {
                ForEach([Float(0.75), 1, 1.25, 1.5, 2], id: \.self) { rate in
                    Text(String(format: "%g×", Double(rate))).tag(rate)
                }
            }.pickerStyle(.segmented).padding()
        }
        .navigationTitle(file.lastPathComponent)
        .onAppear { player.replaceCurrentItem(with: AVPlayerItem(url: file)); player.play() }
        .onChange(of: speed) { value in player.defaultRate = value; player.rate = value }
        .onDisappear { player.pause(); player.replaceCurrentItem(with: nil) }
    }
}

private struct KoraDataViewer: View {
    let file: URL
    @State private var page = 0
    @State private var offset = ""
    @State private var end = 0
    @State private var lines = ""
    @State private var hash = ""
    @State private var calculating = false
    @State private var message = ""
    var body: some View {
        Form {
            Section("SHA-256") {
                if calculating { ProgressView() }
                else if hash.isEmpty { Button("Tính mã kiểm tra") { calculating = true } }
                else { Text(hash).font(.caption.monospaced()).textSelection(.enabled) }
            }
            Section("HEX · \(page+1)/\(end+1)") {
                HStack {
                    Button("Trước") { page -= 1 }.disabled(page == 0)
                    TextField("Byte thứ…", text: $offset).keyboardType(.numberPad)
                    Button("Đến") { if let value = Int(offset), value >= 0 { page = min(end, value / 512) } }
                    Button("Sau") { page += 1 }.disabled(page >= end)
                }.buttonStyle(.borderless)
                ScrollView(.horizontal) { Text(verbatim: lines).font(.caption.monospaced()).textSelection(.enabled) }
            }
            if !message.isEmpty { Text(message).foregroundColor(.red) }
        }.navigationTitle(file.lastPathComponent)
        .task(id: page) {
            do {
                let fh = try FileHandle(forReadingFrom: file)
                defer { try? fh.close() }
                end = max(0, Int(try fh.seekToEnd()) - 1) / 512
                try fh.seek(toOffset: UInt64(page * 512))
                let buffer = [UInt8](try fh.read(upToCount: 512) ?? Data())
                lines = stride(from: 0, to: buffer.count, by: 16).map { n in
                    let part = buffer[n..<min(n+16, buffer.count)].map { String(format: "%02X", $0) }.joined(separator: " ")
                    return String(format: "%08llX  ", Int64(page*512+n)) + part
                }.joined(separator: "\n")
            } catch { message = error.localizedDescription }
        }
        .task(id: calculating) {
            guard calculating else { return }
            defer { calculating = false }
            do { hash = try await Self.digest(file) }
            catch { message = error.localizedDescription }
        }
    }

    private nonisolated static func digest(_ file: URL) async throws -> String {
        var sha = SHA256()
        let fh = try FileHandle(forReadingFrom: file)
        defer { try? fh.close() }
        while let chunk = try fh.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            sha.update(data: chunk)
        }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
