import SwiftUI
import CoreData
import NimbleViews
import NimbleExtensions
import UIKit
import UniformTypeIdentifiers
import QuickLook

enum KoraTheme {
    static let amber = Color(red: 0.89, green: 0.36, blue: 0.10)
    static let ink = Color(red: 0.10, green: 0.12, blue: 0.15)
    static let gold = Color(red: 1, green: 0.74, blue: 0.36)
}

struct KoraMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(KoraTheme.ink)
            Image(systemName: "k.circle.fill")
                .font(.system(size: 29, weight: .heavy))
                .foregroundStyle(KoraTheme.gold)
        }
        .frame(width: 48, height: 48)
        .accessibilityHidden(true)
    }
}

struct KoraBanner: View {
    let title: String
    let subtitle: String
    let symbol: String
    var body: some View {
        HStack(spacing: 15) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title2.weight(.bold))
                Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            Spacer(minLength: 8)
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold))
                .foregroundStyle(KoraTheme.gold)
        }
        .foregroundStyle(.white)
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KoraTheme.ink, in: RoundedRectangle(cornerRadius: 21))
    }
}

private enum KoraTab: Hashable, CaseIterable {
    case overview, projects, library, home, settings
    var title: String {
        switch self {
        case .overview: return "Tổng quan"
        case .home: return "Tệp"
        case .library: return "Ứng dụng"
        case .projects: return "Dự án"
        case .settings: return "Cài đặt"
        }
    }
    var icon: String {
        switch self {
        case .overview: return "square.grid.2x2.fill"
        case .home: return "folder"
        case .library: return "tray"
        case .projects: return "shippingbox"
        case .settings: return "slider.horizontal.3"
        }
    }
}

final class KoraFileSelection: Identifiable {
    let id = UUID()
    let urls: [URL]
    private let scoped: [URL]
    init(_ files: [URL]) {
        urls = files
        scoped = files.filter { $0.startAccessingSecurityScopedResource() }
    }
    deinit { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }
}

