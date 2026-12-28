//
//  SettingsView.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import NimbleViews
import UIKit
import Darwin
import Nuke
import IDeviceSwift

// MARK: - View
struct SettingsView: View {
    @State private var certificateDetails: CertificatePair?
	@AppStorage("feather.selectedCert") private var _storedSelectedCert: Int = 0
	@State private var _currentIcon: String? = UIApplication.shared.alternateIconName
	
	// MARK: Fetch
	@FetchRequest(
		entity: CertificatePair.entity(),
		sortDescriptors: [NSSortDescriptor(keyPath: \CertificatePair.date, ascending: false)],
		animation: .snappy
	) private var _certificates: FetchedResults<CertificatePair>
	
	private var selectedCertificate: CertificatePair? {
		guard
			_storedSelectedCert >= 0,
			_storedSelectedCert < _certificates.count
		else {
			return nil
		}
		return _certificates[_storedSelectedCert]
	}

    
	// MARK: Body
	var body: some View {
		NBNavigationView(.localized("Settings")) {
			Form {
                KoraSeasonSettings()
                

				Section {
					NavigationLink(destination: AppearanceView()) {
						Label("Chủ đề & màu sắc", systemImage: "paintpalette.fill")
					}
					NavigationLink(destination: AppIconView(currentIcon: $_currentIcon)) {
						Label(.localized("App Icon"), systemImage: "app.badge")
					}
				}
                
				NBSection(.localized("Certificates")) {
                    
					if let cert = selectedCertificate {
						Button { certificateDetails = cert } label: {
                            HStack {
                                CertificatesCellView(cert: cert)
                                Image(systemName: "info.circle").foregroundStyle(.tint)
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .accessibilityHint("Xem chi tiết chứng chỉ")
                        .sheet(item: $certificateDetails) { item in
                            CertificatesInfoView(cert: item)
                        }
					} else {
						Text(.localized("No Certificate"))
							.font(.footnote)
							.foregroundColor(.disabled())
					}
					NavigationLink(destination: CertificatesView()) {
						Label(.localized("Certificates"), systemImage: "checkmark.seal")
					}
                 
				} footer: {
					Text(.localized("Add and manage certificates used for signing applications."))
				}
                
				NBSection(.localized("Features")) {
					NavigationLink(destination: ConfigurationView()) {
						Label("Cấu hình ký IPA", systemImage: "signature")
					}
					NavigationLink(destination: ArchiveView()) {
						Label(.localized("Archive & Compression"), systemImage: "archivebox")
					}
					NavigationLink(destination: InstallationView()) {
						Label(.localized("Installation"), systemImage: "arrow.down.circle")
					}
				} footer: {
					Text(.localized("Configure the apps way of installing, its zip compression levels, and custom modifications to apps."))
				}
                
				_directories()
				_designer()
                
				Section {
					KoraImageCacheRow()
                    NavigationLink(destination: ResetView()) {
						Label(.localized("Reset"), systemImage: "trash")
					}
				} footer: {
					Text(.localized("Reset the applications sources, certificates, apps, and general contents."))
				}
			}
		}
	}
}

// MARK: - View extension
extension SettingsView {
    @ViewBuilder
    private func _designer() -> some View {
        Section("Liên hệ") {
            Link(destination: URL(string: "https://t.me/lethanhduyy")!) {
                HStack {
                    Label("Telegram", systemImage: "paperplane.fill")
                    Spacer()
                    Text("@lethanhduyy").foregroundStyle(.secondary)
                    Image(systemName: "arrow.up.right").font(.caption)
                }
            }
        }
    }

	@ViewBuilder
	private func _directories() -> some View {
		NBSection(.localized("Misc")) {
			Button(.localized("Open Documents"), systemImage: "folder") {
				UIApplication.open(URL.documentsDirectory.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Archives"), systemImage: "folder") {
				UIApplication.open(FileManager.default.archives.toSharedDocumentsURL()!)
			}
			Button(.localized("Open Certificates"), systemImage: "folder") {
				UIApplication.open(FileManager.default.certificates.toSharedDocumentsURL()!)
			}
		} footer: {
			Text(.localized("All of the apps files are contained in the documents directory, here are some quick links to these."))
		}
	}
}


enum KoraImageStore {
    static var disk: DataCache?
    static var memory: Nuke.ImageCache?
}
struct KoraImageCacheRow: View {
    @State private var bytes: Int?
    @State private var confirm = false
    @State private var busy = false
    var body: some View {
        Button {
            confirm = true
        } label: {
            HStack {
                Label("Dọn bộ đệm ảnh", systemImage: "photo.stack")
                Spacer()
                if busy { ProgressView() }
                else if let bytes {
                    Text(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(busy)
        .task { await measure() }
        .confirmationDialog("Chỉ xóa ảnh trong bộ đệm. Dự án, chứng chỉ và tệp đã nhập được giữ nguyên.", isPresented: $confirm, titleVisibility: .visible) {
            Button("Dọn bộ đệm ảnh", role: .destructive) {
                busy = true
                KoraImageStore.memory?.removeAll()
                let cache = KoraImageStore.disk
                Task {
                    await Task.detached(priority: .utility) { cache?.removeAll(); cache?.flush() }.value
                    await measure()
                    busy = false
                }
            }
        }
    }
    private func measure() async {
        let cache = KoraImageStore.disk
        bytes = await Task.detached(priority: .utility) { cache?.totalSize }.value
    }
}
