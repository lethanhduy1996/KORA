//
//  CertificateReader.swift
//  Feather
//
//  Created by samara on 16.04.2025.
//

import UIKit
import OSLog

class CertificateReader: NSObject {
	let file: URL?
	var decoded: Certificate?
	
	init(_ file: URL?) {
		self.file = file
		super.init()
		self.decoded = self._readAndDecode()
	}
	
	private func _readAndDecode() -> Certificate? {
		guard let file = file else { return nil }
		
		do {
			let fileData = try Data(contentsOf: file)
			
            guard let xmlData = KoraProfileBytes.xml(fileData) else {
                Logger.misc.error("Không tìm thấy plist của hồ sơ cấp phép.")
                return nil
            }
			let decoder = PropertyListDecoder()
			let data = try decoder.decode(Certificate.self, from: xmlData)
			return data
		} catch {
			Logger.misc.error("Error extracting certificate: \(error.localizedDescription)")
			return nil
		}
	}
}

// BEGIN KORA PROFILE BYTES
enum KoraProfileBytes {
    static func xml(_ bytes: Data) -> Data? {
        guard let start = bytes.range(of: Data("<plist".utf8)),
              let end = bytes.range(of: Data("</plist>".utf8), in: start.upperBound..<bytes.endIndex)
        else { return nil }
        return bytes.subdata(in: start.lowerBound..<end.upperBound)
    }
}
// END KORA PROFILE BYTES
