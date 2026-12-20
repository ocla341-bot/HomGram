import Foundation
import SwiftUI
import UIKit
import Postbox
import TelegramCore
import AccountContext

final class AnalyticsExportViewModel: ObservableObject {
    @Published var chats: [AnalyticsChatRef] = []
    @Published var isLoadingChats = true
    @Published var selectedPeerIds: Set<Int64> = []
    @Published var selectionTouched = false

    @Published var includeAccountInfo = true
    @Published var includeContacts = true
    @Published var includePrivateChats = true
    @Published var includeGroups = true
    @Published var includeChannels = true
    @Published var includeSavedMessages = true

    @Published var includePhotos = true
    @Published var includeVideos = false
    @Published var includeVoice = true
    @Published var includeRoundVideos = false
    @Published var includeStickers = false
    @Published var includeFiles = false
    @Published var maxFileSizeMB: Double = 8.0

    @Published var allTime = true
    @Published var dateFrom = Date().addingTimeInterval(-365.0 * 24.0 * 3600.0)
    @Published var dateTo = Date()

    @Published var formatHTML = true
    @Published var formatJSON = true

    @Published var isRunning = false
    @Published var progress: AnalyticsExportProgress?
    @Published var finishedURL: URL?
    @Published var errorText: String?

    let presetPeerId: Int64?
    let presetTitle: String?

    var onFinished: ((URL) -> Void)?
    var onCancelled: (() -> Void)?
    var onStarted: (() -> Void)?
    var onStopped: (() -> Void)?

    private var service: TelegramDesktopExportService?
    private var started = false

    init(presetPeerId: Int64? = nil, presetTitle: String? = nil) {
        self.presetPeerId = presetPeerId
        self.presetTitle = presetTitle
        if let presetPeerId {
            self.selectedPeerIds = [presetPeerId]
        }
    }

    func load(context: AccountContext) {
        guard !self.started else {
            return
        }
        self.started = true
        if self.presetPeerId != nil {
            self.isLoadingChats = false
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let chats = AnalyticsData.loadAllChats(context: context, includePrivate: true, includeGroups: true, includeChannels: true, includeSavedMessages: true)
            DispatchQueue.main.async {
                self.chats = chats
                self.isLoadingChats = false
            }
        }
    }

    func start(context: AccountContext) {
        guard !self.isRunning else {
            return
        }
        if self.presetPeerId == nil && self.selectionTouched && self.selectedPeerIds.isEmpty {
            self.errorText = "Выберите хотя бы один чат"
            return
        }
        self.errorText = nil
        self.finishedURL = nil
        self.isRunning = true

        var options = AnalyticsExportOptions()
        options.includeAccountInfo = self.includeAccountInfo
        options.includeContacts = self.includeContacts
        options.includePrivateChats = self.includePrivateChats
        options.includeGroups = self.includeGroups
        options.includeChannels = self.includeChannels
        options.includeSavedMessages = self.includeSavedMessages
        options.includePhotos = self.includePhotos
        options.includeVideos = self.includeVideos
        options.includeVoiceMessages = self.includeVoice
        options.includeRoundVideos = self.includeRoundVideos
        options.includeStickers = self.includeStickers
        options.includeFiles = self.includeFiles
        options.maxFileSize = Int64(max(1.0, self.maxFileSizeMB) * 1024.0 * 1024.0)
        if !self.allTime {
            options.dateFrom = self.dateFrom
            options.dateTo = Calendar.current.date(bySettingHour: 23, minute: 59, second: 59, of: self.dateTo)
        }
        options.formatHTML = self.formatHTML
        options.formatJSON = self.formatJSON
        if let presetPeerId = self.presetPeerId {
            options.selectedPeerIds = [presetPeerId]
        } else if !self.selectedPeerIds.isEmpty {
            options.selectedPeerIds = self.selectedPeerIds
        }

        let service = TelegramDesktopExportService(context: context, options: options)
        self.service = service
        self.onStarted?()
        service.start(progress: { [weak self] value in
            DispatchQueue.main.async {
                self?.progress = value
            }
        }, completion: { [weak self] result in
            guard let self else {
                return
            }
            self.isRunning = false
            self.onStopped?()
            switch result {
            case let .success(url):
                self.finishedURL = url
                self.onFinished?(url)
            case let .failure(error):
                if let exportError = error as? AnalyticsExportError, case .cancelled = exportError {
                    self.errorText = "Экспорт отменён"
                    self.onCancelled?()
                } else {
                    self.errorText = "Не удалось выполнить экспорт"
                }
            }
        })
    }

