import SwiftUI

struct KoraProfileRights {
    let values: [String: AnyCodable]

    // The provisioning profile describes the allowed scope, not the app's signed entitlements.
    static let catalog: [String: (String, String)] = [
        "aps-environment": ("Thông báo đẩy", "Môi trường nhận thông báo qua dịch vụ APNs của Apple."),
        "get-task-allow": ("Gỡ lỗi ứng dụng", "Cho phép trình gỡ lỗi kết nối với ứng dụng khi đáp ứng điều kiện của iOS."),
        "keychain-access-groups": ("Nhóm truy cập chuỗi khóa", "Giới hạn nhóm ứng dụng có thể chia sẻ dữ liệu trong Keychain."),
        "com.apple.security.application-groups": ("Nhóm ứng dụng", "Chia sẻ dữ liệu giữa ứng dụng và tiện ích cùng nhóm."),
        "com.apple.developer.associated-domains": ("Tên miền liên kết", "Liên kết ứng dụng với trang web, chẳng hạn để mở liên kết trực tiếp."),
        "com.apple.developer.applesignin": ("Đăng nhập bằng Apple", "Dùng tài khoản Apple để đăng nhập."),
        "com.apple.developer.icloud-services": ("Dịch vụ iCloud", "Các dịch vụ đồng bộ dữ liệu được khai báo cho ứng dụng."),
        "com.apple.developer.icloud-container-identifiers": ("Vùng lưu trữ iCloud", "Danh sách vùng lưu trữ ứng dụng có thể sử dụng."),
        "com.apple.developer.icloud-container-environment": ("Môi trường iCloud", "Phân biệt môi trường phát triển và chính thức."),
        "com.apple.developer.ubiquity-container-identifiers": ("Tài liệu iCloud", "Các vùng chứa tài liệu được phép đồng bộ."),
        "com.apple.developer.ubiquity-kvstore-identifier": ("Đồng bộ cài đặt iCloud", "Mã kho đồng bộ dữ liệu dạng khóa và giá trị."),
        "com.apple.developer.networking.networkextension": ("Tiện ích mạng", "Các loại tiện ích mạng được khai báo. Mở chi tiết để xem từng loại."),
        "com.apple.developer.networking.vpn.api": ("VPN cá nhân", "Cấu hình và quản lý kết nối VPN cá nhân."),
        "com.apple.developer.networking.wifi-info": ("Thông tin Wi-Fi", "Đọc thông tin mạng Wi-Fi khi đáp ứng điều kiện của iOS."),
        "com.apple.developer.networking.HotspotConfiguration": ("Cấu hình Wi-Fi", "Đề nghị kết nối thiết bị với mạng Wi-Fi."),
        "com.apple.developer.networking.multicast": ("Truyền dữ liệu đa điểm", "Trao đổi dữ liệu với nhiều thiết bị trên mạng nội bộ."),
        "com.apple.developer.nfc.readersession.formats": ("Đọc thẻ NFC", "Các định dạng phiên đọc thẻ NFC được khai báo."),
        "com.apple.developer.healthkit": ("Dữ liệu sức khỏe", "Tích hợp HealthKit. Người dùng vẫn cần cấp quyền cho từng loại dữ liệu."),
        "com.apple.developer.homekit": ("Nhà thông minh", "Tích hợp thiết bị nhà thông minh qua HomeKit."),
        "com.apple.developer.siri": ("Trợ lý Siri", "Tích hợp các tác vụ của ứng dụng với Siri."),
        "com.apple.developer.game-center": ("Trung tâm trò chơi", "Sử dụng các tính năng của Game Center."),
        "com.apple.developer.in-app-payments": ("Thanh toán Apple Pay", "Các mã đơn vị chấp nhận thanh toán Apple Pay."),
        "com.apple.developer.pass-type-identifiers": ("Thẻ trong Ví Apple", "Các loại thẻ trong Ví mà ứng dụng có thể quản lý."),
        "com.apple.developer.usernotifications.critical-alerts": ("Cảnh báo quan trọng", "Gửi cảnh báo quan trọng khi người dùng cho phép."),
        "com.apple.developer.usernotifications.time-sensitive": ("Thông báo nhạy cảm về thời gian", "Gửi thông báo cần được chú ý kịp thời."),
        "com.apple.developer.usernotifications.communication": ("Thông báo liên lạc", "Hiển thị thông tin người gửi trong thông báo liên lạc."),
        "com.apple.developer.default-data-protection": ("Bảo vệ dữ liệu", "Mức bảo vệ mặc định cho tệp của ứng dụng."),
        "com.apple.developer.family-controls": ("Kiểm soát gia đình", "Tích hợp các tính năng quản lý thời gian sử dụng thiết bị."),
        "com.apple.developer.devicecheck.appattest-environment": ("Xác thực ứng dụng", "Môi trường xác thực App Attest."),
        "com.apple.developer.kernel.increased-memory-limit": ("Tăng giới hạn bộ nhớ", "Cho phép dùng thêm bộ nhớ trên thiết bị hỗ trợ."),
        "com.apple.developer.kernel.extended-virtual-addressing": ("Mở rộng không gian địa chỉ", "Dùng không gian địa chỉ ảo lớn hơn trên thiết bị hỗ trợ."),
        "com.apple.developer.carplay-audio": ("Âm thanh CarPlay", "Tích hợp ứng dụng âm thanh với CarPlay."),
        "com.apple.developer.maps": ("Bản đồ", "Khai báo khả năng cung cấp chỉ đường."),
        "com.apple.developer.ClassKit-environment": ("Lớp học", "Môi trường tích hợp ClassKit."),
        "com.apple.developer.weatherkit": ("Thời tiết", "Truy cập dịch vụ WeatherKit."),
        "beta-reports-active": ("Báo cáo thử nghiệm", "Khai báo báo cáo thử nghiệm qua TestFlight."),
        "application-identifier": ("Mã ứng dụng", "Tiền tố và mã ứng dụng mà hồ sơ áp dụng."),
        "com.apple.developer.team-identifier": ("Mã nhóm phát triển", "Nhóm phát triển gắn với hồ sơ.")
    ]

