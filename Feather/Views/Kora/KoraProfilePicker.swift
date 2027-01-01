import SwiftUI

struct KoraProfileChoice: Identifiable {
    let id = UUID()
    let certificateID: String
    let label: String
    let bundle: String
    let changesID: Bool
    let omit: [String]
    var needsConsent: Bool { changesID || !omit.isEmpty }
}

struct KoraProfileChoices: Identifiable {
    let id = UUID()
    let requested: String
    let issue: String
    let choices: [KoraProfileChoice]
    let needed: [String]

    @MainActor
    static func review(app: URL, options: Options, active: CertificatePair, all: [CertificatePair]) throws -> Self? {
        let info = try KoraInstallMetadata(info: Data(contentsOf: app.appendingPathComponent("Info.plist")))
        let source = info.identifier
        let requested = options.appIdentifier ?? source
        let children = try KoraChildTarget.read(app, excluding: options.removeFiles)
        let pairs = [active] + all.filter { $0.uuid != active.uuid }
        var matches = [(CertificatePair, KoraTargetProfile)]()
        var issue = ""
        for (index, cert) in pairs.enumerated() {
            do {
                let profile = try KoraTargetProfile.load(cert)
                matches.append((cert, profile))
                if index == 0 { try profile.scope.require(requested) }
            } catch {
                if index == 0 { issue = error.localizedDescription }
            }
        }
        var choices = [KoraProfileChoice]()
        let profiles = matches.map { $0.1 }
        for (cert, profile) in matches {
            guard let uuid = cert.uuid else { continue }
            let selected = uuid == active.uuid
            var ids = [requested]
            if source != requested { ids.append(source) }
            ids = ids.filter { profile.scope.rule.accepts($0) }
            if selected, ids.isEmpty,
               let copy = profile.scope.copyID(for: requested, excluding: Bundle.main.bundleIdentifier) {
                ids.append(copy)
            }
            guard !ids.isEmpty else { continue }
            do {
                let leaf = try KoraSigningReview.checkPair(cert, profile.profile)
                for target in ids {
                    var missing = [KoraChildTarget]()
                    for child in children {
                        let childID = KoraProfileScope.remap(child.identifier, from: source, to: target)
                        if profile.child(childID, parentID: target, leaf: leaf, available: profiles) == nil {
                            missing.append(child)
                            if selected && target == requested && issue.isEmpty {
                                issue = "Thiếu hồ sơ cùng chứng chỉ cho tiện ích “\(childID)”."
                            }
                        }
                    }
                    if selected && target == requested && missing.isEmpty { return nil }
                    guard profile.direct, missing.allSatisfy({ $0.widget }) else { continue }
                    let name = cert.nickname.flatMap { $0.isEmpty ? nil : $0 } ?? String(uuid.prefix(8))
                    choices.append(KoraProfileChoice(certificateID: uuid, label: name, bundle: target,
                        changesID: target != source, omit: missing.map { $0.relative }))
                }
            } catch {
                if selected { issue = error.localizedDescription }
            }
        }
        let ordered = choices.sorted { a, b in
            if a.changesID != b.changesID { return !a.changesID }
            return a.omit.count < b.omit.count
        }
        return Self(requested: requested, issue: issue.isEmpty ? "Chưa tìm được hồ sơ phù hợp." : issue,
                    choices: ordered, needed: [source] + children.map { $0.identifier })
    }
}

struct KoraProfilePicker: View {
    @Environment(\.dismiss) private var dismiss
    let review: KoraProfileChoices
    let onSelect: (KoraProfileChoice) -> Void
    @State private var confirmation: KoraProfileChoice?
    @State private var importing = false
    @State private var copied: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Đang ký • \(review.requested)") {
                    Text(review.issue).textSelection(.enabled)
                }
                if !review.choices.isEmpty {
                    Section("Phương án ký") {
                        ForEach(review.choices) { choice in
                            Button {
                                if choice.needsConsent { confirmation = choice }
                                else { onSelect(choice) }
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(choice.changesID ? "Ký bản sao với Bundle ID khác" : "Giữ Bundle ID gốc")
                                        .font(.headline)
                                    Text(choice.bundle).foregroundStyle(.primary)
                                    Text("Chứng chỉ \(choice.label)").font(.subheadline).foregroundStyle(.secondary)
                                    if !choice.omit.isEmpty {
                                        Label("Bản sao sẽ không có widget", systemImage: "exclamationmark.triangle")
                                            .font(.footnote).foregroundStyle(.orange)
                                    }
                                }
                            }
                        }
                    }
                }
                Section {
                    ForEach(review.needed, id: \.self) { id in
                        Button {
                            UIPasteboard.general.string = id
                            copied = id
                        } label: {
                            HStack {
                                Text(id).foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: copied == id ? "checkmark" : "doc.on.doc")
                            }
                        }
                    }
                    Button { importing = true } label: {
                        Label("Nhập chứng chỉ và hồ sơ", systemImage: "plus.circle")
                    }
                } header: {
                    Text("Định danh gốc • chạm để sao chép")
                } footer: {
                    Text("Để giữ nguyên ứng dụng và tiện ích, nhập hồ sơ cho các định danh trên với cùng chứng chỉ rồi chọn lại chứng chỉ của ứng dụng và bấm Bắt đầu ký.")
                }
            }
            .navigationTitle("Chọn hồ sơ ký")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { dismiss() } } }
            .sheet(isPresented: $importing, onDismiss: { dismiss() }) { CertificatesAddView() }
            .alert(item: $confirmation) { choice in
                var notes = ["Bản gốc trong KORA được giữ nguyên."]
                if choice.changesID {
                    notes.append("Bản sao dùng \(choice.bundle), không tự chuyển dữ liệu từ ứng dụng gốc. Cài đặt có thể thay thế ứng dụng đã có cùng ID này.")
                }
                if !choice.omit.isEmpty {
                    notes.append("Bản sao không kèm widget do thiếu hồ sơ phù hợp.")
                }
                return Alert(title: Text("Ký bản sao?"), message: Text(notes.joined(separator: "\n\n")),
                             primaryButton: .default(Text("Ký bản sao")) { onSelect(choice) },
                             secondaryButton: .cancel(Text("Huỷ")))
            }
        }
    }
}