    func cancel() {
        self.service?.cancel()
    }
}

struct AnalyticsToggleRow: View {
    let title: String
    let subtitle: String?
    @Binding var value: Bool

    init(title: String, subtitle: String? = nil, value: Binding<Bool>) {
        self.title = title
        self.subtitle = subtitle
        self._value = value
    }

    var body: some View {
        HStack(spacing: 12.0) {
            VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                Text(self.title)
                    .font(AnalyticsTypography.calloutMedium)
                    .foregroundColor(AnalyticsPalette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(AnalyticsTypography.caption)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                }
            }
            Spacer()
            Toggle("", isOn: self.$value)
                .labelsHidden()
                .toggleStyle(SwitchToggleStyle(tint: AnalyticsPalette.accent))
        }
        .padding(.vertical, 4.0)
        .frame(minHeight: 44.0)
    }
}

struct AnalyticsSectionCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12.0) {
            Text(title)
                .font(AnalyticsTypography.headline)
                .foregroundColor(AnalyticsPalette.textPrimary)
            self.content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .analyticsCard()
    }
}

struct AnalyticsChatSelectionSheet: View {
    @Binding var isPresented: Bool
    @Binding var selected: Set<Int64>
    let chats: [AnalyticsChatRef]
    let isLoading: Bool

    init(isPresented: Binding<Bool>, selected: Binding<Set<Int64>>, chats: [AnalyticsChatRef], isLoading: Bool) {
        self._isPresented = isPresented
        self._selected = selected
        self.chats = chats
        self.isLoading = isLoading
    }

    @State private var query = ""

    var body: some View {
        NavigationView {
            List {
                if self.isLoading {
                    HStack {
                        Spacer()
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: AnalyticsPalette.accent))
                        Spacer()
                    }
                } else if self.filteredChats.isEmpty {
                    Text("Нет чатов")
                        .font(AnalyticsTypography.body)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                }
                ForEach(self.filteredChats, id: \.id) { chat in
                    Button(action: {
                        if self.selected.contains(chat.id) {
                            self.selected.remove(chat.id)
                        } else {
                            self.selected.insert(chat.id)
                        }
                    }) {
                        HStack(spacing: 12.0) {
                            Image(systemName: self.selected.contains(chat.id) ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 17.0, weight: .medium))
                                .foregroundColor(self.selected.contains(chat.id) ? AnalyticsPalette.accent : AnalyticsPalette.textSecondary)
                            VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                                Text(chat.title)
                                    .font(AnalyticsTypography.body)
                                    .foregroundColor(AnalyticsPalette.textPrimary)
                                Text(chat.subtitle)
                                    .font(AnalyticsTypography.caption)
                                    .foregroundColor(AnalyticsPalette.textSecondary)
                            }
                        }
                        .frame(minHeight: 44.0)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                    .listRowBackground(AnalyticsPalette.cardTop)
                }
            }
            .listStyle(PlainListStyle())
            .background(AnalyticsPalette.backgroundTop)
            .searchable(text: self.$query)
            .navigationBarTitle("Выбор чатов", displayMode: .inline)
            .navigationBarItems(trailing: Button("Готово") {
                self.isPresented = false
            })
        }

    }

    private var filteredChats: [AnalyticsChatRef] {
        if self.query.isEmpty {
            return self.chats
        }
        return self.chats.filter { $0.title.lowercased().contains(self.query.lowercased()) }
    }
}

struct AnalyticsExportRootView: View {
    private let context: AccountContext
    @ObservedObject private var model: AnalyticsExportViewModel
    private let onClose: () -> Void

    @State private var showChatPicker = false

    init(context: AccountContext, model: AnalyticsExportViewModel, onClose: @escaping () -> Void) {
        self.context = context
        self.model = model
        self.onClose = onClose
    }

