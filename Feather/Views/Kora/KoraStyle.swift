//
//  KoraStyle.swift
//  KORA
//
//  Hệ thống thiết kế dùng chung cho giao diện KORA:
//  bảng màu, bề mặt, thẻ, nhãn trạng thái, nút và các thành phần nhỏ.
//  Tất cả dùng API có sẵn từ iOS 16 để không phá mục tiêu build hiện tại.
//
//  Bản gọn: toàn bộ khoảng đệm / cỡ chữ / bán kính được thu nhỏ để mỗi màn
//  hiển thị được nhiều nội dung hơn mà vẫn thoáng. Chỉnh mật độ ở KoraMetrics.
//

import SwiftUI
import UIKit

// MARK: - Bảng màu

enum KoraPalette {
    /// Màu thương hiệu (nền tối của thẻ hero).
    static let ink = Color(red: 0.07, green: 0.09, blue: 0.13)
    static let inkSoft = Color(red: 0.15, green: 0.18, blue: 0.25)
    /// Điểm nhấn vàng đồng, dùng rất tiết chế.
    static let gold = Color(red: 0.95, green: 0.72, blue: 0.33)
    /// Màu nhấn cho hành động và liên kết.
    static let accent = Color(red: 0.29, green: 0.40, blue: 0.96)

    static let canvas = Color(uiColor: .systemGroupedBackground)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let hairline = Color(uiColor: .separator).opacity(0.45)

    static let heroGradient = LinearGradient(
        colors: [Color(red: 0.17, green: 0.20, blue: 0.28), ink],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// MARK: - Kích thước

/// Mật độ giao diện. Muốn gọn hơn / rộng hơn chỉ cần sửa ở đây.
enum KoraMetrics {
    static let corner: CGFloat = 13
    static let tileCorner: CGFloat = 11
    static let gutter: CGFloat = 13
    static let cardPadding: CGFloat = 12
    static let blockSpacing: CGFloat = 9
    static let innerSpacing: CGFloat = 8
    static let rowSpacing: CGFloat = 6
}

// MARK: - Bề mặt (thẻ)

struct KoraCardBox<Content: View>: View {
    var padding: CGFloat
    private let content: Content

    init(padding: CGFloat = KoraMetrics.cardPadding, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: KoraMetrics.innerSpacing) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(
            RoundedRectangle(cornerRadius: KoraMetrics.corner, style: .continuous)
                .fill(KoraPalette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KoraMetrics.corner, style: .continuous)
                .strokeBorder(KoraPalette.hairline, lineWidth: 0.7)
        )
    }
}

// MARK: - Tiêu đề trong thẻ

struct KoraCardTitle: View {
    let title: String
    var subtitle: String? = nil
    var symbol: String? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(KoraPalette.accent)
                    .padding(.top, 1)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Biểu tượng trong ô màu

struct KoraIconBadge: View {
    let symbol: String
    var tint: Color = KoraPalette.accent
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.44, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                    .fill(tint.opacity(0.12))
            )
    }
}

// MARK: - Nhãn nhỏ

struct KoraPill: View {
    let text: String
    var tint: Color = .secondary
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(filled ? Color.white : tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(filled ? tint : tint.opacity(0.12), in: Capsule())
            .lineLimit(1)
    }
}

/// Nhãn trạng thái dùng trên nền tối (thẻ hero).
struct KoraStatusChip: View {
    let text: String
    var tint: Color = .green

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(tint)
                .frame(width: 5, height: 5)
            Text(text)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.92))
                .lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3.5)
        .background(Color.white.opacity(0.12), in: Capsule())
    }
}

// MARK: - Thẻ hero

struct KoraHeroCard<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(KoraPalette.heroGradient)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        RadialGradient(
                            colors: [KoraPalette.gold.opacity(0.20), Color.clear],
                            center: .topTrailing,
                            startRadius: 2,
                            endRadius: 160
                        )
                    )
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
        )
    }
}

/// Biểu tượng chữ K trên nền tối.
struct KoraMarkBadge: View {
    var size: CGFloat = 34

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(Color.white.opacity(0.10))
            Text("K")
                .font(.system(size: size * 0.48, weight: .heavy, design: .rounded))
                .foregroundStyle(KoraPalette.gold)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8)
        )
    }
}

// MARK: - Ô số liệu

struct KoraMetricTile: View {
    let title: String
    let value: String
    let symbol: String
    var tint: Color = KoraPalette.accent

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                KoraIconBadge(symbol: symbol, tint: tint, size: 22)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: KoraMetrics.tileCorner, style: .continuous)
                .fill(KoraPalette.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: KoraMetrics.tileCorner, style: .continuous)
                .strokeBorder(KoraPalette.hairline, lineWidth: 0.7)
        )
    }
}

// MARK: - Ô thao tác nhanh

struct KoraQuickTile: View {
    let title: String
    let symbol: String
    var tint: Color = KoraPalette.accent
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                KoraIconBadge(symbol: symbol, tint: tint, size: 24)
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: KoraMetrics.tileCorner, style: .continuous)
                    .fill(KoraPalette.surface)
            )
            .overlay(
                RoundedRectangle(cornerRadius: KoraMetrics.tileCorner, style: .continuous)
                    .strokeBorder(KoraPalette.hairline, lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Dòng trong thẻ

struct KoraRowLabel: View {
    let title: String
    var value: String? = nil
    var symbol: String? = nil
    var tint: Color = KoraPalette.accent
    var showsChevron: Bool = true

    var body: some View {
        HStack(spacing: 9) {
            if let symbol {
                KoraIconBadge(symbol: symbol, tint: tint, size: 24)
            }
            Text(title)
                .font(.system(size: 13.5))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 6)
            if let value {
                Text(value)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(uiColor: .tertiaryLabel))
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

struct KoraSeparator: View {
    var body: some View {
        Rectangle()
            .fill(KoraPalette.hairline)
            .frame(height: 0.7)
    }
}

// MARK: - Nút

struct KoraPrimaryButton: View {
    let title: String
    var symbol: String? = nil
    var enabled: Bool = true
    var loading: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            guard enabled, !loading else { return }
            action()
        } label: {
            HStack(spacing: 7) {
                if loading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .tint(.white)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 14.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(KoraPalette.heroGradient)
            )
            .opacity(enabled ? 1 : 0.55)
        }
        .buttonStyle(.plain)
        .disabled(!enabled || loading)
    }
}

struct KoraGhostButton: View {
    let title: String
    var symbol: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(KoraPalette.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(KoraPalette.accent.opacity(0.11), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Vòng tiến trình

struct KoraProgressRing: View {
    let progress: Double
    var tint: Color = KoraPalette.accent
    var lineWidth: CGFloat = 5
    var size: CGFloat = 44
    var label: String? = nil

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(max(0.02, min(1, progress))))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if let label {
                Text(label)
                    .font(.system(size: size * 0.26, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(2)
            }
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Trạng thái rỗng

struct KoraEmptyState: View {
    let symbol: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .light))
                .foregroundStyle(KoraPalette.accent.opacity(0.7))
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
            Text(message)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                KoraGhostButton(title: actionTitle, action: action)
                    .padding(.top, 1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}
