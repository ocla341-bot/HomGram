import Foundation
import SwiftUI
import UIKit
import Postbox
import TelegramCore
import AccountContext
import SwiftSignalKit

final class ChatAnalyticsViewModel: ObservableObject {
    @Published var stats: AnalyticsChatStats?
    @Published var isLoading = true
    @Published var progressCount = 0
    @Published var peerTitle: String = ""
    @Published var wasCancelled = false

    private let lock = NSLock()
    private var cancelRequested = false
    private var started = false

    private var isCancelled: Bool {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.cancelRequested
    }

    func cancel() {
        self.lock.lock()
        self.cancelRequested = true
        self.lock.unlock()
        self.wasCancelled = true
    }

    func load(context: AccountContext, peerId: PeerId, title: String) {
        guard !self.started else {
            return
        }
        self.started = true
        self.peerTitle = title
        DispatchQueue.global(qos: .userInitiated).async {
            let semaphore = DispatchSemaphore(value: 0)
            let counterLock = NSLock()
            var firstCount: Int?
            let deadline = Date().addingTimeInterval(6.0)
            let preloadDisposable = AnalyticsData.preloadHistory(context: context, peerId: peerId, count: 2000, onUpdate: { [weak self] count, holeEarlier in
                counterLock.lock()
                if firstCount == nil {
                    firstCount = count
                }
                let grew = count >= (firstCount ?? count) + 100
                counterLock.unlock()
                DispatchQueue.main.async {
                    if let self, count > self.progressCount {
                        self.progressCount = count
                    }
                }
                if !holeEarlier || grew {
                    semaphore.signal()
                }
            })
            while !self.isCancelled && Date() < deadline {
                if semaphore.wait(timeout: .now() + 0.5) == .success {
                    break
                }
            }
            preloadDisposable.dispose()

            let cloudSemaphore = DispatchSemaphore(value: 0)
            let cloudDisposable = AnalyticsData.loadCloudHistory(context: context, peerId: peerId, limit: Int.max, progress: { [weak self] count in
                DispatchQueue.main.async {
                    if let self, count > self.progressCount {
                        self.progressCount = count
                    }
                }
            }, completion: {
                cloudSemaphore.signal()
            })
            let cloudDeadline = Date().addingTimeInterval(180.0)
            while !self.isCancelled && Date() < cloudDeadline {
                if cloudSemaphore.wait(timeout: .now() + 0.5) == .success {
                    break
                }
            }
            cloudDisposable.dispose()

            let messages = AnalyticsData.loadMessages(context: context, peerId: peerId, limit: Int.max, shouldCancel: { [weak self] in
                return self?.isCancelled ?? true
            }, progress: { [weak self] count in
                DispatchQueue.main.async {
                    self?.progressCount = count
                }
            })
            let stats = AnalyticsCalculator.compute(messages: messages)
            DispatchQueue.main.async {
                self.stats = stats
                self.isLoading = false
                let summary = "\(AnalyticsUIFormat.number(stats.totalMessages)) сообщений · \(stats.sentByMe) вы / \(stats.sentByPeer) собеседник"
                AnalyticsSummaryCache.shared.store(peerId: peerId.toInt64(), summary: summary)
            }
        }
    }
}

extension View {
    func analyticsCard(padding: CGFloat = 16.0) -> some View {
        return self
            .padding(padding)
            .analyticsGlassSurface(cornerRadius: AnalyticsRadius.large, fallbackFill: AnalyticsPalette.cardTop)
            .shadow(color: Color.black.opacity(0.04), radius: 8.0, x: 0.0, y: 2.0)
    }
}

struct AnalyticsCardHeader: View {
    let title: String
    var subtitle: String?

    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
            Text(self.title)
                .font(AnalyticsTypography.headline)
                .foregroundColor(AnalyticsPalette.textPrimary)
            if let subtitle = self.subtitle {
                Text(subtitle)
                    .font(AnalyticsTypography.caption)
                    .foregroundColor(AnalyticsPalette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AnalyticsComparisonRow: View {
    let title: String
    let value: String
    let fraction: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: AnalyticsSpacing.s) {
            HStack {
                Text(self.title)
                    .font(AnalyticsTypography.calloutMedium)
                    .foregroundColor(AnalyticsPalette.textPrimary)
                Spacer()
                Text(self.value)
                    .font(AnalyticsTypography.subheadline)
                    .foregroundColor(self.color)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(AnalyticsPalette.separator.opacity(0.4))
                    Capsule().fill(self.color).frame(width: max(3.0, geometry.size.width * CGFloat(min(1.0, max(0.0, self.fraction)))))
                }
            }
            .frame(height: 8.0)
        }
    }
}