    public var body: some View {
        ZStack {
            AnalyticsGradientBackground()
            VStack(spacing: 0) {
                self.header
                ScrollView {
                    VStack(spacing: AnalyticsSpacing.m) {
                        if self.model.presetPeerId != nil {
                            self.presetCard
                        } else {
                            self.chatsCard
                        }
                        self.mediaCard
                        self.periodCard
                        self.formatCard
                        if let errorText = self.model.errorText {
                            Text(errorText)
                                .font(AnalyticsTypography.caption)
                                .foregroundColor(AnalyticsPalette.destructive)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if self.model.isRunning {
                            self.progressCard
                        } else {
                            Button(action: {
                                self.model.start(context: self.context)
                            }) {
                                HStack(spacing: AnalyticsSpacing.s) {
                                    Image(systemName: "arrow.down.doc")
                                    Text("Начать экспорт")
                                }
                                .font(AnalyticsTypography.headline)
                                .foregroundColor(AnalyticsPalette.onAccent)
                                .frame(maxWidth: .infinity, minHeight: 48.0)
                                .analyticsGlassSurface(cornerRadius: AnalyticsRadius.medium, interactive: true, tint: AnalyticsPalette.accent, fallbackFill: AnalyticsPalette.accent)
                            }
                            .buttonStyle(PlainButtonStyle())
                            .padding(.top, AnalyticsSpacing.xs)
                            Text("Файлы сохраняются в DataExport_YYYY-MM-DD.zip и открываются через «Поделиться» (Файлы, iCloud, AirDrop).")
                                .font(AnalyticsTypography.footnote)
                                .foregroundColor(AnalyticsPalette.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, AnalyticsSpacing.m)
                        }
                        Spacer(minLength: AnalyticsSpacing.l)
                    }
                    .padding(.horizontal, AnalyticsSpacing.m)
                    .padding(.top, AnalyticsSpacing.s)
                }
            }
            .sheet(isPresented: self.$showChatPicker, onDismiss: {
                self.model.selectionTouched = true
            }, content: {
                AnalyticsChatSelectionSheet(isPresented: self.$showChatPicker, selected: self.$model.selectedPeerIds, chats: self.model.chats, isLoading: self.model.isLoadingChats)
            })
        }

        .onAppear {
            self.model.load(context: self.context)
        }
    }

    private var header: some View {
        AnalyticsNavigationBar(title: "Экспорт данных", onBack: self.onClose)
    }

    private var presetCard: some View {
        AnalyticsSectionCard(title: "Чат") {
            HStack {
                VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                    Text(self.model.presetTitle ?? "Выбранный чат")
                        .font(AnalyticsTypography.headline)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                    Text("Экспорт только этой переписки, как «Export chat history» в Telegram Desktop")
                        .font(AnalyticsTypography.caption)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                }
                Spacer()
            }
        }
    }

