//
//  KoraImportQueueView.swift
//  KORA
//
//  Hàng đợi nhập IPA: thêm nhiều tệp, xem trạng thái từng tệp,
//  thử lại tệp lỗi, dừng hàng đợi, dọn mục đã xong.
//

import SwiftUI
import UniformTypeIdentifiers
import NimbleExtensions

@MainActor
struct KoraImportQueueView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var queue = KoraImportQueue.shared
    @State private var picking = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    summary
                }

                Section {
                    if queue.items.isEmpty {
                        Text(.localized("Queue is empty"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(queue.items) { item in
                            row(item)
                        }
                        .onDelete { offsets in
                            let ids = offsets.compactMap { index in
                                queue.items.indices.contains(index) ? queue.items[index].id : nil
                            }
                            for id in ids { queue.remove(id) }
                        }
                    }
                } header: {
                    Text(.localized("Files"))
                } footer: {
                    Text(.localized("Files are copied into KORA, imported one by one, then the temporary copy is removed."))
                }
            }
            .navigationTitle(.localized("Import queue"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.localized("Done")) { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            picking = true
                        } label: {
                            Label(.localized("Add files"), systemImage: "plus")
                        }
                        if queue.failedCount > 0 {
                            Button {
                                queue.retryAllFailed()
                            } label: {
                                Label(.localized("Retry all failed"), systemImage: "arrow.clockwise")
                            }
                        }
                        if queue.busy {
                            Button(role: .destructive) {
                                queue.stop()
                            } label: {
                                Label(.localized("Stop"), systemImage: "stop.circle")
                            }
                        }
                        if queue.items.contains(where: { $0.stage.isFinished }) {
                            Button {
                                queue.removeFinished()
                            } label: {
                                Label(.localized("Remove finished"), systemImage: "trash")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $picking) {
                KoraFilePicker(types: packageTypes) { urls in
                    queue.add(urls)
                }
            }
            .alert("KORA", isPresented: messageBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(queue.message ?? "")
            }
        }
    }

    private var packageTypes: [UTType] {
        var types: [UTType] = [.zip]
        if let ipa = UTType(filenameExtension: "ipa") { types.insert(ipa, at: 0) }
        if let tipa = UTType(filenameExtension: "tipa") { types.insert(tipa, at: 1) }
        return types
    }

    private var messageBinding: Binding<Bool> {
        Binding(
            get: { queue.message != nil },
            set: { value in if !value { queue.message = nil } }
        )
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if queue.busy {
                    ProgressView()
                }
                Text(queue.busy ? .localized("Importing…") : .localized("Idle"))
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 0)
            }
            Text(String.localized("%lld waiting · %lld done · %lld failed",
                                  arguments: queue.waitingCount, queue.doneCount, queue.failedCount))
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                picking = true
            } label: {
                Label(.localized("Add files"), systemImage: "plus.circle.fill")
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.vertical, 4)
    }

    private func row(_ item: KoraQueueItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol(for: item.stage))
                .foregroundStyle(tint(for: item.stage))
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline)
                    .lineLimit(1)
                Text(text(for: item.stage))
                    .font(.caption)
                    .foregroundStyle(tint(for: item.stage))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if case .failed = item.stage {
                Button(.localized("Retry")) { queue.retry(item.id) }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 2)
    }

    private func symbol(for stage: KoraQueueItem.Stage) -> String {
        switch stage {
        case .waiting: return "clock"
        case .working: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.triangle.fill"
        }
    }

    private func tint(for stage: KoraQueueItem.Stage) -> Color {
        switch stage {
        case .waiting: return .secondary
        case .working: return .blue
        case .done: return .green
        case .failed: return .orange
        }
    }

    private func text(for stage: KoraQueueItem.Stage) -> String {
        switch stage {
        case .waiting: return .localized("Waiting")
        case .working: return .localized("Importing")
        case .done: return .localized("Done")
        case .failed(let message): return message
        }
    }
}
