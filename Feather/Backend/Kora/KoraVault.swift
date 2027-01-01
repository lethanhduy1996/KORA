//
//  KoraVault.swift
//  KORA
//
//  Mã hoá tệp sao lưu .kora bằng mật khẩu (AES-GCM 256, khoá dẫn từ mật khẩu
//  bằng PBKDF2-HMAC-SHA256). Có mật khẩu thì tệp sao lưu nằm trong Files /
//  iCloud cũng không đọc được, mà vẫn không cần đụng tới p12.
//

import Foundation
import CryptoKit

enum KoraVault {
    static let magic = Data("KORAVLT1".utf8)
    private static let saltLength = 16
    private static let rounds = 120_000

    enum Failure: LocalizedError {
        case emptyPassword
        case notEncrypted
        case wrongPassword
        case corrupt

        var errorDescription: String? {
            switch self {
            case .emptyPassword: return "Chưa nhập mật khẩu."
            case .notEncrypted: return "Tệp này không được mã hoá."
            case .wrongPassword: return "Sai mật khẩu hoặc tệp đã bị sửa."
            case .corrupt: return "Tệp bị hỏng, không đọc được."
            }
        }
    }

    static func isEncrypted(_ data: Data) -> Bool {
        data.count > magic.count && data.prefix(magic.count) == magic
    }

    static func encrypt(_ data: Data, password: String) throws -> Data {
        guard !password.isEmpty else { throw Failure.emptyPassword }

        let salt = Data((0..<saltLength).map { _ in UInt8.random(in: 0...255) })
        let key = try deriveKey(password: password, salt: salt)
        let sealed = try AES.GCM.seal(data, using: key)

        guard let combined = sealed.combined else { throw Failure.corrupt }

        var output = magic
        output.append(salt)
        output.append(combined)
        return output
    }

    static func decrypt(_ data: Data, password: String) throws -> Data {
        guard !password.isEmpty else { throw Failure.emptyPassword }
        guard isEncrypted(data) else { throw Failure.notEncrypted }

        let body = data.dropFirst(magic.count)
        guard body.count > saltLength + 12 + 16 else { throw Failure.corrupt }

        let salt = Data(body.prefix(saltLength))
        let combined = Data(body.dropFirst(saltLength))
        let key = try deriveKey(password: password, salt: salt)

        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: key)
        } catch {
            throw Failure.wrongPassword
        }
    }

    // MARK: - PBKDF2-HMAC-SHA256 (1 khối, đủ cho AES-256)

    private static func deriveKey(password: String, salt: Data) throws -> SymmetricKey {
        let base = SymmetricKey(data: SHA256.hash(data: Data(password.utf8)))
        var block = salt
        block.append(contentsOf: [0x00, 0x00, 0x00, 0x01])

        var u = Data(HMAC<SHA256>.authenticationCode(for: block, using: base))
        var output = u

        for _ in 1..<rounds {
            u = Data(HMAC<SHA256>.authenticationCode(for: u, using: base))
            for index in output.indices {
                output[index] ^= u[index]
            }
        }

        return SymmetricKey(data: output)
    }
}