struct VariedTabbarView: View {
    @AppStorage("Kora.season.v2") private var season = KoraSeason.sakura
    @Environment(\.colorScheme) private var scheme
    @State private var selection: KoraTab = .overview
    @State private var pickingProject = false
    @State private var incoming: KoraFileSelection?
    @AppStorage("Feather.userTintColor") private var tintHex = "#E35C1A"
    @ObservedObject private var lock = KoraAppLock.shared
    @Environment(\.scenePhase) private var phase
    var body: some View {
        TabView(selection: $selection) {
            KoraDashboardView()
                .tabItem { Label(KoraTab.overview.title, systemImage: KoraTab.overview.icon) }
                .tag(KoraTab.overview)
            LibraryView(projects: true, receiveFiles: { batch in
                pickingProject = false
                incoming = batch
                selection = .home
            }, openFiles: { pickingProject = true; selection = .home })
                .tabItem { Label(KoraTab.projects.title, systemImage: KoraTab.projects.icon) }
                .tag(KoraTab.projects)
            LibraryView(projects: false)
                .tabItem { Label(KoraTab.library.title, systemImage: KoraTab.library.icon) }
                .tag(KoraTab.library)
            KoraHomeView(selection: $selection, pickingProject: $pickingProject, incoming: $incoming)
                .tabItem { Label(KoraTab.home.title, systemImage: KoraTab.home.icon) }
                .tag(KoraTab.home)
            SettingsView()
                .tabItem { Label(KoraTab.settings.title, systemImage: KoraTab.settings.icon) }
                .tag(KoraTab.settings)
        }
        .environment(\.defaultMinListRowHeight, 38)
        .onChange(of: selection) { tab in if tab != .home { pickingProject = false } }
        .overlay {
            if season != .classic {
                KoraCelestialLayer(season: season)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .tint(season == .classic ? (tintHex.uppercased() == "#E35C1A" ? Color.blue : Color(hex: tintHex)) : season.accent(scheme == .dark))
        .overlay {
            if lock.locked {
                KoraLockView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: lock.locked)
        .onChange(of: phase) { newPhase in
            switch newPhase {
            case .active:
                lock.lockIfNeeded()
                Task { await KoraResign.autoSweep() }
            case .background, .inactive:
                lock.lockIfNeeded()
            @unknown default:
                break
            }
        }
        .task {
            KoraNotify.shared.install()
            await KoraResign.autoSweep()
        }
    }
}


private struct KoraHomeView: View {
    @Binding var selection: KoraTab
    @Binding var pickingProject: Bool
    @Binding var incoming: KoraFileSelection?
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var sources = false
    @State private var path: [URL] = []
    @State private var files: [URL] = []
    @State private var search = ""
    @State private var newest = false
    private enum Intake: String, Identifiable {
        case local, remote
        var id: String { rawValue }
    }
    @State private var intake: Intake?
    @State private var picked: [URL] = []
    @State private var downloaded: URL?
    @State private var editPrompt = false
    @State private var rename: URL?
    @State private var name = ""
    @State private var removing: URL?
    @State private var inspection: KoraInspection?
    @State private var preview: URL?
    @State private var moving: [URL] = []
    @State private var action: KoraFileAction?
    @State private var largeFirst = false
    @State private var fileFilter = 0
    @State private var copying = false
    @State private var busy = false
    @State private var errorText = ""
    @State private var choosing = false
    @State private var chosen: Set<URL> = []
    @State private var shareItems: [URL] = []
    @State private var sharing = false
    private let root = URL.documentsDirectory
    private func managed(_ url: URL) -> Bool {
        ["signed", "unsigned", "kora files"].contains(url.lastPathComponent.lowercased())
    }
    private var readOnly: Bool {
        guard let first = path.first else { return false }
        return ["signed", "unsigned"].contains(first.lastPathComponent.lowercased())
    }
    private func titleForFile(_ url: URL) -> String {
        guard path.isEmpty && url.hasDirectoryPath else { return url.lastPathComponent }
        switch url.lastPathComponent {
        case "Unsigned": return "Dự án"
        case "Signed": return "Đã ký"
        case "KORA Files": return "Tệp KORA"
        default: return url.lastPathComponent
        }
    }
    private var current: URL { path.last ?? root }
    private var visible: [URL] {
        files.filter { item in
            if path.isEmpty && pickingProject && ["signed","unsigned"].contains(item.lastPathComponent.lowercased()) { return false }
            if !item.hasDirectoryPath {
                switch fileFilter {
                case 1: if !package(item) { return false }
                case 2: if !KoraInspection.archive(item) { return false }
                case 3: if !KoraFileAction.text(item) { return false }
                case 4: if !KoraFileAction.media(item) { return false }
                default: break
                }
            }
            return search.isEmpty || titleForFile(item).localizedCaseInsensitiveContains(search)
        }
    }
    private func package(_ url: URL) -> Bool { ["ipa","tipa"].contains(url.pathExtension.lowercased()) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 6) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Tìm tệp hoặc thư mục", text: $search).autocorrectionDisabled()
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                    }
                }
                .padding(.horizontal, 9).padding(.vertical, 7).background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 9))
                .padding(.horizontal)
                if busy { ProgressView("Đang xử lý tệp…").font(.footnote) }
                if !moving.isEmpty && !readOnly {
                    HStack {
                        Button("Hủy") { moving = [] }
                        Spacer()
                        Text(moving.count == 1 ? (moving.first?.lastPathComponent ?? "") : "\(moving.count) mục").lineLimit(1).font(.caption)
                        Spacer()
                        Button(copying ? "Dán" : "Chuyển đến đây") { paste(moving) }
                    }.padding(.horizontal)
                }
                fileList
            }
            .navigationTitle(path.isEmpty ? (pickingProject ? "Chọn tệp" : "Tệp") : current.lastPathComponent)
            .onChange(of: pickingProject) { _ in fileFilter = 0; path = []; moving = []; reset() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { controls }
            .onAppear { if pickingProject { fileFilter = 0; path = []; moving = []; reset() } else { reload() } }
            .onChange(of: phase) { value in if value == .active { reload() } }
            .task(id: incoming?.id) {
                guard let batch = incoming else { return }
                incoming = nil
                path = []
                moving = []
                reset()
                receive(batch.urls, selectionBatch: batch)
            }
            .quickLookPreview($preview)
            .sheet(item: $action, onDismiss: { reset() }) { item in KoraFileActionView(action: item) }
            .sheet(item: $inspection) { item in
                KoraInspectionView(url: item.url) { folder in
                    path.append(folder)
                    reset()
                }
            }
            .sheet(isPresented: $sources) { SourcesView().presentationDragIndicator(.visible) }
            .sheet(isPresented: $sharing) { KoraFileShare(items: shareItems) }

            .alert(rename == nil ? "Thư mục mới" : "Đổi tên", isPresented: $editPrompt) {
                TextField("Tên", text: $name)
                Button("Hủy", role: .cancel) {}
                Button("Lưu") { saveName() }
            }
            .alert("Xóa mục này?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { item in
                Button("Xóa", role: .destructive) {
                    do { try FileManager.default.removeItem(at: item); reload() }
                    catch { errorText = error.localizedDescription }
                }
                Button("Hủy", role: .cancel) {}
            } message: { item in Text(item.lastPathComponent + (item.hasDirectoryPath ? " và toàn bộ nội dung bên trong" : "")) }
            .alert("Không thể hoàn tất", isPresented: Binding(get: { !errorText.isEmpty }, set: { if !$0 { errorText = "" } })) {
                Button("Đóng", role: .cancel) {}
            } message: { Text(errorText) }
        }
        .sheet(item: $intake, onDismiss: finishIntake) { route in
            switch route {
            case .local:
                KoraHomePicker { urls in
                    picked = urls
                    intake = nil
                }
            case .remote:
                KoraLinkSheet(folder: current, autoImport: false) { saved, auto in
                    downloaded = auto ? saved : nil
                }
            }
        }
    }

    private func finishIntake() {
        let local = picked
        let remote = downloaded
        picked = []
        downloaded = nil
        reset()
        if !local.isEmpty { receive(local) }
        else if let remote { prepare(remote) }
    }

    @ToolbarContentBuilder private var controls: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            if pickingProject && path.isEmpty {
                Button("Hủy") { selection = .projects }
            } else if !path.isEmpty {
                Button { path.removeLast(); reset() } label: { Label("Quay lại", systemImage: "chevron.left") }
            } else {
                Button(choosing ? "Xong" : "Chọn") { chosen.removeAll(); choosing.toggle() }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if readOnly || pickingProject {
                EmptyView()
            } else if choosing {
                selectionMenu
            } else {
                if !path.isEmpty { Button("Chọn") { choosing = true } }
                Menu {
                    Button("Theo tên") { largeFirst = false; newest = false; reload() }
                    Button("Mới nhất") { largeFirst = false; newest = true; reload() }
                    Button("Dung lượng lớn nhất") { largeFirst = true; newest = false; reload() }
                    Picker("Lọc tệp", selection: $fileFilter) {
                        Text("Tất cả").tag(0)
                        Text("IPA").tag(1)
                        Text("Gói nén").tag(2)
                        Text("Văn bản và plist").tag(3)
                        Text("Âm thanh và video").tag(4)
                    }
                } label: { Image(systemName: "line.3.horizontal.decrease") }
                Menu {
                    Button("Nhập tệp", systemImage: "folder") { intake = .local }.disabled(busy)
                    Button("Tải từ link", systemImage: "arrow.down.to.line") { intake = .remote }.disabled(busy)
                    Divider()
                    Button("Tệp mới", systemImage: "doc.badge.plus") { action = KoraFileAction(.new, current) }
                    Button("Thư mục mới", systemImage: "folder.badge.plus") { rename = nil; name = ""; editPrompt = true }
                    Button("Nguồn", systemImage: "globe") { sources = true }
                    Button("Mở trong Tệp", systemImage: "folder") { external(current) }

                } label: { Image(systemName: "plus.circle") }
            }
        }
    }

    private var selected: [URL] { files.filter { chosen.contains($0) } }
    private var selectionMenu: some View {
        Menu {
            Button("Chọn tất cả đang hiện") { chosen = Set(visible.filter { !(path.isEmpty && managed($0)) }) }
            Button("Bỏ chọn tất cả") { chosen.removeAll() }
            Divider()
            Group {
                Button("Tạo ZIP", systemImage: "archivebox") { action = KoraFileAction(.pack, current, selected) }
                Button("Đổi tên hàng loạt", systemImage: "pencil") { action = KoraFileAction(.rename, current, selected) }
                Button("Sao chép", systemImage: "doc.on.doc") { moving = selected; copying = true; reset() }
                Button("Di chuyển", systemImage: "folder") { moving = selected; copying = false; reset() }
                Button("Chia sẻ", systemImage: "square.and.arrow.up") { shareItems = selected; sharing = true }
            }.disabled(chosen.isEmpty || busy)
        } label: { Text("Thao tác (\(chosen.count))") }
    }

    private var fileList: some View {
        List {
            if choosing && !path.isEmpty { Button("Xong") { choosing = false; chosen.removeAll() } }
            ForEach(visible, id: \.self) { url in
                row(url)
            }
            if visible.isEmpty {
                Text(search.isEmpty ? (pickingProject ? "Thư mục này chưa có tệp." : readOnly ? "Thư mục trống." : "Nhấn + để thêm tệp hoặc tạo thư mục.") : "Không tìm thấy tệp.")
                    .font(.footnote).foregroundStyle(.secondary).listRowSeparator(.hidden)
            }
        }.listStyle(.plain).refreshable { reload() }.scrollDismissesKeyboard(.interactively)
    }

    private func row(_ url: URL) -> some View {
        let folder = url.hasDirectoryPath
        let metadata = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let size = ByteCountFormatter.string(fromByteCount: Int64(metadata?.fileSize ?? 0), countStyle: .file)
        let date = metadata?.contentModificationDate?.formatted(date: .numeric, time: .shortened) ?? ""
        return HStack(spacing: 9) {
            Button {
                if choosing {
                    if path.isEmpty && managed(url) { return }
                    if !chosen.insert(url).inserted { chosen.remove(url) }
                } else if folder {
                    path.append(url); reset()
                } else if pickingProject && package(url) && !busy { prepare(url) }
                else if !readOnly && (KoraInspection.archive(url) || !QLPreviewController.canPreview(url as NSURL)) {
                    inspection = KoraInspection(url: url)
                } else { preview = url }
            } label: {
                HStack(spacing: 9) {
                    if choosing && !(path.isEmpty && managed(url)) { Image(systemName: chosen.contains(url) ? "checkmark.circle.fill" : "circle").foregroundStyle(.tint) }
                    Image(systemName: folder ? "folder.fill" : (package(url) ? "app.fill" : "doc.fill"))
                        .font(.system(size: 25)).foregroundStyle(folder ? Color.cyan : Color.accentColor).frame(width: 31)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(titleForFile(url)).font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.middle)
                        Text(folder ? date : size + " · " + date).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }.frame(minHeight: 36).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if !choosing {
                if pickingProject && package(url) && !folder {
                    Button("Nhập") { prepare(url) }.buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(busy)
                } else if folder {
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                } else {
                    if package(url) && !readOnly {
                        Button("Nhập") { prepare(url) }.buttonStyle(.bordered).buttonBorderShape(.capsule).disabled(busy)
                    }
                    if !readOnly { Menu { options(url) } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44) } }
                }
            }
        }.contextMenu { if !choosing && !readOnly && !pickingProject && !(path.isEmpty && managed(url)) { options(url) } }
    }

    @ViewBuilder private func options(_ url: URL) -> some View {
        if !url.hasDirectoryPath {
            Button(KoraInspection.archive(url) ? "Phân tích và giải nén" : "Phân tích tệp", systemImage: "doc.text.magnifyingglass") {
                inspection = KoraInspection(url: url)
            }
        }
        if package(url) && !url.hasDirectoryPath {
            Button("Nhập để ký", systemImage: "signature") { prepare(url) }.disabled(busy)
        }
        if !url.hasDirectoryPath {
            if KoraFileAction.text(url) {
                Button("Soạn thảo", systemImage: "square.and.pencil") { action = KoraFileAction(.edit, current, [url]) }
                Button("Đọc và đánh dấu", systemImage: "book") { action = KoraFileAction(.read, current, [url]) }
            }
            if KoraFileAction.media(url) {
                Button("Phát và chỉnh tốc độ", systemImage: "play.circle") { action = KoraFileAction(.media, current, [url]) }
            }
            Button("Xem HEX và SHA-256", systemImage: "number") { action = KoraFileAction(.inspect, current, [url]) }
        }
        Button("Tạo ZIP", systemImage: "archivebox") { action = KoraFileAction(.pack, current, [url]) }
        Button("Đổi tên", systemImage: "pencil") { rename = url; name = url.lastPathComponent; editPrompt = true }
        Button("Di chuyển", systemImage: "folder") { copying = false; moving = [url] }
        Button("Sao chép", systemImage: "doc.on.doc") { copying = true; moving = [url] }
        ShareLink(item: url) { Label("Chia sẻ", systemImage: "square.and.arrow.up") }
        Button("Xóa", systemImage: "trash", role: .destructive) { removing = url }
    }

    private func reset() { search = ""; chosen.removeAll(); choosing = false; reload() }
    private func external(_ url: URL) {
        guard let destination = url.toSharedDocumentsURL() else { errorText = "Không mở được thư mục."; return }
        openURL(destination) { ok in if !ok { errorText = "Hãy mở ứng dụng Tệp và chọn KORA." } }
    }
    private func reload() {
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: root.appendingPathComponent("KORA Files", isDirectory: true), withIntermediateDirectories: true)
            let list = try fm.contentsOfDirectory(at: current, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey, .fileSizeKey], options: readOnly ? [.skipsHiddenFiles] : [])
            files = list.filter { item in
                if path.isEmpty && item.lastPathComponent.hasPrefix(".") && item.hasDirectoryPath { return false }
                if path.isEmpty && ["archives", "certificates", "inbox"].contains(item.lastPathComponent.lowercased()) { return false }
                return (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false
            }.sorted { lhs, rhs in
                if lhs.hasDirectoryPath != rhs.hasDirectoryPath { return lhs.hasDirectoryPath }
                if largeFirst && !lhs.hasDirectoryPath {
                    let left = (try? lhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    let right = (try? rhs.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    if left != right { return left > right }
                }
                if newest {
                    let l = try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                    let r = try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                    if l != r { return (l ?? .distantPast) > (r ?? .distantPast) }
                }
                return lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
            }
            chosen.formIntersection(files)
        } catch { files = []; errorText = error.localizedDescription }
    }
    private func saveName() {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.hasPrefix("."), !value.contains("/"), !value.contains(":") else { errorText = "Tên không hợp lệ."; return }
        let dest = current.appendingPathComponent(value)
        do {
            if let old = rename { try FileManager.default.moveItem(at: old, to: dest) }
            else { try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false) }
            reload()
        } catch { errorText = error.localizedDescription }
    }
    private func paste(_ items: [URL]) {
        guard !busy else { return }
        let folder = current, copy = copying, base = root
        busy = true
        Task { @MainActor in
            defer { busy = false; reload() }
            do {
                try await Task.detached(priority: .userInitiated) {
                    try KoraFileRules.apply(items.map { ($0, $0.lastPathComponent) }, to: folder, root: base, copy: copy)
                }.value
                moving = []
            } catch { errorText = error.localizedDescription }
        }
    }

    private func receive(_ urls: [URL], selectionBatch: KoraFileSelection? = nil) {
        let target = selectionBatch == nil ? current : root
        busy = true
        Task {
            defer {
                withExtendedLifetime(selectionBatch) {}
                busy = false
                reload()
            }
            do {
                let (saved, failures) = try await Task.detached(priority: .userInitiated) { () throws -> ([URL], [String]) in
                    let fm = FileManager.default
                    try fm.createDirectory(at: target, withIntermediateDirectories: true)
                    var output: [URL] = []
                    var failures: [String] = []
                    func copyFile(_ url: URL) throws {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        var issue: NSError?
                        var result: Result<URL, Error>?
                        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &issue) { readable in
                            result = Result {
                                let info = try readable.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                                guard info.isRegularFile == true, info.isSymbolicLink != true else { throw CocoaError(.fileReadUnsupportedScheme) }
                                var dest = target.appendingPathComponent(url.lastPathComponent)
                                if readable.resolvingSymlinksInPath().standardizedFileURL == dest.resolvingSymlinksInPath().standardizedFileURL { return dest }
                                let stem = url.deletingPathExtension().lastPathComponent
                                let ext = url.pathExtension
                                var index = 1
                                while fm.fileExists(atPath: dest.path) {
                                    let suffix = ext.isEmpty ? "" : "." + ext
                                    dest = target.appendingPathComponent(stem + " (\(index))" + suffix)
                                    index += 1
                                }
                                try fm.copyItem(at: readable, to: dest)
                                return dest
                            }
                        }
                        if let issue { throw issue }
                        guard let result else { throw CocoaError(.fileReadUnknown) }
                        output.append(try result.get())
                    }
                    for url in urls {
                        do { try copyFile(url) }
                        catch { failures.append(url.lastPathComponent + " – " + error.localizedDescription) }
                    }
                    return (output, failures)
                }.value
                reset()
                if !failures.isEmpty {
                    errorText = "Đã nhập \(saved.count)/\(urls.count) tệp. Không thể nhập:\n" + failures.prefix(4).joined(separator: "\n")
                    return
                }
                if saved.count == 1, let file = saved.first, current == target,
                   selectionBatch != nil || KoraInspection.archive(file) {
                    inspection = KoraInspection(url: file)
                }
            } catch { errorText = error.localizedDescription }
        }
    }

    private func prepare(_ url: URL) {
        DownloadManager.shared.enqueueLocalImports([url])
        selection = .projects
    }
}

