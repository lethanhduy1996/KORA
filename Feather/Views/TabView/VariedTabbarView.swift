import SwiftUI
import CoreData
import NimbleViews
import NimbleExtensions
import UIKit

enum KoraTheme {
    static let amber = Color(red: 0.89, green: 0.36, blue: 0.10)
    static let ink = Color(red: 0.10, green: 0.12, blue: 0.15)
    static let gold = Color(red: 1, green: 0.74, blue: 0.36)
}

struct KoraMark: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14).fill(KoraTheme.ink)
            Image(systemName: "k.circle.fill")
                .font(.system(size: 29, weight: .heavy))
                .foregroundStyle(KoraTheme.gold)
        }
        .frame(width: 48, height: 48)
        .accessibilityHidden(true)
    }
}

struct KoraBanner: View {
    let title: String
    let subtitle: String
    let symbol: String
    var body: some View {
        HStack(spacing: 15) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.title2.weight(.bold))
                Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.8))
            }
            Spacer(minLength: 8)
            Image(systemName: symbol).font(.system(size: 30, weight: .semibold))
                .foregroundStyle(KoraTheme.gold)
        }
        .foregroundStyle(.white)
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KoraTheme.ink, in: RoundedRectangle(cornerRadius: 21))
    }
}

private enum KoraTab: Hashable, CaseIterable {
    case home, library, sources, certificates, settings
    var title: String {
        switch self {
        case .home: return "Tệp"
        case .library: return "Ứng dụng"
        case .sources: return "Nguồn"
        case .certificates: return "Chứng chỉ"
        case .settings: return "Cài đặt"
        }
    }
    var icon: String {
        switch self {
        case .home: return "folder"
        case .library: return "square.grid.2x2"
        case .sources: return "globe"
        case .certificates: return "checkmark.seal"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct VariedTabbarView: View {
    @State private var selection: KoraTab = .library
    @AppStorage("Feather.userTintColor") private var tintHex = "#E35C1A"
    var body: some View {
        TabView(selection: $selection) {
            KoraHomeView(selection: $selection)
                .tabItem { Label(KoraTab.home.title, systemImage: KoraTab.home.icon) }
                .tag(KoraTab.home)
            LibraryView()
                .tabItem { Label(KoraTab.library.title, systemImage: KoraTab.library.icon) }
                .tag(KoraTab.library)
            SourcesView()
                .tabItem { Label(KoraTab.sources.title, systemImage: KoraTab.sources.icon) }
                .tag(KoraTab.sources)
            NBNavigationView("Chứng chỉ") { CertificatesView() }
                .tabItem { Label(KoraTab.certificates.title, systemImage: KoraTab.certificates.icon) }
                .tag(KoraTab.certificates)
            SettingsView()
                .tabItem { Label(KoraTab.settings.title, systemImage: KoraTab.settings.icon) }
                .tag(KoraTab.settings)
        }
        .tint(Color(hex: tintHex))
    }
}

private struct KoraHomeView: View {
    @Binding var selection: KoraTab
    @Environment(\.openURL) private var openURL
    @State private var showFileError = false
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Imported.date, ascending: false)]) private var imported: FetchedResults<Imported>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \Signed.date, ascending: false)]) private var signed: FetchedResults<Signed>
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)]) private var certificates: FetchedResults<CertificatePair>
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 13) {
                        KoraMark()
                        VStack(alignment: .leading, spacing: 3) {
                            Text("KORA").font(.system(size: 28, weight: .black, design: .rounded))
                            Text("Tệp và kho lưu trữ").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { selection = .settings } label: {
                            Image(systemName: "slider.horizontal.3").font(.title3.weight(.semibold)).padding(12)
                        }.buttonStyle(.bordered).accessibilityLabel("Cài đặt")
                    }
                    fileAction("Tệp KORA", "Tài liệu", "folder", URL.documentsDirectory)
                    fileAction("Kho lưu trữ", "IPA đã xuất", "archivebox", FileManager.default.archives)
                    action("Quản lý IPA", "Nhập và ký", "shippingbox", .library)
                    action("Chứng chỉ", "Quản lý chứng chỉ", "key.horizontal", .certificates)
                    Text("KORA • Dựa trên Feather (GPL-3.0)").font(.caption).foregroundStyle(.secondary)
                }
                .padding(20)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationBarHidden(true)
            .alert("Không thể mở thư mục", isPresented: $showFileError) {
                Button("Đóng", role: .cancel) { }
            } message: {
                Text("Mở ứng dụng Tệp và tìm thư mục KORA trong Trên iPhone của tôi.")
            }
        }
    }
    private func fileAction(_ title: String, _ subtitle: String, _ icon: String, _ url: URL) -> some View {
        Button {
            guard let destination = url.toSharedDocumentsURL() else {
                showFileError = true
                return
            }
            openURL(destination) { accepted in
                if !accepted { showFileError = true }
            }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(KoraTheme.amber)
                    .frame(width: 34, height: 34)
                    .background(KoraTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(9)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }
    private func metric(_ title: String, _ count: Int, _ icon: String, _ tab: KoraTab) -> some View {
        Button { selection = tab } label: {
            VStack(alignment: .leading, spacing: 9) {
                Image(systemName: icon).foregroundStyle(KoraTheme.amber)
                Text(count.formatted()).font(.title2.weight(.bold)).monospacedDigit()
                Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }
    private func action(_ title: String, _ subtitle: String, _ icon: String, _ tab: KoraTab) -> some View {
        Button { selection = tab } label: {
            HStack(spacing: 13) {
                Image(systemName: icon).font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(KoraTheme.amber)
                    .frame(width: 34, height: 34)
                    .background(KoraTheme.amber.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            }
            .padding(9)
            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }.buttonStyle(.plain)
    }
}
