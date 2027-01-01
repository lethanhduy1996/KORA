//
//  KoraLockView.swift
//  KORA
//
//  Màn khoá: che toàn bộ nội dung app khi bật khoá bằng Face ID / mã máy.
//

import SwiftUI

@MainActor
struct KoraLockView: View {
    @ObservedObject private var lock = KoraAppLock.shared

    var body: some View {
        ZStack {
            KoraPalette.canvas.ignoresSafeArea()

            VStack(spacing: 14) {
                KoraMarkBadge(size: 62)

                Text("KORA đang khoá")
                    .font(.system(size: 19, weight: .semibold))

                Text("Mở khoá bằng \(lock.biometryTitle) để xem chứng chỉ và ứng dụng đã ký.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button {
                    Task { await lock.unlock() }
                } label: {
                    HStack(spacing: 7) {
                        if lock.busy {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "faceid")
                        }
                        Text("Mở khoá")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(KoraPalette.heroGradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(lock.busy)
                .padding(.horizontal, 44)
                .padding(.top, 4)

                if let message = lock.message {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            }
        }
        .task {
            await lock.unlock()
        }
    }
}