private struct KoraHomePicker: UIViewControllerRepresentable {
    let completion: ([URL]) -> Void

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let completion: ([URL]) -> Void
        init(_ completion: @escaping ([URL]) -> Void) { self.completion = completion }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            completion(urls)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { completion([]) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(completion) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.data, .zip, .item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

private struct KoraFileShare: UIViewControllerRepresentable {
    let items: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

enum KoraSeason: String, CaseIterable {
    case sakura, aurora, stars, neon, classic

    var title: String {
        switch self {
        case .sakura: return "Hoa đào"
        case .aurora: return "Cực quang"
        case .stars: return "Đêm sao"
        case .neon: return "Neon"
        case .classic: return "Giao diện gốc"
        }
    }
    var symbol: String {
        switch self {
        case .sakura: return "camera.macro"
        case .aurora: return "mountain.2.fill"
        case .stars: return "moon.stars.fill"
        case .neon: return "sparkles"
        case .classic: return "paintpalette"
        }
    }
    func accent(_ dark: Bool) -> Color {
        switch self {
        case .sakura: return dark ? Color(red: 1, green: 0.62, blue: 0.76) : Color(red: 0.78, green: 0.16, blue: 0.40)
        case .aurora: return dark ? .mint : Color(red: 0.02, green: 0.44, blue: 0.52)
        case .stars: return dark ? Color(red: 0.74, green: 0.68, blue: 1) : .indigo
        case .neon: return dark ? Color(red: 0.45, green: 0.95, blue: 1) : Color(red: 0.36, green: 0.10, blue: 0.72)
        case .classic: return .blue
        }
    }
    func colors(_ second: Bool) -> [Color] {
        switch self {
        case .sakura:
            return second ? [Color(red:0.93,green:0.52,blue:0.66), Color(red:0.72,green:0.24,blue:0.45)] :
                [Color(red:1.00,green:0.66,blue:0.78), Color(red:0.83,green:0.34,blue:0.55)]
        case .aurora: return [Color(red:0.03,green:0.12,blue:0.26), second ? .indigo : Color(red:0,green:0.34,blue:0.39)]
        case .stars: return [Color(red:0.05,green:0.06,blue:0.21), Color(red:0.26,green:0.18,blue:0.5)]
        case .neon:
            return second ? [Color(red:0.06,green:0.03,blue:0.16), Color(red:0.42,green:0.10,blue:0.62)] :
                [Color(red:0.03,green:0.14,blue:0.24), Color(red:0.05,green:0.52,blue:0.70)]
        case .classic: return [Color.gray, Color.gray]
        }
    }
}

struct KoraSky: View {
    let season: KoraSeason
    var second = false
    var body: some View {
        LinearGradient(colors: season.colors(second), startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

// Một lớp trong suốt dùng chung, không nhận chạm, vẽ hiệu ứng nền cho từng giao diện.
private struct KoraCelestialLayer: View {
    let season: KoraSeason
    @AppStorage("Kora.motion") private var motion = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if motion && !reduce && phase == .active {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { tick in
                Canvas { context, size in
                    let w = Double(size.width)
                    let h = Double(size.height)
                    guard w > 1, h > 1 else { return }
                    let t = tick.date.timeIntervalSinceReferenceDate
                    let dark = scheme == .dark
                    switch season {
                    case .aurora:
                        ribbons(&context, w, h, t, dark)
                        lights(&context, w, h, t, dark)
                    case .stars:
                        meteors(&context, w, h, t, dark)
                        lights(&context, w, h, t, dark)
                    case .sakura:
                        petals(&context, w, h, t, dark)
                        lights(&context, w, h, t, dark)
                    case .neon:
                        glow(&context, w, h, t, dark)
                    case .classic:
                        break
                    }
                }
            }
        }
    }

    private func ribbons(_ ctx: inout GraphicsContext, _ w: Double, _ h: Double, _ t: Double, _ dark: Bool) {
        let colors: [Color] = dark ? [.mint, .cyan, .purple] : [.teal, .blue, .indigo]
        for i in 0..<3 {
            let k = Double(i)
            let base = h * (0.19 + 0.30 * k + 0.07 * sin(t * 0.29 + k))
            let span = h * 0.27
            var path = Path()
            path.move(to: CGPoint(x: 0, y: base - span))
            for step in 0...60 {
                let u = Double(step) / 60
                let swell = 0.085 * sin(4.6 * u + t * 0.52 + k * 2)
                let ripple = 0.026 * cos(10 * u - t * 0.69 + k)
                path.addLine(to: CGPoint(x: w * u, y: base + h * (swell + ripple)))
            }
            path.addLine(to: CGPoint(x: w, y: base - span))
            path.closeSubpath()
            let tint = colors[i]
            let opacity = dark ? 0.21 : 0.12
            let gradient = Gradient(colors: [tint.opacity(0), tint.opacity(opacity * 0.32), tint.opacity(opacity)])
            let start = CGPoint(x: 0, y: base - span)
            let end = CGPoint(x: 0, y: base + h * 0.08)
            ctx.fill(path, with: .linearGradient(gradient, startPoint: start, endPoint: end))
        }
    }

    private func lights(_ ctx: inout GraphicsContext, _ w: Double, _ h: Double, _ t: Double, _ dark: Bool) {
        let stars = season == .stars
        let count = Int(min(125.0, w * h / (stars ? 4700.0 : 9500.0)))
        let tint: Color
        if dark {
            tint = .white
        } else if stars {
            tint = .indigo
        } else if season == .sakura {
            tint = Color(red: 0.86, green: 0.42, blue: 0.58)
        } else {
            tint = .teal
        }
        for i in 0..<count {
            let n = Double(i + 1)
            let x = (n * 0.618034).truncatingRemainder(dividingBy: 1) * w
            let y = (n * 0.414214).truncatingRemainder(dividingBy: 1) * h
            let pulse = 0.5 + 0.5 * sin(t * (1.1 + 0.45 * cos(n)) + n * 5)
            let alpha = (0.16 + 0.55 * pulse) * (dark ? 1.0 : 0.62)
            let r = 0.65 + pulse * (i.isMultiple(of: 4) ? 1.05 : 0.45)
            let point = CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r)
            ctx.fill(Path(ellipseIn: point), with: .color(tint.opacity(alpha)))
            if stars && i.isMultiple(of: 8) {
                let length = r * 3.2
                var cross = Path()
                cross.move(to: CGPoint(x: x-length, y: y))
                cross.addLine(to: CGPoint(x: x+length, y: y))
                cross.move(to: CGPoint(x: x, y: y-length))
                cross.addLine(to: CGPoint(x: x, y: y+length))
                ctx.stroke(cross, with: .color(tint.opacity(alpha * 0.72)), lineWidth: 0.9)
            }
        }
    }

    private func meteors(_ ctx: inout GraphicsContext, _ w: Double, _ h: Double, _ t: Double, _ dark: Bool) {
        let tint: Color = dark ? .white : .indigo
        for i in 0..<3 {
            let n = Double(i)
            let progress = (t / 7.8 + n / 3).truncatingRemainder(dividingBy: 1) * 4.2
            guard progress < 1 else { continue }
            let x = (w + 140) * progress - 12
            let y = h * (0.07 + n * 0.29 + progress * 0.24)
            let head = CGPoint(x: x, y: y)
            let tail = CGPoint(x: x-96, y: y - 96 * 0.24 * h / (w + 140))
            var trail = Path()
            trail.move(to: tail)
            trail.addLine(to: head)
            let gradient = Gradient(colors: [tint.opacity(0), tint.opacity(dark ? 0.81 : 0.48)])
            ctx.stroke(trail, with: .linearGradient(gradient, startPoint: tail, endPoint: head), lineWidth: 1.5)
            let dot = CGRect(x: x-1.8, y: y-1.8, width: 3.6, height: 3.6)
            ctx.fill(Path(ellipseIn: dot), with: .color(tint.opacity(0.8)))
        }
    }

    /// Cánh hoa đào rơi, chao lượn và tự xoay.
    private func petals(_ ctx: inout GraphicsContext, _ w: Double, _ h: Double, _ t: Double, _ dark: Bool) {
        let tint: Color = dark ? Color(red: 1, green: 0.72, blue: 0.83) : Color(red: 0.93, green: 0.42, blue: 0.60)
        let count = Int(min(34.0, max(12.0, w * h / 26000.0)))
        for i in 0..<count {
            let n = Double(i + 1)
            let speed = 15.0 + (n * 11.31).truncatingRemainder(dividingBy: 22)
            let offset = (n * 0.6180339).truncatingRemainder(dividingBy: 1)
            let drift = 26 * sin(t * 0.5 + n * 1.7)
            let x = offset * (w + 40) - 20 + drift
            let y = (t * speed + n * 97.3).truncatingRemainder(dividingBy: h + 40) - 20
            let depth = (n * 0.371).truncatingRemainder(dividingBy: 1)
            let scale = 3.0 + depth * 3.4
            var petal = ctx
            petal.translateBy(x: x, y: y)
            petal.rotate(by: .radians(t * 0.7 + n * 2.1))
            var path = Path()
            path.move(to: .zero)
            path.addQuadCurve(to: CGPoint(x: 0, y: scale * 1.55), control: CGPoint(x: scale * 1.15, y: scale * 0.78))
            path.addQuadCurve(to: .zero, control: CGPoint(x: -scale * 1.15, y: scale * 0.78))
            let alpha = (0.30 + depth * 0.42) * (dark ? 1.0 : 0.66)
            petal.fill(path, with: .color(tint.opacity(alpha)))
        }
    }

    /// Đốm sáng neon trôi lên, có quầng.
    private func glow(_ ctx: inout GraphicsContext, _ w: Double, _ h: Double, _ t: Double, _ dark: Bool) {
        let palette: [Color] = dark
            ? [.cyan, Color(red: 0.66, green: 0.55, blue: 1), Color(red: 1, green: 0.55, blue: 0.86)]
            : [Color(red: 0.10, green: 0.55, blue: 0.85), Color(red: 0.45, green: 0.25, blue: 0.85), Color(red: 0.85, green: 0.35, blue: 0.65)]
        let count = Int(min(46.0, max(16.0, w * h / 17000.0)))
        for i in 0..<count {
            let n = Double(i + 1)
            let speed = 6.0 + (n * 7.17).truncatingRemainder(dividingBy: 12)
            let offset = (n * 0.6180339).truncatingRemainder(dividingBy: 1)
            let x = offset * w + 18 * sin(t * 0.24 + n * 1.3)
            let y = h - ((t * speed + n * 71.7).truncatingRemainder(dividingBy: h + 60))
            let depth = (n * 0.379).truncatingRemainder(dividingBy: 1)
            let r = 3.0 + depth * 9.0
            let pulse = 0.55 + 0.45 * sin(t * 1.2 + n)
            let alpha = (0.14 + 0.30 * pulse) * (dark ? 1.0 : 0.55)
            let tint = palette[i % palette.count]
            let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
            let gradient = Gradient(colors: [tint.opacity(alpha), tint.opacity(alpha * 0.35), tint.opacity(0)])
            ctx.fill(Path(ellipseIn: rect), with: .radialGradient(gradient, center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
    }
}

struct KoraSeasonButton: ButtonStyle {
    @AppStorage("Kora.season.v2") private var season = KoraSeason.sakura
    var second = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 5)
            .frame(minHeight: 44)
            .foregroundStyle(season == .classic ? Color.blue : Color.white)
            .background {
                if season == .classic { Color.blue.opacity(0.10) }
                else { KoraSky(season: season, second: second) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.68 : 1)
    }
}

struct KoraSeasonSettings: View {
    @AppStorage("Kora.season.v2") private var season = KoraSeason.sakura
    @AppStorage("Kora.motion") private var motion = true
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Section {
            if season != .classic {
                Label(season.title, systemImage: season.symbol)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background { KoraSky(season: season) }
                    .listRowInsets(EdgeInsets())
            }
            Picker("Giao diện", selection: $season) {
                ForEach(KoraSeason.allCases, id: \.rawValue) { item in
                    Label(item.title, systemImage: item.symbol).tag(item)
                }
            }.pickerStyle(.menu)
            if season != .classic {
                Toggle("Hiệu ứng động", isOn: $motion).disabled(reduce)
                if reduce { Text("iPhone đang bật Giảm chuyển động.").font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}


private final class KoraStreamDownload: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let report: @Sendable (Int64, Int64) -> Void
    private var output: FileHandle?
    private var response: HTTPURLResponse?
    private var failure: Error?
    private var written: Int64 = 0
    private var lastUpdate: TimeInterval = 0
    private var continuation: CheckedContinuation<(URL, HTTPURLResponse), Error>?

    private let stateLock = NSLock()
    private weak var network: URLSessionDataTask?
    private var isPaused = false

    func setPaused(_ value: Bool) {
        stateLock.lock()
        defer { stateLock.unlock() }
        guard isPaused != value else { return }
        isPaused = value
        if value { network?.suspend() } else { network?.resume() }
    }

    private func begin(_ task: URLSessionDataTask) {
        stateLock.lock()
        defer { stateLock.unlock() }
        network = task
        if !isPaused { task.resume() }
    }

    init(report: @escaping @Sendable (Int64, Int64) -> Void) { self.report = report }

    // Each request has its own serial delegate queue. Stream to disk even without Content-Length.
    func fetch(_ url: URL) async throws -> (URL, HTTPURLResponse) {
        let config = URLSessionConfiguration.ephemeral
        config.allowsCellularAccess = true
        config.allowsExpensiveNetworkAccess = true
        config.allowsConstrainedNetworkAccess = true
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 86400
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: url)
        request.timeoutInterval = 90
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { pending in
                self.continuation = pending
                if Task.isCancelled {
                    self.continuation = nil
                    pending.resume(throwing: CancellationError())
                } else {
                    self.begin(task)
                }
            }
        }, onCancel: { task.cancel() })
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme?.lowercased() == "https", url.user == nil, url.password == nil else {
            completionHandler(nil); return
        }
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        do {
            guard let http = response as? HTTPURLResponse, http.url?.scheme?.lowercased() == "https" else {
                throw KoraLinkFile.Failure("Không nhận được phản hồi HTTPS.")
            }
            switch http.statusCode {
            case 200: break
            case 401, 403: throw KoraLinkFile.Failure("Link cần quyền truy cập hoặc đã hết hạn. Hãy lấy link mới.", page: true)
            case 404, 410: throw KoraLinkFile.Failure("Không tìm thấy tệp hoặc link đã hết hạn.")
            case 429: throw KoraLinkFile.Failure("Máy chủ giới hạn lượt tải. Hãy thử lại sau.")
            default: throw KoraLinkFile.Failure("Máy chủ trả về HTTP \(http.statusCode). Hãy kiểm tra link.", page: true)
            }
            if http.expectedContentLength > 0,
               let free = try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
               free < http.expectedContentLength {
                throw KoraLinkFile.Failure("Không đủ dung lượng để tải tệp. Hãy giải phóng bộ nhớ.")
            }
            guard FileManager.default.createFile(atPath: temp.path, contents: nil) else {
                throw KoraLinkFile.Failure("Không tạo được tệp. Hãy kiểm tra dung lượng trống.")
            }
            output = try FileHandle(forWritingTo: temp)
            self.response = http
            report(0, http.expectedContentLength)
            completionHandler(.allow)
        } catch {
            failure = error
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard failure == nil, let output, let response else { return }
        do {
            try output.write(contentsOf: data)
            written += Int64(data.count)
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastUpdate >= 0.2 || written == Int64(data.count) {
                lastUpdate = now
                report(written, response.expectedContentLength)
            }
        } catch {
            failure = error
            dataTask.cancel()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let pending = continuation else { return }
        continuation = nil
        do {
            try output?.close()
            if let cause = failure ?? error { throw cause }
            guard let response, written > 0 else { throw KoraLinkFile.Failure("Máy chủ không gửi dữ liệu.", page: true) }
            if response.expectedContentLength > 0, response.value(forHTTPHeaderField: "Content-Encoding") == nil, response.expectedContentLength != written {
                throw KoraLinkFile.Failure("Tệp chưa tải đủ dữ liệu. Hãy thử lại.")
            }
            pending.resume(returning: (temp, response))
        } catch {
            try? FileManager.default.removeItem(at: temp)
            pending.resume(throwing: error)
        }
    }
}

enum KoraLinkFile {
    static func parse(_ text: String) -> URL? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        for mark in ["\u{200B}", "\u{FEFF}", "\u{2060}"] { s = s.replacingOccurrences(of: mark, with: "") }
        if s.isEmpty { return nil }
        if (!s.contains("://") || s.contains(where: { $0.isWhitespace }) || !s.lowercased().hasPrefix("http")), let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let found = detector.matches(in: s, range: NSRange(s.startIndex..., in: s))
            if found.count > 1 { return nil }
            if let hit = found.first, let range = Range(hit.range, in: s) {
                let candidate = String(s[range])
                if hit.range.location > 0 || !s.contains(" ") || candidate.lowercased().hasSuffix(".ipa") || candidate.lowercased().hasSuffix(".tipa") {
                    s = candidate
                }
            }
        }
        if !s.contains("://") { s = "https://" + s }
        s = s.replacingOccurrences(of: " ", with: "%20")
        guard var parts = URLComponents(string: s),
              let host = parts.host, !host.isEmpty, (host.contains(".") || host.contains(":") || host == "localhost"), parts.user == nil, parts.password == nil,
              ["https", "http"].contains(parts.scheme?.lowercased() ?? "") else { return nil }
        parts.scheme = "https"
        parts.fragment = nil
        return parts.url
    }

    static func save(_ temp: URL, response: HTTPURLResponse, source: URL, folder: URL) throws -> URL {
        let handle = try FileHandle(forReadingFrom: temp)
        defer { try? handle.close() }
        let bytes = try handle.read(upToCount: 65536) ?? Data()
        guard !bytes.isEmpty else { throw Failure("Tệp tải về trống. Hãy kiểm tra lại link.") }
        let zip = bytes.starts(with: [80,75,3,4])
        let prefix = String(decoding: bytes.prefix(512), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !zip && (response.mimeType == "text/html" || response.mimeType == "application/xhtml+xml" || prefix.hasPrefix("<!doctype html") || prefix.hasPrefix("<html")) {
            throw Failure("Đây là trang web. Mở trang và lấy đường dẫn tải trực tiếp đến tệp.", page: true)
        }
        let candidates = [response.suggestedFilename, response.url?.lastPathComponent, source.lastPathComponent].compactMap { $0 }
        var name = candidates.first { !$0.isEmpty && !$0.hasPrefix(".") && !$0.contains("/") && !$0.contains("\\") } ?? "KORA"
        let package = candidates.contains { ["ipa","tipa"].contains(($0 as NSString).pathExtension.lowercased()) }
        if package && !zip { throw Failure("Máy chủ không trả về IPA. Hãy kiểm tra link hoặc quyền tải.", page: true) }
        let looksLikeApp = zip && bytes.range(of: Data("Payload/".utf8)) != nil && bytes.range(of: Data(".app/".utf8)) != nil
        if package || looksLikeApp {
            if !["ipa","tipa"].contains((name as NSString).pathExtension.lowercased()) {
                name = (name as NSString).deletingPathExtension + ".ipa"
            }
        }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let ext = (name as NSString).pathExtension
        let stem = String((name as NSString).deletingPathExtension.prefix(55))
        guard ext.utf8.count < 25, !stem.isEmpty else { throw Failure("Tên tệp do máy chủ gửi không hợp lệ.") }
        for i in 0..<1000 {
            let suffix = i == 0 ? "" : " (\(i))"
            let url = folder.appendingPathComponent(stem + suffix + (ext.isEmpty ? "" : "." + ext))
            if fm.fileExists(atPath: url.path) { continue }
            try fm.moveItem(at: temp, to: url)
            return url
        }
        throw Failure("Có quá nhiều tệp trùng tên.")
    }
    struct Failure: LocalizedError {
        let message: String
        let page: Bool
        init(_ message: String, page: Bool = false) { self.message = message; self.page = page }
        var errorDescription: String? { message }
    }
}

struct KoraLinkSheet: View {
    let folder: URL
    let onSaved: (URL, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var importing: Bool
    @State private var active: Task<Void, Never>?
    @State private var received: Int64 = 0
    @State private var expected: Int64 = -1
    @State private var message = ""
    @State private var page: URL?
    @State private var token = UUID()
    @State private var connected = false
    @State private var since = Date()
    @State private var stalled = false
    @State private var paused = false
    @State private var pauseTime: Date?
    @State private var stream: KoraStreamDownload?

    init(folder: URL, autoImport: Bool, onSaved: @escaping (URL, Bool) -> Void) {
        self.folder = folder
        self.onSaved = onSaved
        _importing = State(initialValue: autoImport)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Dán link hoặc tin nhắn có link", text: $input, axis: .vertical)
                        .lineLimit(1...4).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    HStack {
                        PasteButton(payloadType: String.self) { values in input = values.first ?? "" }
                        Spacer()
                        Button("Xóa") { input = "" }.buttonStyle(.borderless).disabled(input.isEmpty)
                    }
                    KoraLinkTools(text: $input)
                    Toggle("Tự nhập IPA sau khi tải", isOn: $importing)
                } footer: { Text("Lưu tại \(folder.lastPathComponent) · Tải qua HTTPS") }
                .disabled(active != nil)
                if active != nil {
                    Section {
                        if received == 0 {
                            HStack {
                                ProgressView()
                                Text(connected ? "Đang chờ dữ liệu" : "Đang kết nối máy chủ")
                                Spacer()
                                Text(since, style: .timer).monospacedDigit().fixedSize()
                            }
                        } else if expected > 0 {
                            ProgressView(value: min(1.0, Double(received) / Double(expected)))
                            Text("\(Int(min(100.0, 100 * Double(received) / Double(expected))))% · " + ByteCountFormatter.string(fromByteCount: received, countStyle: .file))
                        } else {
                            ProgressView("Đang tải · " + ByteCountFormatter.string(fromByteCount: received, countStyle: .file))
                        }
                        if received > 0 {
                            TimelineView(.periodic(from: since, by: 1)) { tick in
                                let rate = Double(received) / max(1, (pauseTime ?? tick.date).timeIntervalSince(since))
                                Text("Tốc độ trung bình · " + ByteCountFormatter.string(fromByteCount: Int64(rate), countStyle: .file) + "/giây")
                                    .font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        Button(paused ? "Tiếp tục" : "Tạm dừng") {
                            if let pauseTime { since = since.addingTimeInterval(Date().timeIntervalSince(pauseTime)) }
                            paused.toggle()
                            pauseTime = paused ? Date() : nil
                            stream?.setPaused(paused)
                        }.disabled(stream == nil)
                        Button("Hủy tải", role: .cancel) { active?.cancel() }
                    }
                } else {
                    if !message.isEmpty {
                        Section {
                            Text(message).font(.subheadline)
                            if let page { Link("Mở trang web", destination: page) }
                        }
                    }
                    Button { start() } label: {
                        Label("Tải về", systemImage: "arrow.down.circle.fill").frame(maxWidth: .infinity)
                    }.disabled(input.isEmpty)
                }
            }
            .navigationTitle("Tải từ link").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }.disabled(active != nil)
                }
            }
            .onChange(of: input) { _ in page = nil; message = "" }
        }
        .interactiveDismissDisabled(active != nil)
        .onDisappear { active?.cancel() }
    }

    @MainActor private func start() {
        guard active == nil else { return }
        guard let source = KoraLinkFile.parse(input) else {
            message = "Hãy dán một đường dẫn tải hợp lệ."; return
        }
        message = ""; page = nil; received = 0; expected = -1
        let id = UUID()
        token = id
        since = Date(); connected = false; stalled = false
        active = Task { @MainActor in
            let watchdog = Task { @MainActor in
                var previous: Int64 = 0
                var ticks = 0
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    guard token == id else { return }
                    if paused { ticks = 0; continue }
                    if received > previous { previous = received; ticks = 0 }
                    else { ticks += 1 }
                    if ticks >= (received > 0 ? 95 : 35) { stalled = true; active?.cancel(); return }
                }
            }
            defer { watchdog.cancel(); active = nil; token = UUID(); paused = false; pauseTime = nil; stream = nil }
            let observer = KoraStreamDownload { bytes, total in
                Task { @MainActor in
                    guard token == id else { return }
                    connected = true; received = bytes; expected = total
                }
            }
            do {
                stream = observer
                let (temp, http) = try await observer.fetch(source)
                defer { try? FileManager.default.removeItem(at: temp) }
                try Task.checkCancellation()
                let saved = try KoraLinkFile.save(temp, response: http, source: source, folder: folder)
                onSaved(saved, importing && ["ipa","tipa"].contains(saved.pathExtension.lowercased()))
                dismiss()
            } catch let issue as KoraLinkFile.Failure {
                message = issue.message
                if issue.page { page = source }
            } catch {
                if stalled || (error as? URLError)?.code == .timedOut {
                    message = received == 0 ? "Máy chủ không gửi dữ liệu. Thử lại hoặc mở link trong trình duyệt." : "Kết nối bị gián đoạn. Hãy thử lại."
                    page = source
                } else if Task.isCancelled { message = "Đã hủy tải." }
                else { message = "Tải không thành công. " + error.localizedDescription; page = source }
            }
        }
    }
}
