//
//  CertificatesInfoView.swift
//  Feather
//
//  Created by samara on 20.04.2025.
//

import SwiftUI
import NimbleViews
import Zsign
import Security
import UIKit

// MARK: - View
struct CertificatesInfoView: View {
	@Environment(\.dismiss) var dismiss
	@State var data: Certificate?
	
	var cert: CertificatePair
    var useForSigning: (() -> Void)? = nil
	
	// MARK: Body
	var body: some View {
		NBNavigationView(cert.nickname ?? "Chứng chỉ", displayMode: .inline) {
			Form {
                if let data { KoraBundleCheck(profile: data).id(data.UUID) }
				KoraCertificateAudit(cert: cert, profile: data)
					.id(data?.UUID)
				
				if let data {
					_entitlementsSection(data: data)
					_infoSection(data: data)
					_miscSection(data: data)
				}
				
				Section {
					Button(.localized("Open in Files"), systemImage: "folder") {
						if let url = Storage.shared.getUuidDirectory(for: cert)?.toSharedDocumentsURL() { UIApplication.open(url) }
					}
				}
			}
			.toolbar {
				if let useForSigning {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Dùng để ký", action: useForSigning).font(.subheadline)
                    }
                }
                NBToolbarButton(role: .close)
			}
		}
		.onAppear {
			data = Storage.shared.getProvisionFileDecoded(for: cert)
		}
	}
}

// MARK: - Extension: View
extension CertificatesInfoView {
	@ViewBuilder
	private func _infoSection(data: Certificate) -> some View {
		NBSection(.localized("Info")) {
			_info(.localized("Name"), description: data.Name)
			_info(.localized("AppID Name"), description: data.AppIDName)
			_info(.localized("Team Name"), description: data.TeamName)
		}
		
		Section {
			_info(.localized("Expires"), description: data.ExpirationDate.expirationInfo().formatted)
				.foregroundStyle(data.ExpirationDate.expirationInfo().color)
			
			if let ppq = data.PPQCheck {
				_info(.localized("PPQCheck"), description: ppq ? "Có" : "Không")
			}
		}
	}
	
