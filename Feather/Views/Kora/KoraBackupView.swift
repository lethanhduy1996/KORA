//
//  KoraBackupView.swift
//  KORA
//
//  Xuất và khôi phục cấu hình KORA (.kora).
//

import SwiftUI
import UniformTypeIdentifiers
import NimbleExtensions

@MainActor
struct KoraBackupView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var note: String?
    @State private var exported: URL?
    @State private var sharing = false
    @State private var picking = false
    @State private var busy = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        export()
                    } label: {
                        Label(.localized("Export backup"), systemImage: "square.and.arrow.up")
                    }
                    .disabled(busy)

                    Button {
                        picking = true
                    } label: {
                        Label(.localized("Restore backup"), systemImage: "square.and.arrow.down")
                    }
                    .disabled(busy)

                    if busy {
                        HStack(spacing: 6) {
                            ProgressView()
                            Text(.localized("Working…")).font(.footnote)
                        }
                    }
                } header: {
                    Text(.localized("Backup & restore"))
                } footer: {
                    Text(.localized("The .kora file stores KORA settings and the import queue list. Certificates, p12 files and passwords are never included."))
                }

                Section {
                    Text(.localized("Use the backup when you change device or reinstall KORA. Signing certificates still need to be imported again."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle(.localized("Backup & restore"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.localized("Done")) { dismiss() }
                }
            }
            .sheet(isPresented: $sharing) {
                if let exported {
                    KoraShareSheet(items: [exported])
                }
            }
            .sheet(isPresented: $picking) {
                KoraFilePicker(types: [.data, .json], multiple: false) { urls in
                    guard let url = urls.first else { return }
                    restore(url)
                }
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

    private func export() {
        busy = true
        defer { busy = false }
        do {
            let url = try KoraBackup.export()
            exported = url
            sharing = true
            note = String.localized("Backup exported: %@", arguments: url.lastPathComponent)
        } catch {
            note = error.localizedDescription
        }
    }

    private func restore(_ url: URL) {
        busy = true
        defer { busy = false }
        do {
            let summary = try KoraBackup.restore(from: url)
            note = String.localized("Restored %lld settings, %lld queued file(s) from backup %@.",
                                    arguments: summary.settings, summary.queue, summary.version)
        } catch {
            note = error.localizedDescription
        }
    }
}
