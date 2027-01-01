//
//  AboutView.swift
//  KORA
//
//  Thông tin ứng dụng: phiên bản, nhà thiết kế, pháp lý.
//

import SwiftUI
import NimbleViews
import NimbleJSON

// MARK: - View
struct AboutView: View {

	// MARK: Body
	var body: some View {
		NBList(.localized("About")) {
			Section {
				VStack(spacing: 8) {
					FRAppIconView(size: 72)

					Text(Bundle.main.name)
						.font(.title.weight(.bold))

					Text(String.localized("Version %@", arguments: Bundle.main.version))
						.font(.footnote)
						.foregroundStyle(.secondary)
				}
				.padding(.vertical, 6)
			}
			.frame(maxWidth: .infinity)
			.listRowBackground(EmptyView())

			Section {
				HStack {
					Text(.localized("Designer"))
					Spacer()
					Text("Duy Lê Thành")
						.foregroundStyle(.secondary)
				}
				Link(destination: URL(string: "https://t.me/lethanhduyy")!) {
					Label("@lethanhduyy", systemImage: "paperplane.fill")
				}
			} header: {
				Text(.localized("Design"))
			}

			Section {
				NavigationLink {
					KoraLicensesView()
				} label: {
					Label(String.localized("Licenses & credits"), systemImage: "doc.text")
				}

				Text(String.localized("© %@ KORA. All rights reserved.", arguments: "2026–2027 · Duy Lê Thành ·"))
					.font(.footnote)
					.foregroundStyle(.secondary)
			} header: {
				Text(.localized("Legal"))
			}
		}
	}
}
