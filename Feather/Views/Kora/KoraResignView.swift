//
//  KoraResignView.swift
//  KORA
//
//  Trang "Ký lại & hạn chứng chỉ": xem app nào sắp hết hạn, ký lại một cái
//  hoặc ký lại tất cả, cài lại ngay, xuất IPA. Trước khi ký có bước kiểm tra
//  để không tốn công ký xong mới biết cài không được.
//

import SwiftUI
import CoreData
import NimbleExtensions

private struct KoraResignSheet: Identifiable {
    let id: String
    let app: Signed
    var sharing: Bool = false
}

private struct KoraPreflightSheet: Identifiable {
    let id = UUID()
    let app: Signed
    let report: KoraPreflight.Report
}

@MainActor
struct KoraResignView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = KoraSettings.shared
    @ObservedObject private var center = KoraResignCenter.shared

    @FetchRequest(
        entity: Signed.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
        animation: .default
    ) private var signed: FetchedResults<Signed>

    @State private var installSheet: KoraResignSheet?
    @State private var preflightSheet: KoraPreflightSheet?
    @State private var note: String?

    var body: some View {
        NavigationStack {
            List {
                dueSection
                allSection
                settingsSection
                infoSection
            }
            .navigationTitle("Ký lại")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await resignAll() }
                    } label: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                    .disabled(center.busy || dueApps.isEmpty)
                    .accessibilityLabel(Text("Ký lại tất cả"))
                }
            }
            .sheet(item: $installSheet) { item in
                InstallPreviewView(app: item.app, isSharing: item.sharing)
            }
            .sheet(item: $preflightSheet) { item in
                KoraPreflightResultView(report: item.report) {
                    Task { await resign(item.app, force: true) }
                }
            }
            .alert("KORA", isPresented: noteBinding) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(note ?? "")
            }
            .safeAreaInset(edge: .bottom) {
                if center.busy {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text(center.progress.isEmpty ? "Đang ký lại…" : center.progress)
                            .font(.footnote)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.thinMaterial)
                }
            }
        }
    }

    // MARK: - Phần

    private var dueApps: [Signed] {
        signed.filter { KoraResign.needsResign($0, threshold: settings.resignDays) }
    }

    private var dueSection: some View {
        Section {
            if dueApps.isEmpty {
                Label("Không có app nào tới hạn. Yên tâm.", systemImage: "checkmark.seal")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(dueApps, id: \.objectID) { app in
                    row(app, highlighted: true)
                }
            }
        } header: {
            Text("Tới hạn trong \(settings.resignDays) ngày")
        } footer: {
            Text("Chứng chỉ hết hạn là app trên máy không mở được nữa. Ký lại trước khi hết hạn thì app vẫn sống.")
        }
    }

    private var allSection: some View {
        Section("Tất cả ứng dụng đã ký") {
            if signed.isEmpty {
                Text("Chưa ký app nào.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(signed), id: \.objectID) { app in
                    row(app, highlighted: KoraResign.needsResign(app, threshold: settings.resignDays))
                }
            }
        }
    }

    private var settingsSection: some View {
        Section {
            Toggle("Tự ký lại trước khi hết hạn", isOn: $settings.autoResign)

            Stepper(value: $settings.resignDays, in: 0...14) {
                Text("Ký lại khi còn \(settings.resignDays) ngày")
                    .font(.footnote)
            }
            .disabled(!settings.autoResign)

            Toggle("Báo khi ký lại xong / lỗi", isOn: $settings.notifyResign)
            Toggle("Xoá bản cũ sau khi ký lại", isOn: $settings.replaceOnResign)
        } header: {
            Text("Tự động")
        } footer: {
            Text("KORA tự kiểm tra mỗi lần mở app (tối đa 30 phút một lần). Bật thông báo để biết kết quả.")
        }
    }

    private var infoSection: some View {
        Section {
            Button {
                Task { await KoraResign.autoSweep(force: true) }
            } label: {
                Label("Kiểm tra & ký lại ngay", systemImage: "play.circle")
            }
            .disabled(center.busy)

            if let last = settings.lastSweep {
                Text("Lần kiểm tra gần nhất: \(KoraFormat.date(last))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Dòng

    private func row(_ app: Signed, highlighted: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "app.badge.checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(highlighted ? Color.orange : Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name ?? "Không tên")
                        .font(.system(size: 14, weight: .medium))
                        .lineLimit(1)
                    Text(app.identifier ?? "-")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 6)
                expiryBadge(for: app)
            }

            HStack(spacing: 8) {
                Button {
                    Task { await resign(app) }
                } label: {
                    Label("Ký lại", systemImage: "signature")
                        .font(.footnote)
                }
                .buttonStyle(.bordered)
                .disabled(center.busy)

                Button {
                    installSheet = KoraResignSheet(id: "install-\(app.uuid ?? UUID().uuidString)", app: app)
                } label: {
                    Label("Cài", systemImage: "arrow.down.app")
                        .font(.footnote)
                }
                .buttonStyle(.bordered)

                Button {
                    installSheet = KoraResignSheet(id: "share-\(app.uuid ?? UUID().uuidString)", app: app, sharing: true)
                } label: {
                    Label("IPA", systemImage: "square.and.arrow.up")
                        .font(.footnote)
                }
                .buttonStyle(.bordered)
            }
            .labelStyle(.titleAndIcon)
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func expiryBadge(for app: Signed) -> some View {
        if let days = KoraResign.daysLeft(app) {
            let tint: Color = days < 0 ? .red : (days <= 2 ? .orange : .green)
            Text(days < 0 ? "hết hạn" : "\(days)d")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(tint.opacity(0.14), in: Capsule())
        } else {
            Text("không rõ")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Hành động

    private func resign(_ app: Signed, force: Bool = false) async {
        if !force {
            let report = KoraPreflight.check(app: app, certificate: app.certificate ?? KoraResign.defaultCertificate())
            if !report.canSign {
                preflightSheet = KoraPreflightSheet(app: app, report: report)
                return
            }
        }

        center.busy = true
        center.progress = app.name ?? ""
        defer {
            center.busy = false
            center.progress = ""
        }

        do {
            try await KoraResign.resign(app)
            note = "Đã ký lại \(app.name ?? "ứng dụng")."
        } catch {
            note = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func resignAll() async {
        let apps = dueApps
        guard !apps.isEmpty else { return }

        center.busy = true
        defer {
            center.busy = false
            center.progress = ""
        }

        var done = 0
        var failed: [String] = []
        for app in apps {
            center.progress = "\(done + failed.count + 1)/\(apps.count) · \(app.name ?? "")"
            do {
                try await KoraResign.resign(app)
                done += 1
            } catch {
                failed.append(app.name ?? "?")
            }
        }

        note = failed.isEmpty
            ? "Ký lại xong \(done) ứng dụng."
            : "Xong \(done), lỗi: \(failed.joined(separator: ", "))"
    }

    private var noteBinding: Binding<Bool> {
        Binding(
            get: { note != nil },
            set: { value in if !value { note = nil } }
        )
    }
}

// MARK: - Trạng thái chạy (dùng chung với trang tổng quan)

@MainActor
final class KoraResignCenter: ObservableObject {
    static let shared = KoraResignCenter()
    @Published var busy = false
    @Published var progress = ""
}

// MARK: - Kết quả kiểm tra trước khi ký

@MainActor
struct KoraPreflightResultView: View {
    @Environment(\.dismiss) private var dismiss
    let report: KoraPreflight.Report
    var onForce: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Bundle ID", value: report.bundleID)
                    LabeledContent("Phiên bản", value: report.appVersion)
                    LabeledContent("Kết luận", value: report.summary)
                }

                Section("Vấn đề") {
                    ForEach(report.issues) { issue in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: symbol(issue.level))
                                    .foregroundStyle(tint(issue.level))
                                Text(issue.title)
                                    .font(.system(size: 13.5, weight: .medium))
                                Spacer(minLength: 0)
                                Text(issue.level.label)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(tint(issue.level))
                            }
                            Text(issue.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
            .navigationTitle("Kiểm tra trước khi ký")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(report.canSign ? "Ký luôn" : "Vẫn ký") {
                        dismiss()
                        onForce()
                    }
                }
            }
        }
    }

    private func symbol(_ level: KoraPreflightIssue.Level) -> String {
        switch level {
        case .blocking: return "xmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func tint(_ level: KoraPreflightIssue.Level) -> Color {
        switch level {
        case .blocking: return .red
        case .warning: return .orange
        case .info: return .blue
        }
    }
}
