//
//  KoraImportQueue.swift
//  KORA
//
//  Hàng đợi nhập IPA: chọn nhiều tệp một lúc, nhập lần lượt,
//  theo dõi trạng thái từng tệp, thử lại tệp lỗi, dọn tệp tạm sau khi xong.
//

import Foundation
import SwiftUI
import Combine
import UIKit
import NimbleExtensions

struct KoraQueueItem: Identifiable, Equatable {
    enum Stage: Equatable {
        case waiting
        case working
        case done
        case failed(String)

        var isFinished: Bool {
            switch self {
            case .done, .failed: return true
            case .waiting, .working: return false
            }
        }
    }

    let id: String
    var name: String
    var url: URL
    var stage: Stage
}

@MainActor
final class KoraImportQueue: ObservableObject {
    static let shared = KoraImportQueue()

    @Published private(set) var items: [KoraQueueItem] = []
    @Published private(set) var busy = false
    @Published var message: String?

    private var cancelled = false

    private var folder: URL {
        let url = URL.documentsDirectory.appendingPathComponent("KORA Queue", isDirectory: true)
        try? FileManager.default.createDirectoryIfNeeded(at: url)
        return url
    }

    var waitingCount: Int {
        items.reduce(0) { result, item in
            if case .waiting = item.stage { return result + 1 }
            return result
        }
    }

    var failedCount: Int {
        items.reduce(0) { result, item in
            if case .failed = item.stage { return result + 1 }
            return result
        }
    }

    var doneCount: Int {
        items.reduce(0) { result, item in
            if case .done = item.stage { return result + 1 }
            return result
        }
    }

    var activeCount: Int { items.count - doneCount }

    // MARK: - Thêm tệp

    func add(_ urls: [URL]) {
        let packages = urls.filter { ["ipa", "tipa"].contains($0.pathExtension.lowercased()) }
        guard !packages.isEmpty else {
            message = String.localized("Only .ipa or .tipa files can be imported.")
            return
        }

        var added = 0
        for url in packages {
            let scoped = url.startAccessingSecurityScopedResource()
            let id = UUID().uuidString
            let destination = folder.appendingPathComponent("\(id)-\(url.lastPathComponent)")
            do {
                try FileManager.default.copyItem(at: url, to: destination)
                items.append(KoraQueueItem(id: id, name: url.lastPathComponent, url: destination, stage: .waiting))
                added += 1
            } catch {
                message = error.localizedDescription
            }
            if scoped { url.stopAccessingSecurityScopedResource() }
        }

        guard added > 0 else { return }
        message = String.localized("Added %lld file(s) to the queue.", arguments: added)
        start()
    }

    // MARK: - Chạy

    func start() {
        guard !busy else { return }
        cancelled = false
        busy = true
        Task { await runLoop() }
    }

    func stop() {
        cancelled = true
    }

    func retry(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        if case .failed = items[index].stage {
            items[index].stage = .waiting
            start()
        }
    }

    func retryAllFailed() {
        var changed = false
        for index in items.indices {
            if case .failed = items[index].stage {
                items[index].stage = .waiting
                changed = true
            }
        }
        if changed { start() }
    }

    func removeFinished() {
        for item in items where item.stage.isFinished {
            try? FileManager.default.removeItem(at: item.url)
        }
        items.removeAll { $0.stage.isFinished }
    }

    func clearAll() {
        stop()
        for item in items {
            try? FileManager.default.removeItem(at: item.url)
        }
        items.removeAll()
    }

    func remove(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        try? FileManager.default.removeItem(at: items[index].url)
        items.remove(at: index)
    }

    private func runLoop() async {
        while !cancelled {
            guard let index = items.firstIndex(where: { item in
                if case .waiting = item.stage { return true }
                return false
            }) else { break }

            items[index].stage = .working
            let item = items[index]
            let error = await importFile(item.url)

            if let current = items.firstIndex(where: { $0.id == item.id }) {
                if let error {
                    items[current].stage = .failed(error.localizedDescription)
                } else {
                    items[current].stage = .done
                    try? FileManager.default.removeItem(at: item.url)
                }
            }
        }

        busy = false
        if cancelled { message = String.localized("Queue stopped.") }
    }

    private func importFile(_ url: URL) async -> Error? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Error?, Never>) in
            FR.handlePackageFile(url) { error in
                continuation.resume(returning: error)
            }
        }
    }
}
