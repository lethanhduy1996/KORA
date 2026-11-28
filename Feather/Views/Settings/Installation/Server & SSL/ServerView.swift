//
//  ServerView.swift
//  Feather
//
//  Created by samara on 6.05.2025.
//

import SwiftUI
import NimbleJSON
import NimbleViews

// MARK: - Extension: Model
extension ServerView {
	struct ServerPackModel: Decodable {
		var cert: String
		var ca: String
		var key: String
		var info: ServerPackInfo
		
		private enum CodingKeys: String, CodingKey {
			case cert, ca, key1, key2, info
		}
		
		init(from decoder: Decoder) throws {
			let container = try decoder.container(keyedBy: CodingKeys.self)
			cert = try container.decode(String.self, forKey: .cert)
			ca = try container.decode(String.self, forKey: .ca)
			let key1 = try container.decode(String.self, forKey: .key1)
			let key2 = try container.decode(String.self, forKey: .key2)
			key = key1 + key2
			info = try container.decode(ServerPackInfo.self, forKey: .info)
		}
		
		struct ServerPackInfo: Decodable {
			var issuer: Domains
			var domains: Domains
		}
		
		struct Domains: Decodable {
			var commonName: String
			
			private enum CodingKeys: String, CodingKey {
				case commonName = "commonName"
			}
		}
	}
}

// MARK: - View
struct ServerView: View {
	@AppStorage("kora.install.edgeBase") private var edgeBase = ServerInstaller.koraDefaultEdgeBase
    @State private var edgeDraft = ""
    @State private var edgeStatus = ""
    @State private var edgeTesting = false
    @AppStorage("Feather.ipFix") private var _ipFix: Bool = false
	@AppStorage("Feather.serverMethod") private var _serverMethod: Int = 1
	private let _serverMethods: [String] = [.localized("Fully Local"), .localized("Semi Local")]
	
	private let _dataService = NBFetchService()
	private let _serverPackUrl = "https://backloop.dev/pack.json"
	
	// MARK: Body
	var body: some View {
		Group {
			Section {
				Picker(.localized("Server Type"), systemImage: "server.rack", selection: $_serverMethod) {
					ForEach(_serverMethods.indices, id: \.description) { index in
						Text(_serverMethods[index]).tag(index)
					}
				}
				Toggle(.localized("Only use localhost address"), systemImage: "lifepreserver", isOn: $_ipFix)
					.disabled(_serverMethod != 1)
			}
			
            Section("KORA Edge") {
                TextField(ServerInstaller.koraDefaultEdgeBase, text: $edgeDraft)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Lưu máy chủ") {
                    guard let url = ServerInstaller.koraEdgeBase(edgeDraft) else { return }
                    edgeBase = url.absoluteString
                    edgeStatus = "Đã lưu cấu hình."
                }
                .disabled(ServerInstaller.koraEdgeBase(edgeDraft) == nil)
                Button("Kiểm tra kết nối") {
                    guard let base = ServerInstaller.koraEdgeBase(edgeDraft) else { return }
                    edgeTesting = true
                    Task { @MainActor in
                        defer { edgeTesting = false }
                        let start = Date()
                        do {
                            let (_, response) = try await URLSession.shared.data(from: base.appendingPathComponent("health"))
                            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                                edgeStatus = "Máy chủ không sẵn sàng."
                                return
                            }
                            edgeStatus = "Kết nối thành công • \(Int(Date().timeIntervalSince(start) * 1000)) ms"
                        } catch {
                            edgeStatus = "Không thể kết nối."
                        }
                    }
                }.disabled(edgeTesting || ServerInstaller.koraEdgeBase(edgeDraft) == nil)
                if !edgeStatus.isEmpty { Text(edgeStatus).font(.footnote) }
                Button("Khôi phục máy chủ mặc định") {
                    edgeBase = ServerInstaller.koraDefaultEdgeBase
                    edgeDraft = edgeBase
                    _serverMethod = 1
                    edgeStatus = "Đã khôi phục KORA Edge mặc định."
                }
                Text("Dùng chế độ bán cục bộ để gửi metadata tạo manifest; IPA vẫn truyền trên thiết bị. Không gửi chứng chỉ. R2 là dịch vụ riêng, chưa nối với màn cài đặt này.")
                    .font(.footnote).foregroundStyle(.secondary)
            }.onAppear { edgeDraft = edgeBase }
			Section {
				Button(.localized("Update SSL Certificates"), systemImage: "arrow.down.doc") {
					FR.downloadSSLCertificates(from: _serverPackUrl) { success in
						if success {
							DispatchQueue.main.async {
								UIAlertController.showAlertWithOk(
									title: .localized("SSL Certificates"),
									message: .localized("Certificates updated successfully.")
								)
							}
						} else {
							DispatchQueue.main.async {
								UIAlertController.showAlertWithOk(
									title: .localized("SSL Certificates"),
									message: .localized("Failed to download, check your internet connection and try again.")
								)
							}
						}
					}
				}
			}
		}
	}
}