    private var chatsCard: some View {
        AnalyticsSectionCard(title: "Что экспортировать") {
            AnalyticsToggleRow(title: "Информация об аккаунте", subtitle: "Имя, username, телефон, аватарка", value: self.$model.includeAccountInfo)
            AnalyticsToggleRow(title: "Список контактов", subtitle: "Имена и телефоны", value: self.$model.includeContacts)
            AnalyticsToggleRow(title: "Личные чаты", value: self.$model.includePrivateChats)
            AnalyticsToggleRow(title: "Группы", value: self.$model.includeGroups)
            AnalyticsToggleRow(title: "Каналы", value: self.$model.includeChannels)
            AnalyticsToggleRow(title: "Избранное", value: self.$model.includeSavedMessages)
            Button(action: {
                self.showChatPicker = true
            }) {
                HStack {
                    Image(systemName: "checklist")
                    Text(self.model.selectedPeerIds.isEmpty ? "Выбрать конкретные чаты" : "Выбрано чатов: \(self.model.selectedPeerIds.count)")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13.0, weight: .semibold))
                }
                .font(AnalyticsTypography.calloutMedium)
                .foregroundColor(AnalyticsPalette.accent)
                .frame(minHeight: 44.0)
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainButtonStyle())
            .padding(.top, AnalyticsSpacing.xs)
        }
    }

    private var mediaCard: some View {
        AnalyticsSectionCard(title: "Типы медиафайлов") {
            AnalyticsToggleRow(title: "Фотографии", subtitle: "photos/", value: self.$model.includePhotos)
            AnalyticsToggleRow(title: "Видеофайлы", subtitle: "video_files/", value: self.$model.includeVideos)
            AnalyticsToggleRow(title: "Голосовые сообщения", subtitle: "voice_messages/", value: self.$model.includeVoice)
            AnalyticsToggleRow(title: "Видеосообщения (кружки)", subtitle: "round_video_messages/", value: self.$model.includeRoundVideos)
            AnalyticsToggleRow(title: "Стикеры", subtitle: "stickers/", value: self.$model.includeStickers)
            AnalyticsToggleRow(title: "Файлы и документы", subtitle: "files/", value: self.$model.includeFiles)
            VStack(alignment: .leading, spacing: AnalyticsSpacing.s) {
                HStack {
                    Text("Лимит размера файла")
                        .font(AnalyticsTypography.calloutMedium)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                    Spacer()
                    Text(String(format: "%.0f МБ", self.model.maxFileSizeMB))
                        .font(AnalyticsTypography.subheadline)
                        .foregroundColor(AnalyticsPalette.accent)
                }
                Slider(value: self.$model.maxFileSizeMB, in: 1.0 ... 500.0, step: 1.0)
                    .accentColor(AnalyticsPalette.accent)
                Text("По умолчанию 8 МБ — как в Telegram Desktop, чтобы не переполнить память iPhone.")
                    .font(AnalyticsTypography.footnote)
                    .foregroundColor(AnalyticsPalette.textSecondary)
            }
            .padding(.top, AnalyticsSpacing.s)
        }
    }

    private var periodCard: some View {
        AnalyticsSectionCard(title: "Период дат") {
            Toggle(isOn: self.$model.allTime) {
                Text("За всё время")
                    .font(AnalyticsTypography.calloutMedium)
                    .foregroundColor(AnalyticsPalette.textPrimary)
            }
            .toggleStyle(SwitchToggleStyle(tint: AnalyticsPalette.accent))
            if !self.model.allTime {
                DatePicker("С", selection: self.$model.dateFrom, displayedComponents: .date)
                    .font(AnalyticsTypography.callout)
                    .accentColor(AnalyticsPalette.accent)
                DatePicker("По", selection: self.$model.dateTo, displayedComponents: .date)
                    .font(AnalyticsTypography.callout)
                    .accentColor(AnalyticsPalette.accent)
            }
        }
    }

    private var formatCard: some View {
        AnalyticsSectionCard(title: "Формат экспорта") {
            AnalyticsToggleRow(title: "HTML", subtitle: "export_results.html, messages.html, css/style.css", value: self.$model.formatHTML)
            AnalyticsToggleRow(title: "JSON", subtitle: "result.json по схеме Telegram Desktop", value: self.$model.formatJSON)
        }
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 12.0) {
            HStack {
                Text(self.model.progress?.chatTitle ?? "Подготовка…")
                    .font(AnalyticsTypography.subheadline)
                    .foregroundColor(AnalyticsPalette.textPrimary)
                    .lineLimit(1)
                Spacer()
                Text("\(self.model.progress?.messagesProcessed ?? 0) сообщений")
                    .font(AnalyticsTypography.caption)
                    .foregroundColor(AnalyticsPalette.textSecondary)
            }
            ProgressView(value: self.model.progress?.fraction ?? 0.02)
                .progressViewStyle(LinearProgressViewStyle(tint: AnalyticsPalette.accent))
            HStack {
                Text("Архив: \(AnalyticsUIFormat.megabytes(self.model.progress?.bytesWritten ?? 0))")
                    .font(AnalyticsTypography.caption)
                    .foregroundColor(AnalyticsPalette.textSecondary)
                Spacer()
                Button(action: {
                    self.model.cancel()
                }) {
                    Text("Отмена")
                        .font(AnalyticsTypography.calloutMedium)
                        .foregroundColor(AnalyticsPalette.destructive)
                        .padding(.horizontal, AnalyticsSpacing.m)
                        .frame(minHeight: 44.0)
                        .analyticsGlassSurface(in: Capsule(), interactive: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PlainButtonStyle())
            }
        }
        .analyticsCard()
    }
}
