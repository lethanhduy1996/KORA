//
//  KoraWidget.swift
//  KORA Widget
//
//  Widget màn hình chính: "chứng chỉ còn N ngày" + số app đã ký.
//  Đọc dữ liệu KoraWidgetBridge đã ghi vào App Group.
//
//  ⚠️ Cần làm trong Xcode (không tạo được từ trong app):
//  1. File → New → Target → Widget Extension, tên "KoraWidget".
//  2. Bỏ "Include Configuration App Intent" nếu Xcode hỏi (dùng StaticConfiguration bên dưới).
//  3. Đặt file này vào target KoraWidget, xóa file mẫu.
//  4. Signing & Capabilities → + App Groups → group.com.duyle.vietsign
//     cho cả KORA và KoraWidget.
//

import WidgetKit
import SwiftUI

private let koraGroup = "group.com.duyle.vietsign"

struct KoraWidgetEntry: TimelineEntry {
    let date: Date
    let signed: Int
    let due: Int
    let certName: String
    let expiry: Date?
}

struct KoraWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> KoraWidgetEntry {
        KoraWidgetEntry(date: Date(), signed: 0, due: 0, certName: "KORA", expiry: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (KoraWidgetEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<KoraWidgetEntry>) -> Void) {
        let next = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date().addingTimeInterval(3600)
        completion(Timeline(entries: [entry()], policy: .after(next)))
    }

    private func entry() -> KoraWidgetEntry {
        let defaults = UserDefaults(suiteName: koraGroup)
        return KoraWidgetEntry(
            date: Date(),
            signed: defaults?.integer(forKey: "kora.widget.signed") ?? 0,
            due: defaults?.integer(forKey: "kora.widget.due") ?? 0,
            certName: defaults?.string(forKey: "kora.widget.certName") ?? "Chưa có",
            expiry: defaults?.object(forKey: "kora.widget.certExpiry") as? Date
        )
    }
}

struct KoraWidgetEntryView: View {
    var entry: KoraWidgetEntry

    private var days: Int? {
        guard let expiry = entry.expiry else { return nil }
        return Int(floor(expiry.timeIntervalSinceNow / 86_400))
    }

    private var tint: Color {
        guard let days else { return .gray }
        if days < 0 { return .red }
        if days <= 3 { return .orange }
        return .green
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "k.circle.fill")
                Text("KORA")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.secondary)

            if let days {
                Text("\(max(0, days))")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                Text(days < 0 ? "chứng chỉ đã hết hạn" : "ngày còn lại")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            } else {
                Text("Chưa có chứng chỉ")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Label("\(entry.signed)", systemImage: "checkmark.seal.fill")
                if entry.due > 0 {
                    Label("\(entry.due)", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
        .padding(2)
        .containerBackground(for: .widget) {
            Color(uiColor: .secondarySystemGroupedBackground)
        }
    }
}

struct KoraWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "KoraWidget", provider: KoraWidgetProvider()) { entry in
            KoraWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("KORA · chứng chỉ")
        .description("Xem nhanh chứng chỉ còn bao nhiêu ngày và số app đã ký.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct KoraWidgetBundle: WidgetBundle {
    var body: some Widget {
        KoraWidget()
    }
}
