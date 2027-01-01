//
//  KoraPresetsView.swift
//  KORA
//
//  Preset ký: lưu / áp / đổi tên / xoá bộ cấu hình ký.
//

import SwiftUI
import NimbleExtensions

@MainActor
struct KoraPresetsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = KoraPresetStore.shared
    @ObservedObject private var optionsManager = OptionsManager.shared

    @State private var saving = false
    @State private var newName = ""
    @State private var renaming: KoraPreset?
    @State private var renameText = ""
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Đang dùng", value: currentSummary)
                        .font(.footnote)

                    Button {
                        newName = "Preset \(store.presets.count + 1)"
                        saving = true
                    } label: {
                        Label("Lưu cấu hình hiện tại", systemImage: "plus.circle")
                    }
                } footer: {
                    Text("Preset lưu tên app, bundle ID, dylib, tweak, entitlements và các tuỳ chọn ký. Ảnh icon không nằm trong preset.")
                }

                Section("Preset đã lưu") {
                    if store.presets.isEmpty {
                        Text("Chưa có preset nào.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.presets) { preset in
                            Button {
                                store.apply(preset)
                                note = "Đã áp preset \(preset.name)."
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(preset.name)
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text(preset.summary)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Text(KoraFormat.date(preset.createdAt))
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    store.delete(preset)
                                } label: {
                                    Label("Xoá", systemImage: "trash")
                                }
                                Button {
                                    renaming = preset
                                    renameText = preset.name
                                } label: {
                                    Label("Đổi tên", systemImage: "pencil")
                                }
                                .tint(.blue)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Preset ký")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .alert("Lưu preset", isPresented: $saving) {
                TextField("Tên preset", text: $newName)
                Button("Huỷ", role: .cancel) {}
                Button("Lưu") {
                    let preset = store.captureCurrent(named: newName)
                    note = "Đã lưu \(preset.name)."
                }
            } message: {
                Text("Preset lấy đúng cấu hình đang dùng trong màn Ký ứng dụng.")
            }
            .alert("Đổi tên preset", isPresented: renameBinding) {
                TextField("Tên preset", text: $renameText)
                Button("Huỷ", role: .cancel) { renaming = nil }
                Button("Lưu") {
                    if let preset = renaming {
                        store.rename(preset, to: renameText)
                    }
                    renaming = nil
                }
            }
            .alert("KORA", isPresented: noteBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(note ?? "")
            }
        }
    }

    private var currentSummary: String {
        var parts: [String] = []
        if let identifier = optionsManager.options.appIdentifier, !identifier.isEmpty {
            parts.append(identifier)
        }
        if let name = optionsManager.options.appName, !name.isEmpty {
            parts.append(name)
        }
        if !optionsManager.options.injectionFiles.isEmpty {
            parts.append("\(optionsManager.options.injectionFiles.count) tweak")
        }
        return parts.isEmpty ? "Cấu hình mặc định" : parts.joined(separator: " · ")
    }

    private var renameBinding: Binding<Bool> {
        Binding(
            get: { renaming != nil },
            set: { value in if !value { renaming = nil } }
        )
    }

    private var noteBinding: Binding<Bool> {
        Binding(
            get: { note != nil },
            set: { value in if !value { note = nil } }
        )
    }
}
