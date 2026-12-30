//
//  KoraDashboardView.swift
//  KORA
//
//  Tab "Tổng quan": thẻ thống kê, tình trạng chứng chỉ, thao tác nhanh,
//  hàng đợi nhập IPA và hoạt động gần đây.
//

import SwiftUI
import CoreData
import NimbleViews
import NimbleExtensions
import UniformTypeIdentifiers
import UIKit

private enum KoraDashboardRoute: String, Identifiable {
    case pick, queue, tools, backup, language
    var id: String { rawValue }
}

@MainActor
struct KoraDashboardView: View {
    @FetchRequest(
        entity: Signed.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)],
        animation: .default
    ) private var signed: FetchedResults<Signed>

    @FetchRequest(
        entity: Imported.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)],
        animation: .default
    ) private var imported: FetchedResults<Imported>

    @FetchRequest(
        entity: CertificatePair.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
        animation: .default
    ) private var certificates: FetchedResults<CertificatePair>

    @FetchRequest(
        entity: AltSource.entity(),
        sortDescriptors: [NSSortDescriptor(keyPath: \AltSource.name, ascending: true)],
        animation: .default
    ) private var sources: FetchedResults<AltSource>

    @ObservedObject private var queue = KoraImportQueue.shared
    @State private var route: KoraDashboardRoute?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    KoraBanner(title: "KORA", subtitle: subtitle, symbol: "k.circle.fill")
                    statistics
                    certificateSection
                    actions
                    if !queue.items.isEmpty {
                        queueSection
                    }
                    recentSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(.localized("Overview"))
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $route) { route in
                switch route {
                case .pick:
                    KoraFilePicker(types: packageTypes) { urls in
                        queue.add(urls)
                    }
                case .queue:
                    KoraImportQueueView()
                case .tools:
                    KoraToolsView()
                case .backup:
                    KoraBackupView()
                case .language:
                    KoraLanguageView()
                }
            }
        }
    }

    // MARK: - Phần đầu

    private var subtitle: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? KoraBackup.version
        return .localized("Version %@ · signing, installing and managing IPA", arguments: version)
    }

    private var packageTypes: [UTType] {
        var types: [UTType] = [.zip]
        if let ipa = UTType(filenameExtension: "ipa") { types.insert(ipa, at: 0) }
        if let tipa = UTType(filenameExtension: "tipa") { types.insert(tipa, at: 1) }
        return types
    }

    // MARK: - Thống kê

    private var statistics: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
            spacing: 12
        ) {
            KoraStatCard(
                title: .localized("Total signed"),
                value: "\(signed.count)",
                symbol: "checkmark.seal.fill",
                tint: .green
            )
            KoraStatCard(
                title: .localized("In library"),
                value: "\(imported.count)",
                symbol: "tray.full.fill",
                tint: .blue
            )
            KoraStatCard(
                title: .localized("Certificates"),
                value: "\(certificates.count)",
                symbol: "person.text.rectangle.fill",
                tint: .orange
            )
            KoraStatCard(
                title: .localized("Sources"),
                value: "\(sources.count)",
                symbol: "globe.desk.fill",
                tint: .purple
            )
        }
    }

    // MARK: - Chứng chỉ

    private var nextCertificate: CertificatePair? {
        certificates
            .filter { $0.revoked != true }
            .filter { ($0.expiration ?? .distantPast) > Date() }
            .min { ($0.expiration ?? .distantFuture) < ($1.expiration ?? .distantFuture) }
    }

    private var certificateSection: some View {
        KoraCard(title: .localized("Certificate status"), symbol: "person.text.rectangle") {
            if let cert = nextCertificate, let info = cert.expiration?.expirationInfo() {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: info.icon)
                        .font(.title3)
                        .foregroundStyle(info.color)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cert.nickname ?? (cert.uuid.map { String($0.prefix(8)) } ?? "KORA"))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(info.formatted)
                            .font(.caption)
                            .foregroundStyle(info.color)
                    }
                    Spacer(minLength: 0)
                    if cert.isDefault == true {
                        Text(.localized("Default"))
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                    }
                }
            } else {
                Text(.localized("No certificates yet"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if expiredCount > 0 {
                Divider()
                Label(
                    String.localized("%lld certificate(s) expired or revoked", arguments: expiredCount),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
        }
    }

    private var expiredCount: Int {
        certificates.reduce(0) { result, cert in
            if cert.revoked == true { return result + 1 }
            if let expiration = cert.expiration, expiration <= Date() { return result + 1 }
            return result
        }
    }

    // MARK: - Thao tác nhanh

    private var actions: some View {
        KoraCard(title: .localized("Quick actions"), symbol: "bolt.fill") {
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                spacing: 12
            ) {
                KoraActionTile(title: .localized("Import IPA"), symbol: "square.and.arrow.down", tint: .blue) {
                    route = .pick
                }
                KoraActionTile(title: .localized("Import queue"), symbol: "list.bullet.rectangle", tint: .indigo) {
                    route = .queue
                }
                KoraActionTile(title: .localized("Tools"), symbol: "wrench.and.screwdriver.fill", tint: .orange) {
                    route = .tools
                }
                KoraActionTile(title: .localized("Backup & restore"), symbol: "externaldrive.fill", tint: .teal) {
                    route = .backup
                }
                KoraActionTile(title: .localized("Language"), symbol: "globe", tint: .pink) {
                    route = .language
                }
            }
        }
    }

    // MARK: - Hàng đợi

    private var queueSection: some View {
        KoraCard(title: .localized("Import queue"), symbol: "list.bullet.rectangle") {
            HStack(spacing: 10) {
                if queue.busy {
                    ProgressView()
                }
                Text(String.localized("%lld waiting · %lld done · %lld failed",
                                  arguments: queue.waitingCount, queue.doneCount, queue.failedCount))
                    .font(.subheadline)
                Spacer(minLength: 0)
                Button(.localized("Open queue")) { route = .queue }
                    .font(.subheadline.weight(.semibold))
            }
        }
    }

    // MARK: - Hoạt động gần đây

    private struct Event: Identifiable {
        let id: String
        let name: String
        let detail: String
        let date: Date
        let symbol: String
    }

    private var events: [Event] {
        var rows: [Event] = []

        for app in signed.prefix(20) {
            rows.append(
                Event(
                    id: "signed-\(app.uuid ?? UUID().uuidString)",
                    name: app.name ?? .localized("Unknown"),
                    detail: .localized("Signed"),
                    date: app.date ?? Date(),
                    symbol: "checkmark.seal.fill"
                )
            )
        }

        for app in imported.prefix(20) {
            rows.append(
                Event(
                    id: "imported-\(app.uuid ?? UUID().uuidString)",
                    name: app.name ?? .localized("Unknown"),
                    detail: .localized("Imported"),
                    date: app.date ?? Date(),
                    symbol: "tray.and.arrow.down.fill"
                )
            )
        }

        return Array(rows.sorted { $0.date > $1.date }.prefix(6))
    }

    private var recentSection: some View {
        KoraCard(title: .localized("Recent activity"), symbol: "clock.arrow.circlepath") {
            if events.isEmpty {
                Text(.localized("No activity yet"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(events) { event in
                        HStack(spacing: 10) {
                            Image(systemName: event.symbol)
                                .foregroundStyle(.secondary)
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(event.name)
                                    .font(.subheadline)
                                    .lineLimit(1)
                                Text("\(event.detail) · \(KoraFormat.date(event.date))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }
}
