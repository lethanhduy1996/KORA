//
//  KoraDashboardView.swift
//  KORA
//
//  Trang "Tổng quan": thẻ trạng thái, số liệu nhanh, tình trạng chứng chỉ,
//  thao tác thường dùng, hàng đợi nhập và hoạt động gần đây.
//

import SwiftUI
import Foundation
import CoreData
import NimbleViews
import NimbleExtensions
import UniformTypeIdentifiers
import UIKit

private enum KoraDashboardRoute: String, Identifiable {
    case pick, queue, tools, backup, language, advanced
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
                VStack(spacing: KoraMetrics.blockSpacing) {
                    hero
                    metrics
                    certificateBlock
                    quickActions
                    if !queue.items.isEmpty {
                        queueBlock
                    }
                    activityBlock
                }
                .padding(.horizontal, KoraMetrics.gutter)
                .padding(.top, 2)
                .padding(.bottom, 16)
            }
            .background(KoraPalette.canvas)
            .navigationTitle(.localized("Overview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        route = .tools
                    } label: {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel(Text(.localized("Tools")))
                }
            }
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
                case .advanced:
                    KoraAdvancedView()
                }
            }
        }
    }

    // MARK: - Phần đầu

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<11: return .localized("Good morning")
        case 11..<18: return .localized("Good afternoon")
        default: return .localized("Good evening")
        }
    }

    private var packageTypes: [UTType] {
        var types: [UTType] = [.zip]
        if let ipa = UTType(filenameExtension: "ipa") { types.insert(ipa, at: 0) }
        if let tipa = UTType(filenameExtension: "tipa") { types.insert(tipa, at: 1) }
        return types
    }

    private var hero: some View {
        KoraHeroCard {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(greeting)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.60))
                        .textCase(.uppercase)
                        .tracking(0.6)
                    Text("KORA")
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(.localized("Sign, install and manage your apps in one place."))
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                KoraMarkBadge(size: 36)
            }

            HStack(spacing: 6) {
                KoraStatusChip(
                    text: String.localized("%lld certificates", arguments: certificates.count),
                    tint: certificates.isEmpty ? .orange : .green
                )
                if queue.items.isEmpty == false {
                    KoraStatusChip(
                        text: String.localized("%lld in queue", arguments: queue.items.count),
                        tint: .blue
                    )
                }
                Spacer(minLength: 0)
            }

            KoraPrimaryButton(title: .localized("Sign a new app"), symbol: "square.and.arrow.down") {
                route = .pick
            }
        }
    }

    // MARK: - Số liệu

    private var metrics: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)],
            spacing: 9
        ) {
            KoraMetricTile(
                title: .localized("Total signed"),
                value: "\(signed.count)",
                symbol: "checkmark.seal.fill",
                tint: .green
            )
            KoraMetricTile(
                title: .localized("In library"),
                value: "\(imported.count)",
                symbol: "tray.full.fill",
                tint: .blue
            )
            KoraMetricTile(
                title: .localized("Certificates"),
                value: "\(certificates.count)",
                symbol: "person.text.rectangle.fill",
                tint: .orange
            )
            KoraMetricTile(
                title: .localized("Sources"),
                value: "\(sources.count)",
                symbol: "globe.desk.fill",
                tint: .purple
            )
        }
    }

    // MARK: - Chứng chỉ

    private var activeCertificates: [CertificatePair] {
        certificates.filter { cert in
            guard cert.revoked != true else { return false }
            guard let expiration = cert.expiration else { return true }
            return expiration > Date()
        }
    }

    private var nextCertificate: CertificatePair? {
        activeCertificates.min {
            ($0.expiration ?? .distantFuture) < ($1.expiration ?? .distantFuture)
        }
    }

    private var expiredCount: Int {
        certificates.reduce(0) { result, cert in
            if cert.revoked == true { return result + 1 }
            if let expiration = cert.expiration, expiration <= Date() { return result + 1 }
            return result
        }
    }

    private var certificateBlock: some View {
        KoraCardBox {
            KoraCardTitle(
                title: .localized("Certificate status"),
                subtitle: .localized("The certificate used to sign your apps."),
                symbol: "person.text.rectangle"
            )

            if let cert = nextCertificate {
                let info = cert.expiration?.expirationInfo()
                HStack(spacing: 10) {
                    KoraProgressRing(
                        progress: ringProgress(for: cert),
                        tint: info?.color ?? KoraPalette.accent,
                        lineWidth: 5,
                        size: 44,
                        label: daysLabel(for: cert)
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cert.nickname ?? (cert.uuid.map { String($0.prefix(8)) } ?? "KORA"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .lineLimit(1)
                        if let expiration = cert.expiration {
                            Text(String.localized("Expires %@", arguments: shortDate(expiration)))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        if cert.isDefault == true {
                            KoraPill(text: .localized("Default"), tint: KoraPalette.accent)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                KoraEmptyState(
                    symbol: "person.badge.key",
                    title: .localized("No certificates yet"),
                    message: .localized("Add a certificate to start signing apps."),
                    actionTitle: nil,
                    action: nil
                )
            }

            if expiredCount > 0 {
                KoraSeparator()
                Label(
                    String.localized("%lld certificate(s) expired or revoked", arguments: expiredCount),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)
            }

            NavigationLink {
                CertificatesView()
            } label: {
                KoraRowLabel(
                    title: nextCertificate == nil
                        ? String.localized("Add certificate")
                        : String.localized("Manage certificates"),
                    symbol: nextCertificate == nil ? "plus" : "slider.horizontal.3",
                    tint: KoraPalette.accent
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func ringProgress(for cert: CertificatePair) -> Double {
        guard let expiration = cert.expiration else { return 1 }
        let total: TimeInterval = 365 * 24 * 60 * 60
        let left = max(0, expiration.timeIntervalSince(Date()))
        return min(1, left / total)
    }

    private func daysLabel(for cert: CertificatePair) -> String {
        guard let expiration = cert.expiration else { return "—" }
        let days = Int(max(0, expiration.timeIntervalSince(Date())) / 86400)
        return "\(days)d"
    }

    private func shortDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = KoraLanguage.current.locale
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    // MARK: - Thao tác nhanh

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 7) {
            KoraCardTitle(title: .localized("Quick actions"), symbol: "bolt.fill")
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 8
            ) {
                KoraQuickTile(title: .localized("Import IPA"), symbol: "square.and.arrow.down", tint: .blue) {
                    route = .pick
                }
                KoraQuickTile(title: .localized("Import queue"), symbol: "list.bullet.rectangle", tint: .indigo) {
                    route = .queue
                }
                KoraQuickTile(title: .localized("Tools"), symbol: "wrench.and.screwdriver.fill", tint: .orange) {
                    route = .tools
                }
                KoraQuickTile(title: .localized("Backup & restore"), symbol: "externaldrive.fill", tint: .teal) {
                    route = .backup
                }
                KoraQuickTile(title: .localized("Language"), symbol: "globe", tint: .pink) {
                    route = .language
                }
                KoraQuickTile(title: "Nâng cao", symbol: "wand.and.stars", tint: .gray) {
                    route = .advanced
                }
            }
        }
    }

    // MARK: - Hàng đợi

    private var queueBlock: some View {
        KoraCardBox {
            KoraCardTitle(
                title: .localized("Import queue"),
                subtitle: String.localized("%lld waiting · %lld done · %lld failed",
                                           arguments: queue.waitingCount, queue.doneCount, queue.failedCount),
                symbol: "list.bullet.rectangle"
            )

            ProgressView(value: queueProgress)
                .tint(KoraPalette.accent)

            HStack(spacing: 8) {
                if queue.busy {
                    ProgressView()
                        .progressViewStyle(.circular)
                }
                Text(.localized("Importing…"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .opacity(queue.busy ? 1 : 0)
                Spacer(minLength: 0)
                KoraGhostButton(title: .localized("Open queue"), symbol: "arrow.up.right") {
                    route = .queue
                }
            }
        }
    }

    private var queueProgress: Double {
        guard !queue.items.isEmpty else { return 0 }
        return Double(queue.doneCount + queue.failedCount) / Double(queue.items.count)
    }

    // MARK: - Hoạt động gần đây

    private struct Event: Identifiable {
        let id: String
        let name: String
        let identifier: String?
        let detail: String
        let date: Date
        let symbol: String
        let tint: Color
    }

    private var events: [Event] {
        var rows: [Event] = []

        for app in signed.prefix(20) {
            rows.append(
                Event(
                    id: "signed-\(app.uuid ?? UUID().uuidString)",
                    name: app.name ?? String.localized("Unknown"),
                    identifier: app.identifier,
                    detail: .localized("Signed"),
                    date: app.date ?? Date(),
                    symbol: "checkmark.seal.fill",
                    tint: .green
                )
            )
        }

        for app in imported.prefix(20) {
            rows.append(
                Event(
                    id: "imported-\(app.uuid ?? UUID().uuidString)",
                    name: app.name ?? String.localized("Unknown"),
                    identifier: app.identifier,
                    detail: .localized("Imported"),
                    date: app.date ?? Date(),
                    symbol: "tray.and.arrow.down.fill",
                    tint: .blue
                )
            )
        }

        return Array(rows.sorted { $0.date > $1.date }.prefix(6))
    }

    private var activityBlock: some View {
        KoraCardBox {
            KoraCardTitle(
                title: .localized("Recent activity"),
                subtitle: .localized("Your latest imports and signed apps."),
                symbol: "clock.arrow.circlepath"
            )

            if events.isEmpty {
                KoraEmptyState(
                    symbol: "clock",
                    title: .localized("No activity yet"),
                    message: .localized("Import an IPA to see your activity here."),
                    actionTitle: nil,
                    action: nil
                )
            } else {
                let list = events
                VStack(spacing: 0) {
                    ForEach(list) { event in
                        HStack(spacing: 9) {
                            KoraIconBadge(symbol: event.symbol, tint: event.tint, size: 25)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(event.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .lineLimit(1)
                                Text("\(event.detail) · \(relative(event.date))")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 6)
                            Text(event.identifier ?? "")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 78, alignment: .trailing)
                        }
                        .padding(.vertical, 6)

                        if event.id != list.last?.id {
                            KoraSeparator()
                        }
                    }
                }
            }
        }
    }

    private func relative(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = KoraLanguage.current.locale
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