    static let identifiers = ["application-identifier", "com.apple.developer.team-identifier"]
    var keys: [String] { values.keys.filter { !Self.identifiers.contains($0) } }
    static func title(_ key: String) -> String { catalog[key]?.0 ?? "Quyền khác" }

    static func status(_ value: Any?) -> String {
        guard let value else { return "Không thấy" }
        if let flag = value as? Bool { return flag ? "Cho phép" : "Tắt" }
        if let text = value as? String {
            switch text.lowercased() {
            case "": return "Để trống"
            case "development": return "Phát triển"
            case "production": return "Chính thức"
            case "*": return "Ký tự đại diện"
            default: return text.contains("*") ? "Theo mẫu" : "Có cấu hình"
            }
        }
        if let list = value as? [Any] { return list.isEmpty ? "Danh sách trống" : "\(list.count) mục" }
        if let dict = value as? [String: Any] { return dict.isEmpty ? "Để trống" : "\(dict.count) mục" }
        return "Xem giá trị"
    }
}

struct CertificatesInfoEntitlementView: View {
    let entitlements: [String: AnyCodable]
    @State private var search = ""
    @State private var showMissing = false
    private var rights: KoraProfileRights { KoraProfileRights(values: entitlements) }

    private func matching(_ keys: [String]) -> [String] {
        keys.filter { key in
            search.isEmpty || key.localizedStandardContains(search) ||
            KoraProfileRights.title(key).localizedStandardContains(search) ||
            (KoraProfileRights.catalog[key]?.1.localizedStandardContains(search) ?? false)
        }.sorted { a, b in
            let left = KoraProfileRights.title(a)
            let right = KoraProfileRights.title(b)
            return left == right ? a < b : left.localizedStandardCompare(right) == .orderedAscending
        }
    }

    var body: some View {
        let present = matching(rights.keys)
        let missing = matching(KoraProfileRights.catalog.keys.filter {
            entitlements[$0] == nil && !KoraProfileRights.identifiers.contains($0)
        })
        let identifiers = matching(KoraProfileRights.identifiers.filter { entitlements[$0] != nil })
        List {
            Section {
                Toggle("Hiện cả quyền không thấy trong hồ sơ", isOn: $showMissing)
                    .font(.subheadline)
            } footer: {
                Text("Hồ sơ quy định phạm vi được phép khi ký. Ứng dụng có thể dùng ít quyền hơn và vẫn cần người dùng cấp quyền trên iOS.")
            }
            if !present.isEmpty {
                ForEach(["Dữ liệu và đồng bộ", "Dịch vụ hệ thống", "Quyền khác"], id: \.self) { title in
                    let keys = present.filter { category($0) == title }
                    if !keys.isEmpty {
                        Section(title + " · \(keys.count)") {
                            ForEach(keys, id: \.self) { key in entry(key) }
                        }
                    }
                }
            }
            if !identifiers.isEmpty {
                Section("Thông tin định danh") {
                    ForEach(identifiers, id: \.self) { key in entry(key) }
                }
            }
            if showMissing || !search.isEmpty {
                if !missing.isEmpty {
                    Section("Không thấy trong hồ sơ · \(missing.count)") {
                        ForEach(missing, id: \.self) { key in entry(key) }
                    }
                }
            }
            if present.isEmpty && identifiers.isEmpty && (missing.isEmpty || (!showMissing && search.isEmpty)) {
                Text(search.isEmpty ? "Hồ sơ không khai báo quyền." : "Không tìm thấy quyền phù hợp.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Quyền của hồ sơ")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Tìm tên quyền hoặc mã gốc")
        .autocorrectionDisabled()
    }

    private func category(_ key: String) -> String {
        if ["icloud", "ubiquity", "keychain", "application-groups"].contains(where: { key.contains($0) }) { return "Dữ liệu và đồng bộ" }
        return KoraProfileRights.catalog[key] == nil ? "Quyền khác" : "Dịch vụ hệ thống"
    }

    private func entry(_ key: String) -> some View {
        let raw = entitlements[key]?.value
        let item = KoraProfileRights.catalog[key]
        return DisclosureGroup {
            if let explanation = item?.1 {
                Text(explanation).font(.subheadline)
            }
            Text(key).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            if let raw {
                CertificatesInfoEntitlementCellView(key: "Giá trị gốc", value: raw)
                if String(describing: raw).contains("*") {
                    Text("Dấu * biểu thị phạm vi theo mẫu. Hãy đối chiếu với mã cụ thể của ứng dụng.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(item?.0 ?? "Quyền khác").font(.body.weight(.medium))
                if item == nil { Text(key).font(.caption).foregroundStyle(.secondary) }
                Text(KoraProfileRights.identifiers.contains(key) ? (raw as? String ?? "Xem giá trị") : KoraProfileRights.status(raw)).font(.caption)
                    .foregroundColor(raw == nil ? Color.secondary : Color.accentColor)
            }
        }
    }
}
