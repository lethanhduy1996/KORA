//
//  KoraLicensesView.swift
//  KORA
//
//  Trang giấy phép và ghi công: liệt kê các thành phần mã nguồn mở
//  được dùng trong ứng dụng, kèm giấy phép tương ứng.
//

import SwiftUI
import NimbleViews

struct KoraLicensesView: View {
    private struct Component: Identifiable {
        let id = UUID()
        let name: String
        let role: String
        let license: String
    }

    private let components: [Component] = [
        .init(name: "NimbleKit", role: String.localized("Interface components"), license: "MIT"),
        .init(name: "Zsign", role: String.localized("Package signing engine"), license: "GPL-3.0"),
        .init(name: "IDeviceKitten", role: String.localized("On-device installation"), license: "MIT"),
        .init(name: "AltSourceKit", role: String.localized("Source repositories"), license: "MIT"),
        .init(name: "OpenSSL", role: String.localized("Cryptography"), license: "Apache-2.0")
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: KoraMetrics.blockSpacing) {
                KoraCardBox {
                    KoraCardTitle(
                        title: .localized("Licenses & credits"),
                        subtitle: .localized("Open-source components used in this app."),
                        symbol: "doc.text"
                    )

                    VStack(spacing: 0) {
                        ForEach(components) { component in
                            HStack(spacing: 9) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(component.name)
                                        .font(.system(size: 13, weight: .medium))
                                    Text(component.role)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                KoraPill(text: component.license, tint: KoraPalette.accent)
                            }
                            .padding(.vertical, 6)

                            if component.id != components.last?.id {
                                KoraSeparator()
                            }
                        }
                    }
                }

                KoraCardBox {
                    Text(String.localized("© %@ KORA. All rights reserved.", arguments: "2026–2027 · Duy Lê Thành ·"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text(.localized("Parts of this application are distributed under the GNU General Public License version 3."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, KoraMetrics.gutter)
            .padding(.vertical, 10)
        }
        .background(KoraPalette.canvas)
        .navigationTitle(.localized("Licenses"))
        .navigationBarTitleDisplayMode(.inline)
    }
}
