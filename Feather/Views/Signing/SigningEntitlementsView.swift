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
					NavigationLink {
						SigningEntitlementsDetailView(url: ent)
					} label: {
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
									.lineLimit(3)
							}
							Spacer(minLength: 0)
						}
						.contentShape(Rectangle())
					}
					
					Button {
						_isAddingPresenting = true
					} label: {
						Label("Đổi file", systemImage: "arrow.triangle.2.circlepath")
					}
				} footer: {
					Text("Bấm vào tên file để XEM LẠI toàn bộ quyền bên trong. Quyền trong file này được gộp THÊM vào quyền của hồ sơ (hồ sơ vẫn là luật).")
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

// MARK: - Detail: xem lại nội dung file entitlements

struct SigningEntitlementsDetailView: View {
	let url: URL
	var showsDoneButton: Bool = false
	
	@Environment(\.dismiss) private var _dismiss
	@State private var _entries: [Entry] = []
	@State private var _raw: String?
	@State private var _error: String?
	
	struct Entry: Identifiable {
		let id: String
		let value: String
	}
	
	var body: some View {
		List {
			if let _error {
				Section {
					Label(_error, systemImage: "exclamationmark.triangle")
						.foregroundStyle(.red)
				}
			}
			
			if !_entries.isEmpty {
				Section {
					ForEach(_entries) { entry in
						VStack(alignment: .leading, spacing: 3) {
							Text(entry.id)
								.font(.system(.footnote, design: .monospaced))
								.foregroundStyle(.orange)
							Text(entry.value)
								.font(.system(.footnote, design: .monospaced))
								.foregroundStyle(.primary)
								.textSelection(.enabled)
						}
						.padding(.vertical, 2)
					}
				} header: {
					Text("\(_entries.count) quyền")
				} footer: {
					Text(url.lastPathComponent)
				}
			}
			
			if let _raw {
				Section {
					NavigationLink {
						ScrollView {
							Text(_raw)
								.font(.system(.caption, design: .monospaced))
								.textSelection(.enabled)
								.frame(maxWidth: .infinity, alignment: .leading)
								.padding()
						}
						.navigationTitle("Plist gốc")
						.navigationBarTitleDisplayMode(.inline)
					} label: {
						Label("Xem plist gốc (XML)", systemImage: "chevron.left.forwardslash.chevron.right")
					}
				}
			}
		}
		.navigationTitle(.localized("Entitlements"))
		.navigationBarTitleDisplayMode(.inline)
		.toolbar {
			if showsDoneButton {
				ToolbarItem(placement: .navigationBarTrailing) {
					Button("Xong") { _dismiss() }
				}
			}
		}
		.onAppear(perform: _load)
	}
	
	// MARK: - Nạp nội dung file
	
	private func _load() {
		_entries = []
		_error = nil
		_raw = nil
		
		guard let data = try? Data(contentsOf: url) else {
			_error = "Không đọc được file \(url.lastPathComponent)"
			return
		}
		
		_raw = String(data: data, encoding: .utf8) ?? data.base64EncodedString()
		
		guard let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
			_error = "File không phải plist dạng Dictionary (key → giá trị)."
			return
		}
		
		_entries = dict.keys.sorted().map { key in
			Entry(id: key, value: _describe(dict[key], indent: 0))
		}
	}
	
	// MARK: - Mô tả giá trị (đệ quy cho mảng / từ điển)
	
	private func _describe(_ value: Any?, indent: Int) -> String {
		guard let value else { return "—" }
		let pad = String(repeating: "  ", count: indent)
		let childPad = String(repeating: "  ", count: indent + 1)
		
		if let array = value as? [Any] {
			if array.isEmpty { return "[]" }
			return "\n" + array.map { "\(pad)  - \(_describe($0, indent: indent + 2))" }.joined(separator: "\n")
		}
		
		if let dict = value as? [String: Any] {
			if dict.isEmpty { return "{}" }
			let sortedKeys = dict.keys.sorted()
			return "\n" + sortedKeys.map { "\(childPad)\($0) = \(_describe(dict[$0], indent: indent + 1))" }.joined(separator: "\n")
		}
		
		if let number = value as? NSNumber {
			if CFGetTypeID(number) == CFBooleanGetTypeID() {
				return number.boolValue ? "true" : "false"
			}
			return number.stringValue
		}
		
		if let data = value as? Data {
			return "<\(data.count) bytes>"
		}
		
		if let date = value as? Date {
			return ISO8601DateFormatter().string(from: date)
		}
		
		return "\(value)"
	}
}