struct AnalyticsBarsView: View {
    let values: [Int]
    let labels: [String]
    let labelStride: Int
    var height: CGFloat = 90.0

    var body: some View {
        let maximum = max(1, self.values.max() ?? 1)
        HStack(alignment: .bottom, spacing: AnalyticsSpacing.xs) {
            ForEach(0 ..< self.values.count, id: \.self) { index in
                VStack(spacing: 4.0) {
                    Capsule()
                        .fill(AnalyticsPalette.accent)
                        .frame(height: max(3.0, CGFloat(self.values[index]) / CGFloat(maximum) * self.height))
                    Text(index % max(1, self.labelStride) == 0 && index < self.labels.count ? self.labels[index] : "")
                        .font(AnalyticsTypography.axis)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .frame(height: 14.0)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct AnalyticsTopItemsCard: View {
    let title: String
    let items: [AnalyticsCountItem]
    let emptyText: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: self.title)
            if self.items.isEmpty {
                Text(self.emptyText)
                    .font(AnalyticsTypography.callout)
                    .foregroundColor(AnalyticsPalette.textSecondary)
            } else {
                ForEach(0 ..< self.items.count, id: \.self) { index in
                    let item = self.items[index]
                    HStack(spacing: 12.0) {
                        Text("\(index + 1)")
                            .font(AnalyticsTypography.captionMedium)
                            .foregroundColor(AnalyticsPalette.textSecondary)
                            .frame(width: 20.0, alignment: .leading)
                        Text(item.value)
                            .font(AnalyticsTypography.calloutMedium)
                            .foregroundColor(AnalyticsPalette.textPrimary)
                            .lineLimit(1)
                        Spacer()
                        Text(String(item.count))
                            .font(AnalyticsTypography.subheadline)
                            .foregroundColor(AnalyticsPalette.accent)
                    }
                }
            }
        }
        .analyticsCard()
    }
}

public struct AnalyticsShareCardView: View {
    let peerTitle: String
    let stats: AnalyticsChatStats

    public init(peerTitle: String, stats: AnalyticsChatStats) {
        self.peerTitle = peerTitle
        self.stats = stats
    }

    public var body: some View {
        ZStack {
            AnalyticsPalette.cardTop
            VStack(alignment: .leading, spacing: 8.0) {
                HStack(alignment: .top, spacing: 12.0) {
                    VStack(alignment: .leading, spacing: 2.0) {
                        Text("HOMGRAM")
                            .font(AnalyticsTypography.captionMedium)
                            .kerning(1.4)
                            .foregroundColor(AnalyticsPalette.accent)
                        Text("Наша переписка")
                            .font(AnalyticsTypography.display)
                            .foregroundColor(AnalyticsPalette.textPrimary)
                    }
                    Spacer(minLength: 8.0)
                    Image(systemName: "chart.bar.xaxis")
                        .font(.system(size: 20.0, weight: .semibold))
                        .foregroundColor(AnalyticsPalette.accent)
                        .frame(width: 44.0, height: 44.0)
                        .background(Circle().fill(AnalyticsPalette.accent.opacity(0.12)))
                }
                HStack(spacing: 12.0) {
                    Image(systemName: "person.fill")
                        .font(.system(size: 18.0, weight: .semibold))
                        .foregroundColor(AnalyticsPalette.accent)
                        .frame(width: 44.0, height: 44.0)
                        .background(Circle().fill(AnalyticsPalette.accent.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 2.0) {
                        Text("Собеседник")
                            .font(AnalyticsTypography.headline)
                            .foregroundColor(AnalyticsPalette.textPrimary)
                        HStack(spacing: AnalyticsSpacing.xs) {
                            Image(systemName: "lock.fill")
                                .font(AnalyticsTypography.axis)
                            Text("Имя скрыто для приватности")
                                .font(AnalyticsTypography.caption)
                        }
                        .foregroundColor(AnalyticsPalette.textSecondary)
                    }
                }
                VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                    Text("Всего сообщений")
                        .font(AnalyticsTypography.captionMedium)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                    Text(AnalyticsUIFormat.number(self.stats.totalMessages))
                        .font(.system(size: 44.0, weight: .bold))
                        .foregroundColor(AnalyticsPalette.textPrimary)
                }
                HStack(alignment: .top, spacing: AnalyticsSpacing.l) {
                    self.metric(value: String(self.stats.sentByMe), title: "от вас")
                    Rectangle()
                        .fill(AnalyticsPalette.separator.opacity(0.5))
                        .frame(width: 0.5, height: 40.0)
                    self.metric(value: String(self.stats.sentByPeer), title: "от собеседника")
                }
                Rectangle()
                    .fill(AnalyticsPalette.separator.opacity(0.5))
                    .frame(height: 0.5)
                VStack(alignment: .leading, spacing: AnalyticsSpacing.s) {
                    self.line(title: "Вы начинаете разговор", value: AnalyticsUIFormat.percent(self.stats.myInitiatorPercent))
                    self.line(title: "Собеседник начинает", value: AnalyticsUIFormat.percent(self.stats.peerInitiatorPercent))
                    self.line(title: "Ваш средний ответ", value: AnalyticsUIFormat.duration(self.stats.myAverageResponse))
                    self.line(title: "Его средний ответ", value: AnalyticsUIFormat.duration(self.stats.peerAverageResponse))
                    self.line(title: "Ваших слов", value: AnalyticsUIFormat.number(self.stats.me.wordCount))
                }
                Spacer(minLength: 0)
                HStack(spacing: AnalyticsSpacing.s) {
                    if let first = self.stats.firstMessageDate {
                        Text("Вместе с \(AnalyticsUIFormat.date(first))")
                            .font(AnalyticsTypography.footnote)
                            .foregroundColor(AnalyticsPalette.textSecondary)
                    }
                    Spacer(minLength: 0)
                    Text("Создано в HomGram")
                        .font(AnalyticsTypography.footnoteMedium)
                        .foregroundColor(AnalyticsPalette.accent)
                }
            }
            .padding(.horizontal, AnalyticsSpacing.l)
            .padding(.vertical, AnalyticsSpacing.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 360.0, height: 450.0)
        .clipShape(RoundedRectangle(cornerRadius: 24.0, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24.0, style: .continuous).stroke(AnalyticsPalette.accent.opacity(0.35), lineWidth: 1.0))
    }

    private func metric(value: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
            Text(value)
                .font(AnalyticsTypography.title)
                .foregroundColor(AnalyticsPalette.textPrimary)
            Text(title)
                .font(AnalyticsTypography.caption)
                .foregroundColor(AnalyticsPalette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(AnalyticsTypography.caption)
                .foregroundColor(AnalyticsPalette.textSecondary)
            Spacer()
            Text(value)
                .font(AnalyticsTypography.captionMedium)
                .foregroundColor(AnalyticsPalette.textPrimary)
        }
    }
}

public struct ChatAnalyticsRootView: View {
    private let context: AccountContext
    private let peerId: PeerId
    private let peerTitle: String
    private let onClose: () -> Void
    private let onShare: (AnalyticsChatStats) -> Void
    private let onExport: () -> Void

    @StateObject private var model = ChatAnalyticsViewModel()

    public init(context: AccountContext, peerId: PeerId, peerTitle: String, onClose: @escaping () -> Void, onShare: @escaping (AnalyticsChatStats) -> Void, onExport: @escaping () -> Void) {
        self.context = context
        self.peerId = peerId
        self.peerTitle = peerTitle
        self.onClose = onClose
        self.onShare = onShare
        self.onExport = onExport
    }

    public var body: some View {
        ZStack {
            AnalyticsGradientBackground()
            VStack(spacing: 0) {
                self.header
                if self.model.isLoading {
                    self.loadingView
                } else if let stats = self.model.stats, stats.totalMessages > 0 {
                    self.content(stats: stats)
                } else {
                    Spacer()
                    Image(systemName: "tray")
                        .font(.system(size: 36.0, weight: .regular))
                        .foregroundColor(AnalyticsPalette.textSecondary)
                    Text(self.model.wasCancelled ? "Загрузка остановлена" : "В локальном кэше нет сообщений")
                        .font(AnalyticsTypography.subheadline)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, AnalyticsSpacing.s)
                    Text("Откройте чат в Telegram, чтобы история загрузилась")
                        .font(AnalyticsTypography.caption)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AnalyticsSpacing.xl)
                    Spacer()
                }
            }
        }
        .onAppear {
            self.model.load(context: self.context, peerId: self.peerId, title: self.peerTitle)
        }
        .onDisappear {
            self.model.cancel()
        }
    }

    private var header: some View {
        let stats = self.model.stats
        let canShare = stats != nil && stats!.totalMessages > 0 && !self.model.isLoading
        if canShare, let stats {
            return AnyView(AnalyticsNavigationBar(
                title: self.peerTitle,
                onBack: self.onClose,
                rightIcon: "square.and.arrow.up",
                onRight: {
                    self.onShare(stats)
                }
            ))
        } else {
            return AnyView(AnalyticsNavigationBar(title: self.peerTitle, onBack: self.onClose))
        }
    }

    private var loadingView: some View {
        VStack(spacing: 12.0) {
            Spacer()
            ProgressView()
                .progressViewStyle(CircularProgressViewStyle(tint: AnalyticsPalette.accent))
            Text("Читаем историю из Postbox")
                .font(AnalyticsTypography.headline)
                .foregroundColor(AnalyticsPalette.textPrimary)
            Text("Загружено \(AnalyticsUIFormat.number(self.model.progressCount)) сообщений")
                .font(AnalyticsTypography.caption)
                .foregroundColor(AnalyticsPalette.textSecondary)
            Text("Если сообщений мало, история догружается пачками. Это может занять время.")
                .font(AnalyticsTypography.footnote)
                .foregroundColor(AnalyticsPalette.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40.0)
            Button(action: {
                self.model.cancel()
            }) {
                Text("Остановить загрузку")
                    .font(AnalyticsTypography.calloutMedium)
                    .foregroundColor(AnalyticsPalette.accent)
                    .padding(.horizontal, 16.0)
                    .frame(minHeight: 44.0)
                    .analyticsGlassSurface(in: Capsule(), interactive: true, fallbackFill: AnalyticsPalette.searchFill)
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.top, AnalyticsSpacing.s)
            Spacer()
        }
    }

    private func content(stats: AnalyticsChatStats) -> some View {
        ScrollView {
            VStack(spacing: AnalyticsSpacing.m) {
                Text("Анализ всей доступной истории: локальный кэш + облачные метаданные. Фото, видео и файлы не скачиваются.")
                    .font(AnalyticsTypography.footnote)
                    .foregroundColor(AnalyticsPalette.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, AnalyticsSpacing.s)
                self.heroCard(stats: stats)
                self.initiatorCard(stats: stats)
                self.responseCard(stats: stats)
                self.contributionCard(stats: stats)
                self.detailsCard(stats: stats)
                HStack(alignment: .top, spacing: 12.0) {
                    AnalyticsTopItemsCard(title: "Топ слов · вы", items: stats.me.topWords, emptyText: "Пока нет данных")
                    AnalyticsTopItemsCard(title: "Топ слов · собеседник", items: stats.peer.topWords, emptyText: "Пока нет данных")
                }
                HStack(alignment: .top, spacing: 12.0) {
                    AnalyticsTopItemsCard(title: "Топ эмодзи · вы", items: stats.me.topEmojis, emptyText: "Пока нет данных")
                    AnalyticsTopItemsCard(title: "Топ эмодзи · собеседник", items: stats.peer.topEmojis, emptyText: "Пока нет данных")
                }
                self.hoursCard(stats: stats)
                self.monthsCard(stats: stats)
                self.recordsCard(stats: stats)
                VStack(spacing: 8.0) {
                    Button(action: {
                        self.onShare(stats)
                    }) {
                        HStack(spacing: AnalyticsSpacing.s) {
                            Image(systemName: "square.and.arrow.up")
                            Text("Поделиться карточкой")
                        }
                        .font(AnalyticsTypography.headline)
                        .foregroundColor(AnalyticsPalette.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 48.0)
                        .analyticsGlassSurface(cornerRadius: AnalyticsRadius.medium, interactive: true, tint: AnalyticsPalette.accent, fallbackFill: AnalyticsPalette.accent)
                    }
                    .buttonStyle(PlainButtonStyle())
                    Button(action: self.onExport) {
                        HStack(spacing: AnalyticsSpacing.s) {
                            Image(systemName: "archivebox")
                            Text("Экспорт чата")
                        }
                        .font(AnalyticsTypography.headline)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                        .frame(maxWidth: .infinity, minHeight: 48.0)
                        .analyticsGlassSurface(cornerRadius: AnalyticsRadius.medium, interactive: true, fallbackFill: AnalyticsPalette.searchFill)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.top, AnalyticsSpacing.xs)
                .padding(.bottom, AnalyticsSpacing.xl)
            }
            .padding(.horizontal, AnalyticsSpacing.m)
            .padding(.top, AnalyticsSpacing.s)
        }
    }

    private func heroCard(stats: AnalyticsChatStats) -> some View {
        VStack(alignment: .leading, spacing: AnalyticsSpacing.m) {
            HStack(alignment: .top, spacing: 12.0) {
                VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                    Text("Всего сообщений")
                        .font(AnalyticsTypography.captionMedium)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                    Text(AnalyticsUIFormat.number(stats.totalMessages))
                        .font(.system(size: 44.0, weight: .bold))
                        .foregroundColor(AnalyticsPalette.textPrimary)
                }
                Spacer(minLength: AnalyticsSpacing.s)
                Image(systemName: "chart.bar.xaxis")
                    .font(.system(size: 20.0, weight: .semibold))
                    .foregroundColor(AnalyticsPalette.accent)
                    .frame(width: 44.0, height: 44.0)
                    .background(Circle().fill(AnalyticsPalette.accent.opacity(0.12)))
            }
            Rectangle()
                .fill(AnalyticsPalette.separator.opacity(0.5))
                .frame(height: 0.5)
            HStack(alignment: .top, spacing: AnalyticsSpacing.m) {
                self.heroMetric(title: "Вы", value: String(stats.sentByMe), color: AnalyticsPalette.accent)
                self.heroMetric(title: "Собеседник", value: String(stats.sentByPeer), color: AnalyticsPalette.warm)
                self.heroMetric(title: "Активных дней", value: String(stats.activeDays), color: AnalyticsPalette.positive)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
    }

    private func heroMetric(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
            Text(value)
                .font(AnalyticsTypography.headline)
                .foregroundColor(AnalyticsPalette.textPrimary)
            HStack(spacing: 4.0) {
                Circle()
                    .fill(color)
                    .frame(width: 6.0, height: 6.0)
                Text(title)
                    .font(AnalyticsTypography.caption)
                    .foregroundColor(AnalyticsPalette.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func initiatorCard(stats: AnalyticsChatStats) -> some View {
        VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: "Кто начинает разговор", subtitle: "После паузы больше 6 часов")
            AnalyticsComparisonRow(title: "Вы", value: AnalyticsUIFormat.percent(stats.myInitiatorPercent), fraction: stats.myInitiatorPercent / 100.0, color: AnalyticsPalette.accent)
            AnalyticsComparisonRow(title: "Собеседник", value: AnalyticsUIFormat.percent(stats.peerInitiatorPercent), fraction: stats.peerInitiatorPercent / 100.0, color: AnalyticsPalette.warm)
        }
        .analyticsCard()
    }

    private func responseCard(stats: AnalyticsChatStats) -> some View {
        VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: "Среднее время ответа", subtitle: "Паузы дольше 24 часов не учитываются")
            HStack(spacing: 12.0) {
                self.responseBox(title: "Ваш ответ", value: AnalyticsUIFormat.duration(stats.myAverageResponse), color: AnalyticsPalette.accent)
                self.responseBox(title: "Ответ собеседника", value: AnalyticsUIFormat.duration(stats.peerAverageResponse), color: AnalyticsPalette.warm)
            }
        }
        .analyticsCard()
    }

    private func responseBox(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
            Text(value)
                .font(AnalyticsTypography.title)
                .foregroundColor(AnalyticsPalette.textPrimary)
            Text(title)
                .font(AnalyticsTypography.caption)
                .foregroundColor(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12.0)
        .background(RoundedRectangle(cornerRadius: AnalyticsRadius.medium, style: .continuous).fill(AnalyticsPalette.searchFill))
    }

    private func contributionCard(stats: AnalyticsChatStats) -> some View {
        VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: "Объём вклада", subtitle: "Слова и средняя длина сообщения")
            self.contributionRow(title: "Вы", words: stats.me.wordCount, characters: stats.me.characterCount, average: stats.me.averageMessageLength, color: AnalyticsPalette.accent)
            Rectangle()
                .fill(AnalyticsPalette.separator.opacity(0.5))
                .frame(height: 0.5)
            self.contributionRow(title: "Собеседник", words: stats.peer.wordCount, characters: stats.peer.characterCount, average: stats.peer.averageMessageLength, color: AnalyticsPalette.warm)
        }
        .analyticsCard()
    }

