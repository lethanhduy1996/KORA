//
//  SigningEntitlementsView.swift
//  Feather
//
//  Created by samara on 20.04.2025.
//

import Foundation
import SwiftUI
import UniformTypeIdentifiers
import NimbleViews

// MARK: - View
struct SigningEntitlementsView: View {
	@State private var _isAddingPresenting = false
	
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
					Text("KORA chỉ sử dụng giá trị được hồ sơ cho phép.")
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
					Text("Có thể để trống. KORA đối chiếu quyền của ứng dụng với hồ sơ trước khi ký.")
				}
			}
		}
		.modifier(KoraEntitlementsImporter(
			isPresented: $_isAddingPresenting,
			selection: $bindingValue
		))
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

// Present from the form, outside rows that SwiftUI can recycle.
struct KoraEntitlementsImporter: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var selection: URL?
    @State private var pendingURL: URL?
    @State private var message: String?

    func body(content: Content) -> some View {
        content
            .disabled(pendingURL != nil)
            .overlay {
                if pendingURL != nil {
                    ProgressView("Đang đọc tệp…")
                        .padding()
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            .fileImporter(isPresented: $isPresented, allowedContentTypes: [.data]) { result in
                do {
                    pendingURL = try KoraPlistCopy.selectedURL(result)
                } catch {
                    message = error.localizedDescription
                }
            }
            .task(id: pendingURL) {
                guard let url = pendingURL else { return }
                defer { if pendingURL == url { pendingURL = nil } }
                do {
                    let copy = try await Task.detached(priority: .userInitiated) {
                        try KoraPlistCopy.store(url)
                    }.value
                    guard !Task.isCancelled else {
                        try? FileManager.default.removeItem(at: copy.deletingLastPathComponent())
                        return
                    }
                    selection = copy
                } catch {
                    if !Task.isCancelled { message = error.localizedDescription }
                }
            }
            .alert("Không thể nhập tệp quyền", isPresented: Binding(
                get: { message != nil },
                set: { if !$0 { message = nil } }
            )) {
                Button("Đóng", role: .cancel) { message = nil }
            } message: {
                Text(message ?? "")
            }
    }
}

// BEGIN KORA PLIST IMPORT
private enum KoraPlistCopy {
    static func selectedURL(_ result: Result<URL, Error>) throws -> URL? {
        do {
            return try result.get()
        } catch {
            let reason = error as NSError
            if reason.domain == NSCocoaErrorDomain && reason.code == CocoaError.Code.userCancelled.rawValue {
                return nil
            }
            throw error
        }
    }

    static func store(_ source: URL) throws -> URL {
        if ["p12", "pfx", "mobileprovision"].contains(source.pathExtension.lowercased()) {
            throw NSError(domain: "KoraPlistCopy", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Đây là tệp chứng chỉ hoặc hồ sơ cấp phép. Bạn có thể nhập tệp ở mục Chứng chỉ."
            ])
        }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: source, options: .mappedIfSafe)
        guard let entries = (try? PropertyListSerialization.propertyList(
            from: data, options: [], format: nil
        )) as? [String: Any], !entries.isEmpty else {
            throw NSError(domain: "KoraPlistCopy", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Hãy chọn tệp plist chứa các cặp khóa và giá trị. Lựa chọn cũ được giữ nguyên."
            ])
        }
        let fm = FileManager.default
        let base = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let folder = base.appendingPathComponent(
            "FeatherEntitlement_" + UUID().uuidString, isDirectory: true
        )
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        let destination = folder.appendingPathComponent(source.lastPathComponent)
        do {
            try data.write(to: destination, options: .atomic)
            return destination
        } catch {
            try? fm.removeItem(at: folder)
            throw error
        }
    }
}
// END KORA PLIST IMPORT
