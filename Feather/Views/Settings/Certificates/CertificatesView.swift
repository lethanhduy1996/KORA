//
//  CertificatesView.swift
//  Feather
//
//  Created by samara on 15.04.2025.
//

import SwiftUI
import NimbleViews

// MARK: - View
struct CertificatesView: View {
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	
	@AppStorage(WebCertificateClaim.endpointKey) private var webEndpoint = ""
	@State private var webEndpointDraft = ""
	@State private var showWebEndpoint = false
	@State private var _isAddingPresenting = false
	@State private var _isRenamingPresenting = false
	@State private var _isSelectedInfoPresenting: CertificatePair?
	@State private var _certToRename: CertificatePair?
    @State private var pendingDelete: CertificatePair?
	@State private var _newNickname: String = ""

	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	//
	private var _bindingSelectedCert: Binding<Int>?
	private var _selectedCertBinding: Binding<Int> {
		_bindingSelectedCert ?? $_storedSelectedCert
	}
	
	init(selectedCert: Binding<Int>? = nil) {
		self._bindingSelectedCert = selectedCert
	}
	
	// MARK: Body
	var body: some View {
		NBGrid {
			ForEach(Array(_certificates.enumerated()), id: \.element.uuid) { index, cert in
				_cellButton(for: cert, at: index)
			}
		}
		.navigationTitle(.localized("Certificates"))
		.overlay {
			if _certificates.isEmpty {
				if #available(iOS 17, *) {
					ContentUnavailableView {
						Label(.localized("No Certificates"), systemImage: "questionmark.folder.fill")
					} description: {
						Text(.localized("Get started signing by importing your first certificate."))
					} actions: {
						Button {
							_isAddingPresenting = true
						} label: {
							NBButton(.localized("Import"), style: .text)
						}
					}
				}
			}
		}
		.toolbar {
			if _bindingSelectedCert == nil {
				NBToolbarButton(
					systemImage: "cloud",
					style: .icon,
					placement: .topBarTrailing
				) {
					webEndpointDraft = webEndpoint
					showWebEndpoint = true
				}
				NBToolbarButton(
					systemImage: "plus",
					style: .icon,
					placement: .topBarTrailing
				) {
					_isAddingPresenting = true
				}
			}
		}
		.sheet(isPresented: $showWebEndpoint) {
			NavigationStack {
				Form {
					Section("Máy chủ nhận chứng chỉ") {
						TextField("https://ten-mien/api/certificates/claim", text: $webEndpointDraft)
							.keyboardType(.URL)
							.textInputAutocapitalization(.never)
							.autocorrectionDisabled()
						Text("Nhập địa chỉ HTTPS của website ký do bạn tin cậy. Sau khi ký trên web, mở liên kết nhận để KORA tự động nhập chứng chỉ đã cấp.")
							.font(.footnote)
							.foregroundStyle(.secondary)
					}
					Section {
						Button("Xóa cấu hình", role: .destructive) {
							webEndpoint = ""
							showWebEndpoint = false
						}
					}
				}
				.navigationTitle("Nhận từ web")
				.navigationBarTitleDisplayMode(.inline)
				.toolbar {
					ToolbarItem(placement: .cancellationAction) {
						Button("Hủy") { showWebEndpoint = false }
					}
					ToolbarItem(placement: .confirmationAction) {
						Button("Lưu") {
							if let url = WebCertificateClaim.endpoint(webEndpointDraft) {
								webEndpoint = url.absoluteString
								showWebEndpoint = false
							}
						}
						.disabled(WebCertificateClaim.endpoint(webEndpointDraft) == nil)
					}
				}
			}
		}
		.sheet(item: $_isSelectedInfoPresenting) { cert in
			CertificatesInfoView(cert: cert, useForSigning: _bindingSelectedCert == nil && _certificates.firstIndex(of: cert) != _storedSelectedCert ? {
                guard let index = _certificates.firstIndex(of: cert) else { return }
                _storedSelectedCert = index
                _isSelectedInfoPresenting = nil
            } : nil)
		}
		.sheet(isPresented: $_isAddingPresenting) {
			CertificatesAddView()
				.presentationDetents([.medium])
		}
        .alert("Xóa chứng chỉ?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { item in
            Button("Xóa", role: .destructive) { Storage.shared.deleteCertificate(for: item) }
            Button("Hủy", role: .cancel) {}
        } message: { item in Text(item.nickname ?? "Chứng chỉ này sẽ bị xóa khỏi KORA.") }
        .alert(.localized("Change Nickname"), isPresented: $_isRenamingPresenting, presenting: _certToRename) { cert in
			TextField(.localized("Nickname"), text: $_newNickname)
			Button(.localized("Cancel"), role: .cancel) { }
			Button(.localized("OK")) {
				cert.nickname = _newNickname.isEmpty ? nil : _newNickname
				Storage.shared.saveContext()
			}
		}
	}
}

// MARK: - View extension
extension CertificatesView {
	@ViewBuilder
	private func _cellButton(for cert: CertificatePair, at index: Int) -> some View {
        let active = _selectedCertBinding.wrappedValue == index
        HStack(spacing: 0) {
            Button {
                if let selection = _bindingSelectedCert {
                    selection.wrappedValue = index
                } else {
                    _isSelectedInfoPresenting = cert
                }
            } label: {
                CertificatesCellView(cert: cert)
                    .padding(.leading, 14).padding(.vertical, 10)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(_bindingSelectedCert == nil ? "Xem chi tiết chứng chỉ" : "Chọn chứng chỉ để ký")
            if _bindingSelectedCert == nil {
                Menu {
                    if !active {
                        Button("Dùng để ký", systemImage: "checkmark.seal") { _storedSelectedCert = index }
                    }
                    Button("Đổi tên", systemImage: "pencil") {
                        _newNickname = cert.nickname ?? ""
                        _certToRename = cert
                        _isRenamingPresenting = true
                    }
                    if cert.isDefault != true {
                        Button("Xóa", systemImage: "trash", role: .destructive) { pendingDelete = cert }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                }.accessibilityLabel("Tùy chọn chứng chỉ")
            } else {
                Button { _isSelectedInfoPresenting = cert } label: {
                    Image(systemName: "info.circle").font(.title3).frame(width: 44, height: 44)
                }.buttonStyle(.plain).accessibilityLabel("Xem chi tiết chứng chỉ")
            }
        }
        .padding(.trailing, 4)
        .background(Color(uiColor: .quaternarySystemFill), in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(active ? Color.accentColor : Color.clear, lineWidth: 1.5)
                .allowsHitTesting(false)
        }
    }
}