    private func contributionRow(title: String, words: Int, characters: Int, average: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
            HStack {
                Text(title)
                    .font(AnalyticsTypography.subheadline)
                    .foregroundColor(AnalyticsPalette.textPrimary)
                Spacer()
                Text("\(AnalyticsUIFormat.number(words)) слов")
                    .font(AnalyticsTypography.subheadline)
                    .foregroundColor(color)
            }
            Text("\(AnalyticsUIFormat.number(characters)) символов · \(String(format: "%.0f", average)) симв. в сообщении")
                .font(AnalyticsTypography.caption)
                .foregroundColor(AnalyticsPalette.textSecondary)
        }
    }

    private func hoursCard(stats: AnalyticsChatStats) -> some View {
        VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: "Активность по часам", subtitle: "Когда вы чаще пишете")
            AnalyticsBarsView(values: stats.hourlyActivity, labels: (0 ..< 24).map { String(format: "%02d", $0) }, labelStride: 4)
        }
        .analyticsCard()
    }

    private func monthsCard(stats: AnalyticsChatStats) -> some View {
        let monthLabels = ["янв", "фев", "мар", "апр", "май", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]
        return VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: "Активность по месяцам")
            AnalyticsBarsView(values: stats.monthlyActivity, labels: monthLabels, labelStride: 1, height: 70.0)
        }
        .analyticsCard()
    }

    private func detailsCard(stats: AnalyticsChatStats) -> some View {
        let totalWords = stats.me.wordCount + stats.peer.wordCount
        let totalCharacters = stats.me.characterCount + stats.peer.characterCount
        let totalMedia = stats.me.mediaCount + stats.peer.mediaCount
        return VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: "Подробная статистика", subtitle: "По всем сообщениям в локальном кэше")
            self.detailRow(title: "Слов всего", value: AnalyticsUIFormat.number(totalWords))
            self.detailRow(title: "Символов всего", value: AnalyticsUIFormat.number(totalCharacters))
            self.detailRow(title: "Медиафайлов", value: AnalyticsUIFormat.number(totalMedia))
            self.detailRow(title: "Средняя длина", value: String(format: "%.0f симв.", stats.totalMessages > 0 ? Double(totalCharacters) / Double(stats.totalMessages) : 0.0))
            self.detailRow(title: "Сообщений в день", value: String(format: "%.1f", stats.averageMessagesPerDay))
            self.detailRow(title: "Активных дней", value: AnalyticsUIFormat.number(stats.activeDays))
            self.detailRow(title: "Первое сообщение", value: AnalyticsUIFormat.date(stats.firstMessageDate))
        }
        .analyticsCard()
    }

    private func detailRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(AnalyticsTypography.callout)
                .foregroundColor(AnalyticsPalette.textPrimary)
            Spacer()
            Text(value)
                .font(AnalyticsTypography.subheadline)
                .foregroundColor(AnalyticsPalette.textSecondary)
        }
    }

    private func recordsCard(stats: AnalyticsChatStats) -> some View {
        VStack(alignment: .leading, spacing: 12.0) {
            AnalyticsCardHeader(title: "Рекорды чата")
            HStack {
                VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                    Text(AnalyticsUIFormat.date(stats.firstMessageDate))
                        .font(AnalyticsTypography.subheadline)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                    Text("Первое сообщение")
                        .font(AnalyticsTypography.caption)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: AnalyticsSpacing.xs) {
                    Text(AnalyticsUIFormat.dayMonth(stats.topDayDate))
                        .font(AnalyticsTypography.subheadline)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                    Text("\(stats.topDayCount) сообщений · рекорд дня")
                        .font(AnalyticsTypography.caption)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                }
            }
        }
        .analyticsCard()
    }
}
