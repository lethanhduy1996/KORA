//
//  KoraLanguageView.swift
//  KORA
//
//  Đổi ngôn ngữ giao diện ngay trong app.
//

import SwiftUI
import NimbleExtensions

@MainActor
struct KoraLanguageView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = KoraLanguageStore.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(KoraLanguage.allCases) { language in
                        Button {
                            store.language = language
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(language.title)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                    Text(language.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if store.language == language {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                } footer: {
                    Text(.localized("The new language is applied immediately, you do not need to restart KORA. Traditional Chinese currently uses the Simplified Chinese text."))
                }
            }
            .navigationTitle(.localized("Language"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(.localized("Done")) { dismiss() }
                }
            }
        }
    }
}
