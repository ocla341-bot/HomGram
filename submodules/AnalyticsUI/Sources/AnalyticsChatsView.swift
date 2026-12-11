import Foundation
import SwiftUI
import UIKit
import Postbox
import TelegramCore
import AccountContext

final class AnalyticsChatsViewModel: ObservableObject {
    @Published var items: [AnalyticsChatRef] = []
    @Published var isLoading = true
    @Published var summaries: [Int64: String] = [:]

    private var loaded = false

    func load(context: AccountContext) {
        guard !self.loaded else {
            self.refreshSummaries()
            return
        }
        self.loaded = true
        DispatchQueue.global(qos: .userInitiated).async {
            let items = AnalyticsData.loadPrivateChats(context: context)
            DispatchQueue.main.async {
                self.items = items
                self.isLoading = false
                self.refreshSummaries()
            }
        }
    }

    func refreshSummaries() {
        var result: [Int64: String] = [:]
        for item in self.items {
            if let summary = AnalyticsSummaryCache.shared.summary(for: item.id) {
                result[item.id] = summary
            }
        }
        self.summaries = result
    }
}

struct AnalyticsChatRow: View {
    let context: AccountContext
    let chat: AnalyticsChatRef
    let summary: String?
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 12) {
                AnalyticsAvatarView(context: self.context, peerId: self.chat.peerId, representation: self.chat.avatarRepresentation, title: self.chat.title, size: 46.0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(self.chat.title)
                        .font(.system(size: 16.0, weight: .semibold))
                        .foregroundColor(AnalyticsPalette.textPrimary)
                        .lineLimit(1)
                    Text(self.summary ?? self.chat.subtitle)
                        .font(.system(size: 13.0))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12.0, weight: .semibold))
                    .foregroundColor(AnalyticsPalette.textSecondary.opacity(0.6))
            }
            .padding(.horizontal, 16.0)
            .padding(.vertical, 10.0)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 16.0)
                    .fill(AnalyticsPalette.cardGradient)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16.0)
                            .stroke(Color.white.opacity(0.04), lineWidth: 1.0)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}

public struct AnalyticsChatsRootView: View {
    private let context: AccountContext
    private let onClose: () -> Void
    private let onSelect: (PeerId, String) -> Void
    private let onExport: () -> Void

    @StateObject private var model = AnalyticsChatsViewModel()
    @State private var query = ""

    public init(context: AccountContext, onClose: @escaping () -> Void, onSelect: @escaping (PeerId, String) -> Void, onExport: @escaping () -> Void) {
        self.context = context
        self.onClose = onClose
        self.onSelect = onSelect
        self.onExport = onExport
    }

    private var filteredItems: [AnalyticsChatRef] {
        if self.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return self.model.items
        }
        let lowercased = self.query.lowercased()
        return self.model.items.filter { chat in
            if chat.title.lowercased().contains(lowercased) {
                return true
            }
            if let username = chat.username, username.lowercased().contains(lowercased) {
                return true
            }
            if let phone = chat.phone, phone.contains(self.query) {
                return true
            }
            return false
        }
    }

    public var body: some View {
        ZStack {
            AnalyticsGradientBackground()
            VStack(spacing: 0) {
                self.header
                self.searchField
                if self.model.isLoading {
                    Spacer()
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    Text("Загружаем чаты из Postbox…")
                        .font(.system(size: 13.0))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .padding(.top, 10.0)
                    Spacer()
                } else if self.filteredItems.isEmpty {
                    Spacer()
                    Image(systemName: "person.2.slash")
                        .font(.system(size: 40.0))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                    Text(self.model.items.isEmpty ? "Нет личных чатов с людьми" : "Ничего не найдено")
                        .font(.system(size: 15.0, weight: .medium))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .padding(.top, 8.0)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 8.0) {
                            ForEach(self.filteredItems, id: \.id) { chat in
                                AnalyticsChatRow(context: self.context, chat: chat, summary: self.model.summaries[chat.id], action: {
                                    self.onSelect(chat.peerId, chat.title)
                                })
                            }
                        }
                        .padding(.horizontal, 14.0)
                        .padding(.top, 10.0)
                        .padding(.bottom, 30.0)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            self.model.load(context: self.context)
        }
    }

    private var header: some View {
        HStack(spacing: 12.0) {
            Button(action: self.onClose) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 18.0, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 34.0, height: 34.0)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            VStack(alignment: .leading, spacing: 1.0) {
                Text("Аналитика")
                    .font(.system(size: 22.0, weight: .bold))
                    .foregroundColor(.white)
                Text("Локальная статистика · \(self.model.items.count) чатов")
                    .font(.system(size: 12.0))
                    .foregroundColor(AnalyticsPalette.textSecondary)
            }
            Spacer()
            Button(action: self.onExport) {
                HStack(spacing: 4.0) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13.0, weight: .semibold))
                    Text("Экспорт")
                        .font(.system(size: 13.0, weight: .semibold))
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12.0)
                .padding(.vertical, 8.0)
                .background(Capsule().fill(AnalyticsPalette.accentGradient))
            }
        }
        .padding(.horizontal, 16.0)
        .padding(.top, 10.0)
        .padding(.bottom, 8.0)
    }

    private var searchField: some View {
        HStack(spacing: 8.0) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14.0, weight: .medium))
                .foregroundColor(AnalyticsPalette.textSecondary)
            TextField("Поиск по имени или @username", text: self.$query)
                .font(.system(size: 14.0))
                .foregroundColor(.white)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !self.query.isEmpty {
                Button(action: {
                    self.query = ""
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14.0))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                }
            }
        }
        .padding(.horizontal, 12.0)
        .padding(.vertical, 9.0)
        .background(RoundedRectangle(cornerRadius: 12.0).fill(Color.white.opacity(0.06)))
        .padding(.horizontal, 16.0)
        .padding(.bottom, 6.0)
    }
}
