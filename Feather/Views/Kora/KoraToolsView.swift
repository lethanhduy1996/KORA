//
//  KoraToolsView.swift
//  KORA
//
//  Công cụ: tải IPA từ link http/https, xem dung lượng, dọn bộ nhớ đệm,
//  chia sẻ thư mục KORA ra Files.
//

import SwiftUI
import Combine
import NimbleExtensions

@MainActor
final class KoraStorageModel: ObservableObject {
    @Published var dataSize: Int64 = 0
    @Published var cacheSize: Int64 = 0
    @Published var freeSpace: Int64 = 0

    init() {
        refresh()
    }

    func refresh() {
        freeSpace = KoraStorageModel.available()
        Task {
            let data = await Task.detached(priority: .utility) {
                KoraStorageModel.size(of: URL.documentsDirectory)
            }.value
            let cache = await Task.detached(priority: .utility) {
                KoraStorageModel.size(of: FileManager.default.temporaryDirectory)
            }.value
            self.dataSize = data
            self.cacheSize = cache
        }
    }

    func clearCache() {
        let manager = FileManager.default
        let temp = manager.temporaryDirectory
        if let items = try? manager.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent != "FeatherDownloads" {
                try? manager.removeItem(at: item)
            }
        }
        refresh()
    }

    nonisolated static func available() -> Int64 {
        let values = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    nonisolated static func size(of url: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles],
            errorHandler: nil
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: Set(keys))
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total
    }
}

private struct KoraDownloadRow: View {
    let item: Download

    @State private var progress: Double = 0
    @State private var bytesDownloaded: Int64 = 0
    @State private var totalBytes: Int64 = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.fileName)
                .font(.footnote)
                .lineLimit(1)

            if totalBytes > 0 {
                ProgressView(value: max(0, min(1, progress)))
                Text(verbatim: "\(KoraFormat.bytes(bytesDownloaded)) / \(KoraFormat.bytes(totalBytes))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView()
                Text(verbatim: KoraFormat.bytes(bytesDownloaded))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .onReceive(item.$progress) { self.progress = $0 }
        .onReceive(item.$bytesDownloaded) { self.bytesDownloaded = $0 }
        .onReceive(item.$totalBytes) { self.totalBytes = $0 }
    }
}

@MainActor
struct KoraToolsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var downloads = DownloadManager.shared
    @StateObject private var storage = KoraStorageModel()
    @State private var link = ""
    @State private var note: String?
    @State private var sharing = false
    @State private var advancedDownload = false

    var body: some View {
        NavigationStack {
            List {
                downloadSection
                storageSection
                actionSection
            }
            .navigationTitle(.localized("Tools"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.localized("Done")) { dismiss() }
                }
            }
            .task { storage.refresh() }
            .sheet(isPresented: $advancedDownload) {
                KoraLinkSheet(folder: URL.documentsDirectory.appendingPathComponent("KORA Files", isDirectory: true), autoImport: true) { file, auto in
                    if auto { downloads.enqueueLocalImports([file]) }
                }
            }
            .sheet(isPresented: $sharing) {
                KoraShareSheet(items: [URL.documentsDirectory])
            }
            .alert("KORA", isPresented: noteBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(note ?? "")
            }
        }
    }

    private var noteBinding: Binding<Bool> {
        Binding(
            get: { note != nil },
            set: { value in if !value { note = nil } }
        )
    }

    // MARK: - Tải từ link

    private var downloadSection: some View {
        Section {
            TextField("https://example.com/app.ipa", text: $link)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)

            Button {
                startDownload()
            } label: {
                Label(.localized("Download"), systemImage: "arrow.down.circle.fill")
            }
            .disabled(link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button { advancedDownload = true } label: {
                Label("Tải bằng QR và dấu trang", systemImage: "qrcode.viewfinder")
            }
            ForEach(downloads.downloads) { item in
                KoraDownloadRow(item: item)
            }
        } header: {
            Text(.localized("Download IPA from link"))
        } footer: {
            Text(.localized("Link must start with http:// or https:// and point to a .ipa file. KORA downloads it, then imports it into the library automatically."))
        }
    }

    private func startDownload() {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let url = URL(string: trimmed),
            let scheme = url.scheme?.lowercased(),
            ["http", "https"].contains(scheme),
            url.host?.isEmpty == false
        else {
            note = String.localized("Link must start with http:// or https://")
            return
        }
        _ = downloads.startDownload(from: url)
        link = ""
        note = String.localized("Added to the download list.")
    }

    // MARK: - Dung lượng

    private var storageSection: some View {
        Section {
            row(.localized("Free space"), KoraFormat.bytes(storage.freeSpace))
            row(.localized("KORA data"), KoraFormat.bytes(storage.dataSize))
            row(.localized("Cache"), KoraFormat.bytes(storage.cacheSize))
        } header: {
            Text(.localized("Storage"))
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.subheadline)
    }

    // MARK: - Thao tác

    private var actionSection: some View {
        Section {
            Button {
                storage.clearCache()
                note = String.localized("Cache cleared")
            } label: {
                Label(.localized("Clear cache"), systemImage: "trash")
            }

            Button {
                sharing = true
            } label: {
                Label(.localized("Share KORA folder"), systemImage: "folder.badge.gearshape")
            }

            Button {
                storage.refresh()
            } label: {
                Label(.localized("Refresh"), systemImage: "arrow.clockwise")
            }
        } header: {
            Text(.localized("Actions"))
        }
    }
}
