//
//  SigningEntitlementsView.swift
//  Feather
//
//  Created by samara on 20.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct SigningEntitlementsView: View {
	@State private var _isAddingPresenting = false
	@State private var _errorMessage: String?
	
	@Binding var bindingValue: URL?
	
	// MARK: Body
	var body: some View {
		NBList(.localized("Entitlements")) {
			if let ent = bindingValue {
				Section {
					HStack(spacing: 10) {
						Image(systemName: "doc.plaintext")
							.foregroundStyle(.orange)
						VStack(alignment: .leading, spacing: 2) {
							Text(ent.lastPathComponent)
								.lineLimit(1)
								.truncationMode(.middle)
							Text(_summary(for: ent))
								.font(.caption)
								.foregroundStyle(.secondary)
						}
					}
					
					Button {
						_isAddingPresenting = true
					} label: {
						Label("Đổi file", systemImage: "arrow.triangle.2.circlepath")
					}
				} footer: {
					Text("Quyền trong file này được gộp THÊM vào quyền của hồ sơ (hồ sơ vẫn là luật).")
				}
				
				Section {
					Button(.localized("Delete"), role: .destructive) {
						FileManager.default.deleteStored(ent) { _ in
							bindingValue = nil
						}
					}
				}
			} else {
				Section {
					Button(.localized("Select entitlements file")) {
						_isAddingPresenting = true
					}
				} footer: {
					Text("Không bắt buộc: bỏ trống thì app vẫn nhận đủ quyền mà chứng chỉ/hồ sơ cấp, cộng quyền nhúng trong binary.")
				}
			}
		}
		.sheet(isPresented: $_isAddingPresenting) {
			FileImporterRepresentableView(
				allowedContentTypes: [.xmlPropertyList, .plist, .entitlements],
				onDocumentsPicked: { urls in
					guard let selectedFileURL = urls.first else { return }
					
					// Kiểm tra trước khi lưu: phải là plist dạng Dictionary (key → giá trị)
					let data = try? Data(contentsOf: selectedFileURL)
					let dict = (data.flatMap {
						try? PropertyListSerialization.propertyList(from: $0, options: [], format: nil)
					}) as? [String: Any]
					
					guard let dict, !dict.isEmpty else {
						_errorMessage = "File không dùng được: cần plist dạng Dictionary (key → giá trị)."
						return
					}
					
					FileManager.default.moveAndStore(selectedFileURL, with: "FeatherEntitlement") { url in
						bindingValue = url
					}
				}
			)
			.ignoresSafeArea()
		}
		.alert("Entitlements", isPresented: Binding(
			get: { _errorMessage != nil },
			set: { if !$0 { _errorMessage = nil } }
		)) {
			Button("OK", role: .cancel) { _errorMessage = nil }
		} message: {
			Text(_errorMessage ?? "")
		}
	}
	
	// MARK: - Helpers
	
	private func _summary(for url: URL) -> String {
		guard
			let data = try? Data(contentsOf: url),
			let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any]
		else {
			return "Không đọc được nội dung file"
		}
		let keys = dict.keys.sorted().joined(separator: ", ")
		return "\(dict.count) quyền: \(keys)"
	}
}
