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
                AnalyticsAvatarView(context: self.context, peerId: self.chat.peerId, representation: self.chat.avatarRepresentation, title: self.chat.title, size: 52.0)
                VStack(alignment: .leading, spacing: 4.0) {
                    Text(self.chat.title)
                        .font(AnalyticsTypography.headline)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                        .lineLimit(1)
                    Text(self.summary ?? self.chat.subtitle)
                        .font(AnalyticsTypography.callout)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13.0, weight: .semibold))
                    .foregroundColor(AnalyticsPalette.textSecondary)
            }
            .padding(.horizontal, 16.0)
            .padding(.vertical, 8.0)
            .contentShape(Rectangle())
            .background(AnalyticsPalette.backgroundTop)
            .overlay(
                Rectangle()
                    .fill(AnalyticsPalette.separator.opacity(0.6))
                    .frame(height: 0.5)
                    .padding(.leading, 80.0),
                alignment: .bottom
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
                        .progressViewStyle(CircularProgressViewStyle(tint: AnalyticsPalette.accent))
                    Text("Загружаем чаты из Postbox…")
                        .font(AnalyticsTypography.caption)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .padding(.top, AnalyticsSpacing.s)
                    Spacer()
                } else if self.filteredItems.isEmpty {
                    Spacer()
                    Image(systemName: "person.2.slash")
                        .font(.system(size: 36.0, weight: .regular))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                    Text(self.model.items.isEmpty ? "Нет личных чатов с людьми" : "Ничего не найдено")
                        .font(AnalyticsTypography.subheadline)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AnalyticsSpacing.xl)
                        .padding(.top, AnalyticsSpacing.s)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0.0) {
                            ForEach(self.filteredItems, id: \.id) { chat in
                                AnalyticsChatRow(context: self.context, chat: chat, summary: self.model.summaries[chat.id], action: {
                                    self.onSelect(chat.peerId, chat.title)
                                })
                            }
                        }
                        .padding(.top, 0.0)
                        .padding(.bottom, AnalyticsSpacing.l)
                    }
                }
            }
        }
        .onAppear {
            self.model.load(context: self.context)
        }
    }

    private var header: some View {
        AnalyticsNavigationBar(title: "Аналитика", onBack: self.onClose, rightIcon: "square.and.arrow.up", onRight: self.onExport)
    }

    private var searchField: some View {
        HStack(spacing: 8.0) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15.0, weight: .medium))
                .foregroundColor(AnalyticsPalette.textSecondary)
            TextField("Поиск по имени или @username", text: self.$query)
                .font(AnalyticsTypography.callout)
                .foregroundColor(AnalyticsPalette.textPrimary)
                .accentColor(AnalyticsPalette.accent)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            if !self.query.isEmpty {
                Button(action: {
                    self.query = ""
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15.0, weight: .medium))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .frame(width: 44.0, height: 44.0)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .padding(.leading, 12.0)
        .padding(.trailing, self.query.isEmpty ? 12.0 : 4.0)
        .frame(minHeight: 44.0)
        .analyticsGlassSurface(in: Capsule(), interactive: true, fallbackFill: AnalyticsPalette.searchFill)
        .padding(.horizontal, AnalyticsSpacing.m)
        .padding(.bottom, AnalyticsSpacing.s)
    }
}
