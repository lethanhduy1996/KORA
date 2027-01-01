//
//  KoraSecurityView.swift
//  KORA
//
//  Bảo mật & dữ liệu: khoá app bằng Face ID, quyền thông báo, nhật ký
//  chẩn đoán (xuất ra tệp để gửi hỗ trợ) và lối vào sao lưu mã hoá.
//

import SwiftUI
import LocalAuthentication
import NimbleExtensions

@MainActor
struct KoraSecurityView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = KoraSettings.shared
    @ObservedObject private var lock = KoraAppLock.shared

    @State private var note: String?
    @State private var exported: URL?
    @State private var sharing = false
    @State private var backup = false
    @State private var logCount = 0

    var body: some View {
        NavigationStack {
            List {
                lockSection
                notifySection
                backupSection
                logSection
            }
            .navigationTitle("Bảo mật & dữ liệu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .task {
                logCount = KoraLog.shared.snapshot().count
            }
            .sheet(isPresented: $sharing) {
                if let exported {
                    KoraShareSheet(items: [exported])
                }
            }
            .sheet(isPresented: $backup) {
                KoraBackupView()
            }
            .alert("KORA", isPresented: noteBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(note ?? "")
            }
        }
    }

    // MARK: - Khoá app

    private var lockSection: some View {
        Section {
            Toggle("Khoá app bằng \(lock.biometryTitle)", isOn: Binding(
                get: { settings.appLock },
                set: { value in Task { await setLock(value) } }
            ))
            .disabled(lock.busy)

            if settings.appLock {
                Button {
                    lock.syncState()
                    Task { await lock.unlock() }
                } label: {
                    Label("Thử khoá / mở khoá", systemImage: "lock.rotation")
                }
            }
        } header: {
            Text("Khoá ứng dụng")
        } footer: {
            Text("Trong KORA có chứng chỉ ký và p12. Bật mục này thì mở app phải qua \(lock.biometryTitle).")
        }
    }

    // MARK: - Thông báo

    private var notifySection: some View {
        Section {
            Toggle("Ký lại xong / lỗi", isOn: $settings.notifyResign)
            Toggle("Hàng đợi nhập xong", isOn: $settings.notifyQueue)

            Button {
                Task {
                    let granted = await KoraNotify.shared.request()
                    note = granted
                        ? "Đã bật thông báo cho KORA."
                        : "iOS chưa cho phép. Vào Cài đặt → KORA → Thông báo để bật."
                }
            } label: {
                Label("Xin quyền thông báo", systemImage: "bell.badge")
            }
        } header: {
            Text("Thông báo")
        } footer: {
            Text("Thông báo chạy trên máy, không gửi dữ liệu đi đâu.")
        }
    }

    // MARK: - Sao lưu

    private var backupSection: some View {
        Section {
            Button {
                backup = true
            } label: {
                Label("Sao lưu / khôi phục", systemImage: "externaldrive.badge.timemachine")
            }
        } header: {
            Text("Dữ liệu")
        } footer: {
            Text("Tệp .kora có thể đặt mật khẩu (AES-256) để mang sang máy khác mà không sợ ai đọc được. Chứng chỉ và p12 vẫn không nằm trong tệp sao lưu.")
        }
    }

    // MARK: - Nhật ký

    private var logSection: some View {
        Section {
            Toggle("Ghi nhật ký chẩn đoán", isOn: $settings.diagnostics)

            Button {
                do {
                    exported = try KoraLog.shared.export()
                    sharing = true
                } catch {
                    note = "Không xuất được nhật ký: \(error.localizedDescription)"
                }
            } label: {
                Label("Xuất nhật ký", systemImage: "square.and.arrow.up")
            }

            Button(role: .destructive) {
                KoraLog.shared.clear()
                logCount = 0
                note = "Đã xoá nhật ký trên máy."
            } label: {
                Label("Xoá nhật ký", systemImage: "trash")
            }

            LabeledContent("Số dòng đang giữ", value: "\(logCount)")
                .font(.footnote)
        } header: {
            Text("Nhật ký chẩn đoán")
        } footer: {
            Text("Nhật ký chỉ ghi thao tác ký / nhập / hệ thống, không ghi mật khẩu p12 hay nội dung chứng chỉ.")
        }
    }

    // MARK: - Hành động

    private func setLock(_ value: Bool) async {
        guard value else {
            settings.appLock = false
            lock.syncState()
            return
        }

        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            settings.appLock = false
            note = "Máy chưa đặt Face ID / Touch ID / mã mở máy nên chưa khoá được. Bật mã mở máy trong Cài đặt iOS trước."
            return
        }

        do {
            let ok = try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: "Xác nhận để bật khoá KORA"
            )
            settings.appLock = ok
            lock.syncState()
            if ok { note = "Đã bật khoá app." }
        } catch {
            settings.appLock = false
            note = "Không xác nhận được, chưa bật khoá."
        }
    }

    private var noteBinding: Binding<Bool> {
        Binding(
            get: { note != nil },
            set: { value in if !value { note = nil } }
        )
    }
}
