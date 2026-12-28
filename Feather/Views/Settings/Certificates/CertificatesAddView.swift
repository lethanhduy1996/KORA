//
//  CertificatesAddView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import Security
import CoreData
import Zsign
import NimbleViews
import UniformTypeIdentifiers

// MARK: - View
struct CertificatesAddView: View {
	@Environment(\.dismiss) private var dismiss
	
	@State private var _p12URL: URL? = nil
	@State private var _provisionURL: URL? = nil
	@State private var _p12Password: String = ""
	@State private var _certificateName: String = ""
	
	@State private var _isImportingP12Presenting = false
	@State private var _isImportingMobileProvisionPresenting = false
	
	@FetchRequest(entity: CertificatePair.entity(), sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)]) private var existing: FetchedResults<CertificatePair>
    @State private var pickSet = false
    @State private var candidates: [URL] = []
    @State private var notice = ""
    @State private var chooseMatch = false
    @State private var working = false

    var saveButtonDisabled: Bool {
		working || _p12URL == nil || (_provisionURL == nil && candidates.isEmpty)
	}
	
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("New Certificate"), displayMode: .inline) {
			Form {
				NBSection(.localized("Files")) {
                    Button("Ghép P12 với hồ sơ phù hợp") { pickSet = true }
                    if let file = _p12URL { Text(file.lastPathComponent).font(.caption).foregroundStyle(.secondary) }
                    if let file = _provisionURL { Text(file.lastPathComponent).font(.caption).foregroundStyle(.secondary) }
                    if !candidates.isEmpty { Text("Nhập mật khẩu nếu có rồi nhấn Lưu để đối chiếu \(candidates.count) hồ sơ.").font(.caption) }
                    if working { ProgressView("Đang kiểm tra…") }
					_importButton(.localized("Import Certificate File"), file: _p12URL) {
						_isImportingP12Presenting = true
					}
					_importButton(.localized("Import Provisioning File"), file: _provisionURL) {
						_isImportingMobileProvisionPresenting = true
					}
				}
				NBSection(.localized("Password")) {
					SecureField(.localized("Enter Password"), text: $_p12Password)
				} footer: {
					Text(.localized("Enter the password associated with the private key. Leave it blank if theres no password required."))
				}
				
				Section {
					TextField(.localized("Nickname (Optional)"), text: $_certificateName)
				}
			}
			.toolbar {
				NBToolbarButton(role: .cancel)
				
				NBToolbarButton(
					.localized("Save"),
					style: .text,
					placement: .confirmationAction,
					isDisabled: saveButtonDisabled
				) {
					_saveCertificate()
				}
			}
			.disabled(working)
            .alert("Chứng chỉ", isPresented: Binding(get: { !notice.isEmpty }, set: { if !$0 { notice = "" } })) {
                Button("Đóng") {}
            } message: { Text(notice) }
            .confirmationDialog("Chọn hồ sơ khớp", isPresented: $chooseMatch, titleVisibility: .visible) {
                ForEach(candidates, id: \.self) { url in
                    Button(url.lastPathComponent) { _provisionURL = url; candidates = [] }
                }
            }
            .sheet(isPresented: $pickSet) {
                KoraCertificatePicker { urls in
                    pickSet = false
                    guard !urls.isEmpty else { return }
                    let keys = urls.filter { ["p12","pfx"].contains($0.pathExtension.lowercased()) }
                    let profiles = urls.filter { $0.pathExtension.lowercased() == "mobileprovision" }
                    guard keys.count == 1, !profiles.isEmpty else {
                        notice = "Chọn một tệp P12 và ít nhất một tệp .mobileprovision cùng lúc."
                        return
                    }
                    _p12URL = keys.first
                    _provisionURL = nil
                    candidates = profiles
                }
            }
            .sheet(isPresented: $_isImportingP12Presenting) {
				FileImporterRepresentableView(
					allowedContentTypes: [.p12],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self._p12URL = selectedFileURL
					}
				)
				.ignoresSafeArea()
			}
			.sheet(isPresented: $_isImportingMobileProvisionPresenting) {
				FileImporterRepresentableView(
					allowedContentTypes: [.mobileProvision],
					onDocumentsPicked: { urls in
						guard let selectedFileURL = urls.first else { return }
						self.candidates = []
                        self._provisionURL = selectedFileURL
					}
				)
				.ignoresSafeArea()
			}
		}
	}
}