	@ViewBuilder
	private func _entitlementsSection(data: Certificate) -> some View {
		Section {
            if let entitlements = data.Entitlements {
                NavigationLink {
                    CertificatesInfoEntitlementView(entitlements: entitlements)
                } label: {
                    HStack {
                        Label("Kiểm tra quyền", systemImage: "checklist")
                        Spacer()
                        Text("\(KoraProfileRights(values: entitlements).keys.count) mục").foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Không tìm thấy mục quyền trong hồ sơ.").foregroundStyle(.secondary)
            }
        }
    }
	
	@ViewBuilder
	private func _miscSection(data: Certificate) -> some View {
		NBSection(.localized("Misc")) {
			_disclosure(.localized("Platform"), keys: data.Platform)
			
			if let all = data.ProvisionsAllDevices {
				_info(.localized("Provision All Devices"), description: all ? "Có" : "Không")
			}
			
			if let devices = data.ProvisionedDevices {
				_disclosure(.localized("Provisioned Devices"), keys: devices)
			}
			
			_disclosure(.localized("Team Identifiers"), keys: data.TeamIdentifier)
			
			if let prefix = data.ApplicationIdentifierPrefix{
				_disclosure(.localized("Identifier Prefix"), keys: prefix)
			}
		}
	}
	
	@ViewBuilder
	private func _info(_ title: String, description: String) -> some View {
		LabeledContent(title) {
			Text(description)
		}
		.copyableText(description)
	}
	
	@ViewBuilder
	private func _disclosure(_ title: String, keys: [String]) -> some View {
		DisclosureGroup(title) {
			ForEach(keys, id: \.self) { key in
				Text(key)
					.foregroundStyle(.secondary)
					.copyableText(key)
			}
		}
	}
}


private struct KoraAuditResult: Sendable {
	let identity: String
	let match: Bool?
	let status: String
	let confirmed: Bool

	static func check(url: URL?, password: String, allowed: [Data]) -> Self {
		func failure(_ message: String) -> Self {
			Self(identity: message, match: nil, status: "Chưa kiểm tra được", confirmed: false)
		}
		guard let url, let bytes = try? Data(contentsOf: url) else { return failure("Không đọc được tệp P12") }
		var items: CFArray?
		let options = [kSecImportExportPassphrase as String: password] as CFDictionary
		let code = SecPKCS12Import(bytes as CFData, options, &items)
		guard code == errSecSuccess else {
			return failure(code == errSecAuthFailed ? "Sai mật khẩu hoặc tệp bị lỗi" : "Không mở được P12 (\(code))")
		}
		guard let rows = items as? [[String: Any]], rows.count == 1,
			  let item = rows.first, let raw = item[kSecImportItemIdentity as String],
			  CFGetTypeID(raw as CFTypeRef) == SecIdentityGetTypeID() else {
			return failure("Cần P12 có một danh tính ký")
		}
		let identity = raw as! SecIdentity
		var certificate: SecCertificate?
		guard SecIdentityCopyCertificate(identity, &certificate) == errSecSuccess, let leaf = certificate else {
			return failure("Thiếu chứng chỉ trong P12")
		}
		let match: Bool? = allowed.isEmpty ? nil : allowed.contains(SecCertificateCopyData(leaf) as Data)
		let name = (SecCertificateCopySubjectSummary(leaf) as String?) ?? "Đã đọc"
		func result(_ status: String, _ confirmed: Bool = false) -> Self {
			Self(identity: name, match: match, status: status, confirmed: confirmed)
		}
		let chain = (item[kSecImportItemCertChain as String] as? [SecCertificate]) ?? [leaf]
		let flags = CFOptionFlags(kSecRevocationOCSPMethod) | CFOptionFlags(kSecRevocationRequirePositiveResponse)
		guard let revocation = SecPolicyCreateRevocation(flags) else { return result("Không tạo được chính sách OCSP") }
		var reference: SecTrust?
		let policies = [SecPolicyCreateBasicX509(), revocation] as CFArray
		guard SecTrustCreateWithCertificates(chain as CFArray, policies, &reference) == errSecSuccess,
			  let trust = reference, SecTrustSetNetworkFetchAllowed(trust, true) == errSecSuccess else {
			return result("Không kiểm tra được chuỗi chứng chỉ")
		}
		var error: CFError?
		if SecTrustEvaluateWithError(trust, &error) { return result("Đạt kiểm tra của iOS", true) }
		guard let error else { return result("Chưa xác minh được") }
		switch CFErrorGetCode(error) {
		case CFIndex(errSecCertificateRevoked): return result("Chuỗi chứng chỉ đã bị thu hồi")
		case CFIndex(errSecCertificateExpired): return result("Có chứng chỉ đã hết hạn")
		case CFIndex(errSecCertificateNotValidYet): return result("Có chứng chỉ chưa có hiệu lực")
		default: return result("Chưa xác minh được (\(CFErrorGetCode(error))). Kiểm tra mạng hoặc chuỗi chứng chỉ.")
		}
	}
}

private struct KoraCertificateAudit: View {
	let cert: CertificatePair
	let profile: Certificate?
	@State private var report: KoraAuditResult?
	@State private var checked = Date()
	@State private var attempt = 0
	@State private var udid = ""

	var body: some View {
		Section {
			if let profile {
				let seconds = profile.ExpirationDate.timeIntervalSince(checked)
				let days = Int(seconds / 86400)
				let pending = profile.CreationDate > checked
				let remaining = days > 0 ? "Còn \(days) ngày" : "Còn dưới 1 ngày"
				LabeledContent("Hồ sơ", value: pending ? "Chưa có hiệu lực" : seconds <= 0 ? "Đã hết hạn" : remaining)
					.foregroundColor(pending || seconds <= 0 ? .red : days < 30 ? .orange : .primary)
			} else {
				Text("Không đọc được hồ sơ cấp phép").foregroundStyle(.orange)
			}
			if cert.revoked {
				Label("KORA từng ghi nhận thu hồi", systemImage: "exclamationmark.triangle").foregroundStyle(.red)
			}
			if let report {
				LabeledContent("P12", value: report.identity).font(.subheadline)
				LabeledContent("Khớp hồ sơ", value: report.match.map { $0 ? "Có" : "Không" } ?? "Chưa rõ")
					.foregroundColor(report.match == true ? .green : report.match == false ? .red : .orange)
				LabeledContent("OCSP", value: report.status)
					.foregroundColor(report.confirmed && !cert.revoked ? .green : .orange)
				Button { self.report = nil; attempt += 1 } label: {
					Label("Kiểm tra lại", systemImage: "arrow.clockwise")
				}
			} else {
				HStack { ProgressView(); Text("Đang kiểm tra chứng chỉ…") }
			}
		} header: {
			Text("Kiểm tra chứng chỉ")
		} footer: {
			if report != nil {
				Text("Lúc \(checked.formatted(date: .omitted, time: .standard)) · iOS có thể dùng kết quả OCSP đã lưu.")
			}
		}
		.task(id: attempt) {
			let url = Storage.shared.getFile(.certificate, from: cert)
			let password = cert.password ?? ""
			let allowed = profile?.DeveloperCertificates ?? []
			let result = await Task.detached(priority: .userInitiated) {
				KoraAuditResult.check(url: url, password: password, allowed: allowed)
			}.value
			guard !Task.isCancelled else { return }
			checked = Date()
			report = result
		}
		if let devices = profile?.ProvisionedDevices, !devices.isEmpty {
			Section("Tra UDID · \(devices.count) thiết bị") {
				TextField("Dán UDID để đối chiếu", text: $udid)
					.autocorrectionDisabled().textInputAutocapitalization(.never)
				let key = udid.trimmingCharacters(in: .whitespacesAndNewlines)
				if !key.isEmpty {
					let found = devices.contains { $0.caseInsensitiveCompare(key) == .orderedSame }
					Text(found ? "Có trong hồ sơ" : "Không có trong hồ sơ")
						.foregroundColor(found ? .green : .red)
				}
			}
		}
	}
}

// BEGIN KORA BUNDLE RULE
struct KoraBundleRule {
    let pattern: String
    var wildcard: Bool { pattern.hasSuffix("*") }

    init?(_ identifier: String?, prefixes: [String], teams: [String]) {
        guard let raw = identifier?.trimmingCharacters(in: .whitespacesAndNewlines),
              let dot = raw.firstIndex(of: ".") else { return nil }
        let prefix = String(raw[..<dot])
        let known = prefixes.isEmpty ? teams : prefixes
        guard !prefix.isEmpty, known.contains(prefix) ||
                (known.isEmpty && prefix.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil)
        else { return nil }
        let suffix = String(raw[raw.index(after: dot)...])
        guard suffix == "*" || Self.valid(suffix) ||
                (suffix.hasSuffix(".*") && Self.valid(String(suffix.dropLast(2)))) else { return nil }
        pattern = suffix
    }

    static func valid(_ id: String) -> Bool {
        id.range(of: "^[a-zA-Z0-9-]+([.][a-zA-Z0-9-]+)*\\z", options: .regularExpression) != nil
    }

    func suggestedID(for requested: String) -> String? {
        if accepts(requested) { return requested }
        if !wildcard { return pattern }
        let clean = requested.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.valid(clean) else { return nil }
        if accepts(clean) { return clean }
        let candidate = String(pattern.dropLast()) + clean
        return accepts(candidate) ? candidate : nil
    }

    func accepts(_ id: String) -> Bool {
        guard Self.valid(id) else { return false }
        return wildcard ? id.hasPrefix(String(pattern.dropLast())) : id == pattern
    }
}
// END KORA BUNDLE RULE

private struct KoraBundleCheck: View {
    let profile: Certificate
    @State private var candidate = ""
    @State private var copyToken: UUID?
    @State private var expanded = false

    private var rule: KoraBundleRule? {
        let rights = profile.Entitlements
        let raw = (rights?["application-identifier"]?.value as? String)
            ?? (rights?["com.apple.application-identifier"]?.value as? String)
        return KoraBundleRule(raw, prefixes: profile.ApplicationIdentifierPrefix ?? [], teams: profile.TeamIdentifier)
    }

    var body: some View {
        Section {
            if let rule {
                HStack(spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.wildcard ? "Mẫu Bundle ID" : "Bundle ID")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(verbatim: rule.pattern)
                                    .font(.system(.subheadline, design: .monospaced))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: expanded ? "chevron.up" : "chevron.down")
                                .font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityHint("Đối chiếu Bundle ID")
                    Button {
                        UIPasteboard.general.string = rule.pattern
                        let token = UUID()
                        copyToken = token
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                            if copyToken == token { copyToken = nil }
                        }
                    } label: {
                        Image(systemName: copyToken == nil ? "doc.on.doc" : "checkmark")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(copyToken == nil ? Color.accentColor : Color.green)
                            .frame(width: 32, height: 32)
                            .background(Color.accentColor.opacity(0.1), in: Circle())
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(copyToken != nil ? "Đã sao chép" : (rule.wildcard ? "Sao chép mẫu Bundle ID" : "Sao chép Bundle ID"))
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 8))
                if expanded {
                    VStack(alignment: .leading, spacing: 8) {
                    if rule.wildcard {
                        Text("Dấu * là phần thay đổi. Khi ký, dùng mã cụ thể của ứng dụng.").font(.footnote).foregroundStyle(.secondary)
                    }
                    TextField("Dán Bundle ID của ứng dụng", text: $candidate)
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                    let id = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !id.isEmpty {
                        if !KoraBundleRule.valid(id) {
                            Text("Nhập mã cụ thể, ví dụ com.example.app").foregroundStyle(.orange)
                        } else {
                            let ok = rule.accepts(id)
                            Label(ok ? "Khớp Bundle ID của hồ sơ" : "Không khớp Bundle ID của hồ sơ",
                                  systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundColor(ok ? .green : .red)
                        }
                    }
                    }.font(.subheadline)
                }
            } else {
                Label("Không xác định được Bundle ID từ hồ sơ.", systemImage: "questionmark.circle")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
