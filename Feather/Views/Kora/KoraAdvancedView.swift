//
//  KoraAdvancedView.swift
//  KORA
//
//  Trang "Nâng cao": gom các tính năng chuyên sâu — tự ký lại, kiểm tra
//  trước khi ký, preset, khoá app, nhật ký, kệ nguồn, và hướng dẫn 2 phần
//  cần thêm target trong Xcode (Share Extension + Widget).
//

import SwiftUI
import CoreData
import NimbleExtensions

@MainActor
struct KoraAdvancedView: View {
    private enum Route: String, Identifiable {
        case resign, presets, security, repos
        var id: String { rawValue }
    }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = KoraSettings.shared
    @State private var route: Route?

    @FetchRequest(
        entity: Signed.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
        animation: .default
    ) private var signed: FetchedResults<Signed>

    @FetchRequest(
        entity: CertificatePair.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
        animation: .default
    ) private var certificates: FetchedResults<CertificatePair>

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        route = .resign
                    } label: {
                        HStack {
                            KoraIconBadge(symbol: "arrow.triangle.2.circlepath", tint: .orange, size: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Ký lại & hạn chứng chỉ")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(.primary)
                                Text(dueText)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 6)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color(uiColor: .tertiaryLabel))
                        }
                    }
                } header: {
                    Text("Tự động")
                } footer: {
                    Text("Chứng chỉ hết hạn là app không mở được. Phần này tự ký lại trước khi hết hạn và kiểm tra bundle ID / hồ sơ cấp phép trước khi ký.")
                }

                Section("Ký") {
                    navRow(
                        title: "Preset ký",
                        subtitle: "Lưu bộ cấu hình, bấm một nút là ký",
                        symbol: "square.stack.3d.up.fill",
                        tint: .blue
                    ) { route = .presets }
                }

                Section("An toàn & dữ liệu") {
                    navRow(
                        title: "Bảo mật & dữ liệu",
                        subtitle: settings.appLock ? "Đang khoá app" : "Khoá app, thông báo, nhật ký",
                        symbol: "lock.shield.fill",
                        tint: .green
                    ) { route = .security }
                }

                Section("Nguồn") {
                    navRow(
                        title: "Nguồn gợi ý",
                        subtitle: "\(KoraRepoShelf.items.count) kho thêm bằng một nút",
                        symbol: "globe.desk.fill",
                        tint: .purple
                    ) { route = .repos }
                }

                Section {
                    Text("Share Extension và Widget cần thêm target trong Xcode (không tạo được từ trong app). Mã nguồn đã để sẵn trong thư mục KoraExtensions của dự án.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Cần Xcode")
                }
            }
            .navigationTitle("Nâng cao")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Xong") { dismiss() }
                }
            }
            .sheet(item: $route) { route in
                switch route {
                case .resign: KoraResignView()
                case .presets: KoraPresetsView()
                case .security: KoraSecurityView()
                case .repos: KoraRepoShelfView()
                }
            }
        }
    }

    private var dueText: String {
        let due = signed.filter { KoraResign.needsResign($0, threshold: settings.resignDays) }.count
        let expiring = certificates.filter {
            $0.revoked != true && ($0.expiration ?? .distantPast) > Date()
        }
        .min { ($0.expiration ?? .distantFuture) < ($1.expiration ?? .distantFuture) }

        var parts: [String] = []
        parts.append(due == 0 ? "Không có app tới hạn" : "\(due) app tới hạn")
        if let expiring, let date = expiring.expiration {
            let days = Int(floor(date.timeIntervalSinceNow / 86_400))
            parts.append("chứng chỉ còn \(max(0, days))d")
        }
        return parts.joined(separator: " · ")
    }

    private func navRow(
        title: String,
        subtitle: String,
        symbol: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                KoraIconBadge(symbol: symbol, tint: tint, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.primary)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
        }
    }
}