// MARK: - Extension: View
extension CertificatesAddView {
	@ViewBuilder
	private func _importButton(
		_ title: String,
		file: URL?,
		action: @escaping () -> Void
	) -> some View {
		Button(title) {
			action()
		}
		.foregroundColor(file == nil ? .accentColor : .disabled())
		.disabled(working)
		.animation(.easeInOut(duration: 0.3), value: file != nil)
	}
}

// MARK: - Extension: View (import)
extension CertificatesAddView {
	private func _saveCertificate() {
        guard !working, let p12 = _p12URL else { return }
        let password = _p12Password
        let files = _provisionURL.map { [$0] } ?? candidates
        let old = existing.compactMap { item -> [URL]? in
            guard let a = Storage.shared.getFile(.certificate, from: item),
                  let b = Storage.shared.getFile(.provision, from: item) else { return nil }
            return [a,b]
        }
        working = true
        Task { @MainActor in
            do {
                let matches = try await Task.detached(priority: .userInitiated) {
                    try KoraPairCheck.find(p12, password: password, files: files, old: old)
                }.value
                guard matches.count == 1, let profile = matches.first else {
                    working = false
                    candidates = matches
                    chooseMatch = true
                    return
                }
                FR.handleCertificateFiles(p12URL: p12, provisionURL: profile, p12Password: password, certificateName: _certificateName) { error in
                    DispatchQueue.main.async {
                        working = false
                        if let error { notice = error.localizedDescription } else { dismiss() }
                    }
                }
            } catch { working = false; notice = error.localizedDescription }
        }
    }
}

private enum KoraPairCheck {
    struct Issue: LocalizedError {
        let text: String
        var errorDescription: String? { text }
    }
    static func find(_ key: URL, password: String, files: [URL], old: [[URL]]) throws -> [URL] {
        let bytes = try Data(contentsOf: key)
        var items: CFArray?
        let options = [kSecImportExportPassphrase as String: password] as CFDictionary
        guard SecPKCS12Import(bytes as CFData, options, &items) == errSecSuccess,
              let rows = items as? [[String: Any]], rows.count == 1,
              let raw = rows[0][kSecImportItemIdentity as String],
              CFGetTypeID(raw as CFTypeRef) == SecIdentityGetTypeID() else {
            throw Issue(text: "Không mở được P12. Kiểm tra mật khẩu và tệp đã chọn.")
        }
        var cert: SecCertificate?
        guard SecIdentityCopyCertificate(raw as! SecIdentity, &cert) == errSecSuccess, let cert else {
            throw Issue(text: "Không đọc được chứng chỉ trong P12.")
        }
        let leaf = SecCertificateCopyData(cert) as Data
        let matches = files.filter {
            let allowed = CertificateReader($0).decoded?.DeveloperCertificates ?? []
            return allowed.contains(leaf)
        }
        guard !matches.isEmpty else { throw Issue(text: "Không có hồ sơ nào chứa chứng chỉ này.") }
        if matches.count == 1, let one = matches.first,
           old.contains(where: { FileManager.default.contentsEqual(atPath: $0[0].path, andPath: key.path) &&
                                 FileManager.default.contentsEqual(atPath: $0[1].path, andPath: one.path) }) {
            throw Issue(text: "Cặp P12 và hồ sơ này đã có trong KORA.")
        }
        return matches
    }
}

private struct KoraCertificatePicker: UIViewControllerRepresentable {
    let done: ([URL]) -> Void
    final class Handler: NSObject, UIDocumentPickerDelegate {
        let done: ([URL]) -> Void
        init(_ action: @escaping ([URL]) -> Void) { done = action }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) { done(urls) }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { done([]) }
    }
    func makeCoordinator() -> Handler { Handler(done) }
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let vc = UIDocumentPickerViewController(forOpeningContentTypes: [.data], asCopy: true)
        vc.allowsMultipleSelection = true
        vc.delegate = context.coordinator
        return vc
    }
    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}
}
