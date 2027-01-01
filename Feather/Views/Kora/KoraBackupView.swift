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
    @State private var usePassword = false
    @State private var password = ""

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
                    Toggle("Đặt mật khẩu cho tệp sao lưu", isOn: $usePassword)

                    if usePassword {
                        SecureField("Mật khẩu", text: $password)
                            .textContentType(.newPassword)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                    }
                } header: {
                    Text("Mã hoá")
                } footer: {
                    Text("Bật mục này thì tệp .kora được mã hoá AES-256. Khôi phục ở máy khác phải nhập đúng mật khẩu. Mất mật khẩu là mất tệp — KORA không giữ hộ.")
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
            let url = try KoraBackup.export(password: usePassword ? password : nil)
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
        if KoraBackup.isEncrypted(url), password.isEmpty {
            note = "Tệp này có mật khẩu. Nhập mật khẩu ở mục Mã hoá rồi khôi phục lại."
            return
        }

        do {
            let summary = try KoraBackup.restore(from: url, password: password.isEmpty ? nil : password)
            note = String.localized("Restored %lld settings, %lld queued file(s) from backup %@.",
                                    arguments: summary.settings, summary.queue, summary.version)
        } catch {
            note = error.localizedDescription
        }
    }
}
