//
//  String+localized.swift
//  NimbleKit
//
//  Created by samara on 20.03.2025.
//

import Foundation.NSString
import SwiftUI

/// Ngôn ngữ đang chọn được lưu trong UserDefaults dưới khoá "kora.language".
/// Hàm này chọn đúng .lproj theo thứ tự: ngôn ngữ đã chọn → zh-Hans (cho zh-Hant) → en → vi.
private func koraLocalizationBundle() -> Bundle {
	let code = UserDefaults.standard.string(forKey: "kora.language") ?? "vi"
	var candidates: [String] = code == "zh-Hant" ? ["zh-Hant", "zh-Hans"] : [code]
	candidates.append(contentsOf: ["en", "vi"])

	for candidate in candidates {
		if let path = Bundle.main.path(forResource: candidate, ofType: "lproj"),
		   let bundle = Bundle(path: path) {
			return bundle
		}
	}

	return .main
}

extension String {
	// from: https://github.com/NSAntoine/Antoine/blob/main/Antoine/Backend/Extensions/Foundation.swift#L43-L55
	// was given permission to use any code from antoine as I like - thank you Serena!~
	
	static public func localized(_ name: String) -> String {
		NSLocalizedString(name, bundle: koraLocalizationBundle(), comment: "")
	}
	
	static public func localized(_ name: String, arguments: CVarArg...) -> String {
		String(format: NSLocalizedString(name, bundle: koraLocalizationBundle(), comment: ""), arguments: arguments)
	}
	/// Localizes the current string using the main bundle.
	///
	/// - Returns: The localized string.
	public func localized() -> String {
		String.localized(self)
	}
}

extension LocalizedStringKey {
	static public func localized(_ key: String) -> LocalizedStringKey {
		LocalizedStringKey(key)
	}
}
