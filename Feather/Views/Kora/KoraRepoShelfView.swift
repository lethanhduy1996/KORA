//
//  KoraRepoShelfView.swift
//  KORA
//
//  Kệ nguồn gợi ý: thêm kho ứng dụng bằng một nút, không phải dán URL.
//

import SwiftUI
import NimbleExtensions

@MainActor
struct KoraRepoShelfView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var tick = 0
    @State private var busy: String?
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(KoraRepoShelf.items) { item in
                        row(item)
                    }
                } footer: {
                    Text("Đây là các kho JSON công khai, thêm vào là app trong kho hiện ở tab Nguồn. KORA không kiểm duyệt nội dung của các kho này.")
                }
            }
            .navigationTitle("Nguồn gợi ý")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .alert("KORA", isPresented: noteBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(note ?? "")
            }
        }
    }

    private func row(_ item: KoraRepoShelfItem) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26)

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                    .font(.system(size: 14, weight: .medium))
                Text(item.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 6)

            if busy == item.id {
                ProgressView()
            } else if added(item) {
                Label("Đã thêm", systemImage: "checkmark")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.green)
            } else {
                Button("Thêm") {
                    add(item)
                }
                .font(.footnote)
                .buttonStyle(.bordered)
            }
        }
        .padding(.vertical, 2)
    }

    private func added(_ item: KoraRepoShelfItem) -> Bool {
        _ = tick
        if Storage.shared.sourceExists(item.url) { return true }
        return Storage.shared.sourceExists(item.url.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
    }

    private func add(_ item: KoraRepoShelfItem) {
        busy = item.id
        FR.handleSource(item.url) {
            busy = nil
            tick += 1
            note = "Đã thêm \(item.name)."
            KoraLog.info("source", "thêm kho \(item.id)")
        }
        // FR.handleSource gọi callback khi xong; tránh treo mãi nếu lỗi mạng.
        Task {
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            if busy == item.id {
                busy = nil
                tick += 1
            }
        }
    }

    private var noteBinding: Binding<Bool> {
        Binding(
            get: { note != nil },
            set: { value in if !value { note = nil } }
        )
    }
}
