import SwiftUI
import CoreData

struct KoraReviewView: View {
    let app: AppInfoPresentable
    let certificate: CertificatePair?
    let options: Options
    @State private var report: KoraPreflight.Report?
    @State private var plan: KoraGrantPlan?
    @State private var problem = ""
    @State private var query = ""

    var body: some View {
        List {
            if let report {
                Section("Dự án") {
                    LabeledContent("Bundle ID", value: report.bundleID).textSelection(.enabled)
                    LabeledContent("Phiên bản", value: options.appVersion ?? report.appVersion)
                    LabeledContent("Kiểm tra", value: report.summary)
                    if options.signingOption == .default { Label("Giữ hồ sơ cấp phép đã chọn", systemImage: "doc.badge.checkmark") }
                    ForEach(report.issues) { issue in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(issue.title).foregroundColor(issue.level == .blocking ? .red : .primary)
                            Text(issue.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if !problem.isEmpty { Text(problem).foregroundColor(.red) }
            if let plan {
                if !plan.skipped.isEmpty {
                    Section("Bị loại một phần hoặc toàn bộ · \(plan.skipped.count)") {
                        ForEach(plan.skipped.filter(matches), id: \.self) { key in
                            Text(key).textSelection(.enabled).font(.callout)
                        }
                    }
                }
                Section {
                    ForEach(plan.values.keys.sorted().filter(matches), id: \.self) { key in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(key).font(.callout.bold())
                            Text(verbatim: String(describing: plan.values[key] ?? "")).font(.caption).foregroundStyle(.secondary)
                        }.textSelection(.enabled)
                    }
                } header: { Text("Dự kiến ký · \(plan.values.count) quyền") }
                  footer: { Text("Đối chiếu dự án chính và hồ sơ đã chọn. Tiện ích mở rộng và khả năng cài đặt cần được kiểm tra trên thiết bị.") }
            }
        }
        .searchable(text: $query, prompt: "Tìm tên quyền")
        .navigationTitle("Kiểm tra trước khi ký").navigationBarTitleDisplayMode(.inline)
        .task {
            let check = KoraPreflight.check(app: app, certificate: certificate, identifier: options.appIdentifier)
            report = check
            guard let certificate, let folder = Storage.shared.getAppDirectory(for: app) else { return }
            do { plan = try KoraSigningReview.plan(folder, bundle: check.bundleID, cert: certificate, custom: options.appEntitlementsFile) }
            catch { problem = error.localizedDescription }
        }
    }

    private func matches(_ key: String) -> Bool { query.isEmpty || key.localizedCaseInsensitiveContains(query) }
}

struct KoraBatchView: View {
    let projects: [Imported]
    @Environment(\.dismiss) private var dismiss
    @FetchRequest(entity: CertificatePair.entity(), sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)])
    private var certificates: FetchedResults<CertificatePair>
    @State private var index = UserDefaults.standard.integer(forKey: "feather.selectedCert")
    @State private var status = [Int:String]()
    @State private var success = Set<Int>()
    @State private var active: Int?
    @State private var stop = false
    @State private var asked = false

    private var chosen: CertificatePair? { certificates.indices.contains(index) ? certificates[index] : nil }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Chứng chỉ", selection: $index) {
                        ForEach(certificates.indices, id: \.self) { i in
                            Text(certificates[i].nickname ?? "Chứng chỉ \(i+1)").tag(i)
                        }
                    }.disabled(active != nil || !success.isEmpty)
                    if chosen == nil { Text("Hãy chọn chứng chỉ và hồ sơ hợp lệ.").foregroundColor(.orange) }
                    if active != nil {
                        ProgressView(value: Double(status.count), total: Double(max(1, projects.count)))
                        Button(stop ? "Đang chờ dự án hiện tại…" : "Dừng sau dự án này") { stop = true }.disabled(stop)
                    } else {
                        Button(status.isEmpty ? "Ký \(projects.count) dự án" : "Ký các dự án còn lại") { asked = true }
                            .disabled(chosen == nil || projects.isEmpty || success.count == projects.count)
                    }
                } footer: { Text("Ký lần lượt với thiết lập mặc định. Giữ nguyên dự án, tên, Bundle ID và mobileprovision đã chọn. Không tự cài đặt.") }
                Section("Đã ký \(success.count)/\(projects.count)") {
                    ForEach(projects.indices, id: \.self) { i in
                        HStack {
                            if active == i { ProgressView() }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(projects[i].name ?? "Dự án \(i+1)")
                                Text(projects[i].identifier ?? "").font(.caption).foregroundStyle(.secondary)
                                if let message = status[i] {
                                    Text(message).font(.footnote).foregroundColor(success.contains(i) ? .green : .red)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Ký nhiều dự án").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() }.disabled(active != nil) } }
            .confirmationDialog("Bắt đầu ký các dự án đã chọn?", isPresented: $asked, titleVisibility: .visible) {
                Button("Bắt đầu") { Task { await run() } }
            }
        }
        .interactiveDismissDisabled(active != nil)
    }

    @MainActor private func run() async {
        guard let cert = chosen, active == nil else { return }
        stop = false
        status = status.filter { success.contains($0.key) }
        defer { active = nil }
        for i in projects.indices where !success.contains(i) {
            if stop || Task.isCancelled { break }
            let project = projects[i]
            active = i
            let check = KoraPreflight.check(app: project, certificate: cert)
            if let problem = check.issues.first(where: { $0.level == .blocking }) {
                status[i] = problem.title
                continue
            }
            let start = Date()
            let failure: Error? = await withCheckedContinuation { continuation in
                FR.signPackageFile(project, using: .defaultOptions, icon: nil, certificate: cert) { _, error in
                    continuation.resume(returning: error)
                }
            }
            if let failure { status[i] = failure.localizedDescription }
            else { success.insert(i); status[i] = String(format: "Đã ký · %.1f giây", Date().timeIntervalSince(start)) }
        }
        KoraWidgetBridge.publish()
    }
}

struct KoraExportNaming: View {
    @AppStorage("Kora.export.pattern") private var pattern = ""
    var body: some View {
        Section {
            TextField("Mẫu tên IPA", text: $pattern).textInputAutocapitalization(.never).autocorrectionDisabled()
            Menu("Chọn mẫu") {
                Button("Mặc định") { pattern = "" }
                Button("Tên và phiên bản") { pattern = "{ten}_{ban}" }
                Button("Bundle ID và phiên bản") { pattern = "{id}_{ban}" }
                Button("Tên và thời gian") { pattern = "{ten}_{gio}" }
            }
            Text(KoraFileRules.exportName(pattern, name: "KORA", version: "1.6.0", bundle: "com.duyle.vietsign", stamp: Int(Date().timeIntervalSince1970)))
                .font(.footnote).foregroundStyle(.secondary)
        } header: { Text("Tên IPA khi xuất") }
          footer: { Text("Dùng {ten}, {ban}, {id}, {gio} cho tên, phiên bản, Bundle ID và thời gian. Để trống để dùng mặc định.") }
    }
}
