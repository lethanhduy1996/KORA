//
//  KoraPresets.swift
//  KORA
//
//  Preset ký: lưu sẵn bộ cấu hình (tên, bundle ID, dylib, tweak,
//  entitlements, dung lượng tuỳ chọn…) để lần sau bấm một nút là ký.
//

import Foundation
import Combine

struct KoraPreset: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var options: Options

    /// Tóm tắt nhanh để hiện dưới tên preset.
    var summary: String {
        var parts: [String] = []
        if let identifier = options.appIdentifier, !identifier.isEmpty { parts.append(identifier) }
        if let name = options.appName, !name.isEmpty { parts.append(name) }
        if !options.injectionFiles.isEmpty { parts.append("\(options.injectionFiles.count) tweak") }
        if options.signingOption != .default { parts.append(String(describing: options.signingOption)) }
        return parts.isEmpty ? "Cấu hình mặc định" : parts.joined(separator: " · ")
    }
}

@MainActor
final class KoraPresetStore: ObservableObject {
    static let shared = KoraPresetStore()

    @Published private(set) var presets: [KoraPreset] = []

    private let fileURL: URL

    private init() {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let directory = base.appendingPathComponent("KORA", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("kora-presets.json")
        load()
    }

    // MARK: - Đọc / ghi

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            presets = try JSONDecoder().decode([KoraPreset].self, from: data)
        } catch {
            KoraLog.warn("preset", "đọc tệp preset lỗi: \(error.localizedDescription)")
        }
    }

    private func save() {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(presets)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            KoraLog.error("preset", "ghi tệp preset lỗi: \(error.localizedDescription)")
        }
    }

    // MARK: - Thao tác

    @discardableResult
    func add(name: String, options: Options) -> KoraPreset {
        let preset = KoraPreset(
            id: UUID(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Preset \(presets.count + 1)" : name,
            createdAt: Date(),
            options: options
        )
        presets.insert(preset, at: 0)
        save()
        KoraLog.info("preset", "thêm \(preset.name)")
        return preset
    }

    /// Lưu cấu hình đang dùng thành preset.
    @discardableResult
    func captureCurrent(named name: String) -> KoraPreset {
        add(name: name, options: OptionsManager.shared.options)
    }

    func apply(_ preset: KoraPreset) {
        OptionsManager.shared.options = preset.options
        OptionsManager.shared.saveOptions()
        KoraLog.info("preset", "áp \(preset.name)")
    }

    func rename(_ preset: KoraPreset, to name: String) {
        guard let index = presets.firstIndex(where: { $0.id == preset.id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        presets[index].name = trimmed
        save()
    }

    func delete(_ preset: KoraPreset) {
        presets.removeAll { $0.id == preset.id }
        save()
    }
}
