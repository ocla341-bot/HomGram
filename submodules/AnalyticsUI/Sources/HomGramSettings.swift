import Foundation
import UIKit
import SwiftUI
import Darwin
import TelegramCore
import AccountContext
import Display

private enum HomGramDefaults {
    static let suite = UserDefaults.standard

    static func bool(_ key: String, _ fallback: Bool) -> Bool {
        if suite.object(forKey: key) == nil {
            return fallback
        }
        return suite.bool(forKey: key)
    }

    static func double(_ key: String, _ fallback: Double) -> Double {
        if suite.object(forKey: key) == nil {
            return fallback
        }
        return suite.double(forKey: key)
    }

    static func string(_ key: String, _ fallback: String) -> String {
        return suite.string(forKey: key) ?? fallback
    }
}

public final class HomGramSettingsStore: ObservableObject {
    public static let shared = HomGramSettingsStore()

    @Published public var ghostEnabled: Bool { didSet { self.persist() } }
    @Published public var ghostDontRead: Bool { didSet { self.persist() } }
    @Published public var ghostHideTyping: Bool { didSet { self.persist() } }
    @Published public var ghostOffline: Bool { didSet { self.persist() } }
    @Published public var ghostStories: Bool { didSet { self.persist() } }
    @Published public var ghostReadOnSend: Bool { didSet { self.persist() } }
    @Published public var saveDeleted: Bool { didSet { self.persist() } }
    @Published public var saveEdits: Bool { didSet { self.persist() } }
    @Published public var exactTime: Bool { didSet { self.persist() } }
    @Published public var cleanLinks: Bool { didSet { self.persist() } }

    private init() {
        let defaults = HomGramDefaults.suite
        self.ghostEnabled = defaults.bool(forKey: "homgram_ghost_enabled")
        self.ghostDontRead = HomGramDefaults.bool("homgram_ghost_dont_read", true)
        self.ghostHideTyping = HomGramDefaults.bool("homgram_ghost_hide_typing", true)
        self.ghostOffline = HomGramDefaults.bool("homgram_ghost_offline", true)
        self.ghostStories = HomGramDefaults.bool("homgram_ghost_stories", true)
        self.ghostReadOnSend = HomGramDefaults.bool("homgram_ghost_read_on_send", false)
        self.saveDeleted = HomGramDefaults.bool("homgram_save_deleted", true)
        self.saveEdits = HomGramDefaults.bool("homgram_save_edits", true)
        self.exactTime = HomGramDefaults.bool("homgram_exact_time", false)
        self.cleanLinks = HomGramDefaults.bool("homgram_clean_links", false)
    }

    private func persist() {
        let values: [String: Any] = [
            "homgram_ghost_enabled": self.ghostEnabled,
            "homgram_ghost_dont_read": self.ghostDontRead,
            "homgram_ghost_hide_typing": self.ghostHideTyping,
            "homgram_ghost_offline": self.ghostOffline,
            "homgram_ghost_stories": self.ghostStories,
            "homgram_ghost_read_on_send": self.ghostReadOnSend,
            "homgram_save_deleted": self.saveDeleted,
            "homgram_save_edits": self.saveEdits,
            "homgram_exact_time": self.exactTime,
            "homgram_clean_links": self.cleanLinks
        ]
        for (key, value) in values {
            HomGramDefaults.suite.set(value, forKey: key)
        }
        HomGramPersistence.write(values)
    }
}

public final class HomGramAppearanceManager: ObservableObject {
    public static let shared = HomGramAppearanceManager()
    public static let didChangeNotification = Notification.Name("HomGramAppearanceDidChange")

    @Published public var bubbleRadius: Double { didSet { self.persist() } }
    @Published public var customBubbleColorEnabled: Bool { didSet { self.persist() } }
    @Published public var bubbleColorHex: String { didSet { self.persist() } }
    @Published public var customIncomingBubbleColorEnabled: Bool { didSet { self.persist() } }
    @Published public var incomingBubbleColorHex: String { didSet { self.persist() } }
    @Published public var bubbleOpacity: Double { didSet { self.persist() } }
    @Published public var incomingBubbleOpacity: Double { didSet { self.persist() } }
    @Published public var accentColorHex: String { didSet { self.persist() } }
    @Published public var useGlassCards: Bool { didSet { self.persist() } }
    @Published public var avatarShape: String { didSet { self.persist() } }
    @Published public var hideStories: Bool { didSet { self.persist() } }
    @Published public var hideGiftButton: Bool { didSet { self.persist() } }
    @Published public var customChatListTitle: String { didSet { self.persist() } }

    private init() {
        self.bubbleRadius = HomGramDefaults.double("homgram_bubble_radius", 16.0)
        self.customBubbleColorEnabled = HomGramDefaults.bool("homgram_custom_bubble_color", false)
        self.bubbleColorHex = HomGramDefaults.string("homgram_bubble_color_hex", "#3390EC")
        self.customIncomingBubbleColorEnabled = HomGramDefaults.bool("homgram_custom_incoming_bubble_color", false)
        self.incomingBubbleColorHex = HomGramDefaults.string("homgram_incoming_bubble_color_hex", "#232E3C")
        self.bubbleOpacity = HomGramDefaults.double("homgram_bubble_opacity", 1.0)
        self.incomingBubbleOpacity = HomGramDefaults.double("homgram_incoming_bubble_opacity", 1.0)
        self.accentColorHex = HomGramDefaults.string("homgram_accent_color_hex", "#3390EC")
        if #available(iOS 26.0, *) {
            self.useGlassCards = HomGramDefaults.bool("homgram_use_glass_cards", true)
        } else {
            self.useGlassCards = false
        }
        self.avatarShape = HomGramDefaults.string("homgram_avatar_shape", "circle")
        self.hideStories = HomGramDefaults.bool("homgram_hide_stories", false)
        self.hideGiftButton = HomGramDefaults.bool("homgram_hide_gift_button", false)
        self.customChatListTitle = HomGramDefaults.string("homgram_custom_chatlist_title", "")
    }

    public func reset() {
        self.bubbleRadius = 16.0
        self.customBubbleColorEnabled = false
        self.bubbleColorHex = "#3390EC"
        self.customIncomingBubbleColorEnabled = false
        self.incomingBubbleColorHex = "#232E3C"
        self.bubbleOpacity = 1.0
        self.incomingBubbleOpacity = 1.0
        self.accentColorHex = "#3390EC"
        self.useGlassCards = true
        self.avatarShape = "circle"
        self.hideStories = false
        self.hideGiftButton = false
        self.customChatListTitle = ""
    }

    private func persist() {
        let values: [String: Any] = [
            "homgram_bubble_radius": self.bubbleRadius,
            "homgram_custom_bubble_color": self.customBubbleColorEnabled,
            "homgram_bubble_color_hex": self.bubbleColorHex,
            "homgram_custom_incoming_bubble_color": self.customIncomingBubbleColorEnabled,
            "homgram_incoming_bubble_color_hex": self.incomingBubbleColorHex,
            "homgram_bubble_opacity": self.bubbleOpacity,
            "homgram_incoming_bubble_opacity": self.incomingBubbleOpacity,
            "homgram_accent_color_hex": self.accentColorHex,
            "homgram_use_glass_cards": self.useGlassCards,
            "homgram_avatar_shape": self.avatarShape,
            "homgram_hide_stories": self.hideStories,
            "homgram_hide_gift_button": self.hideGiftButton,
            "homgram_custom_chatlist_title": self.customChatListTitle
        ]
        for (key, value) in values {
            HomGramDefaults.suite.set(value, forKey: key)
        }
        HomGramPersistence.write(values)
        NotificationCenter.default.post(name: HomGramAppearanceManager.didChangeNotification, object: self)
    }
}

enum HomGramPersistence {
    static var fileUrl: URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return directory.appendingPathComponent("homgram_settings.json")
    }

    static func write(_ values: [String: Any]) {
        var merged: [String: Any] = [:]
        if let data = try? Data(contentsOf: self.fileUrl), let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            merged = existing
        }
        for (key, value) in values {
            merged[key] = value
        }
        if let data = try? JSONSerialization.data(withJSONObject: merged, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: self.fileUrl, options: .atomic)
        }
    }
}

public final class HomGramStorage {
    public static let shared = HomGramStorage()

    private struct EditRecord: Codable {
        var messageId: Int64
        var text: String
        var date: Double
    }

    private var deletedIds: Set<Int64> = []
    private var edits: [Int64: [EditRecord]] = [:]

    private init() {
        self.load()
    }

    public func markDeleted(messageId: Int64) {
        self.deletedIds.insert(messageId)
        self.save()
    }

    public func isDeleted(messageId: Int64) -> Bool {
        return self.deletedIds.contains(messageId)
    }

    public func recordEdit(messageId: Int64, oldText: String) {
        var records = self.edits[messageId] ?? []
        records.append(EditRecord(messageId: messageId, text: oldText, date: Date().timeIntervalSince1970))
        self.edits[messageId] = records
        self.save()
    }

    public func editHistory(messageId: Int64) -> [(text: String, date: Date)] {
        return (self.edits[messageId] ?? []).map { ($0.text, Date(timeIntervalSince1970: $0.date)) }
    }

    public func clear() {
        self.deletedIds.removeAll()
        self.edits.removeAll()
        self.save()
    }

    private var fileUrl: URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return directory.appendingPathComponent("homgram_storage.json")
    }

    private func load() {
        guard let data = try? Data(contentsOf: self.fileUrl), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        if let ids = object["deleted"] as? [Int64] {
            self.deletedIds = Set(ids)
        }
        if let edits = object["edits"] as? [String: [[String: Any]]] {
            for (key, records) in edits {
                guard let messageId = Int64(key) else { continue }
                self.edits[messageId] = records.compactMap { record in
                    guard let text = record["text"] as? String, let date = record["date"] as? Double else { return nil }
                    return EditRecord(messageId: messageId, text: text, date: date)
                }
            }
        }
    }

    private func save() {
        let object: [String: Any] = [
            "deleted": Array(self.deletedIds),
            "edits": Dictionary(uniqueKeysWithValues: self.edits.map { key, value in
                (String(key), value.map { ["text": $0.text, "date": $0.date] })
            })
        ]
        if let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted]) {
            try? data.write(to: self.fileUrl, options: .atomic)
        }
    }
}

private struct HomGramRowToggle: View {
    let title: String
    var subtitle: String?
    @Binding var value: Bool

    var body: some View {
        Toggle(isOn: self.$value) {
            VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                Text(self.title)
                    .font(AnalyticsTypography.body)
                    .foregroundColor(AnalyticsPalette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(AnalyticsTypography.caption)
                        .foregroundColor(AnalyticsPalette.textSecondary)
                }
            }
        }
        .toggleStyle(SwitchToggleStyle(tint: AnalyticsPalette.accent))
    }
}

private struct HomGramLinkRow: View {
    let title: String
    var subtitle: String?
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            HStack(spacing: 12.0) {
                Image(systemName: self.systemImage)
                    .font(.system(size: 17.0, weight: .medium))
                    .foregroundColor(AnalyticsPalette.accent)
                    .frame(width: 32.0, height: 32.0)
                    .background(Circle().fill(AnalyticsPalette.accent.opacity(0.12)))
                VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                    Text(self.title)
                        .font(AnalyticsTypography.body)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                    if let subtitle {
                        Text(subtitle)
                            .font(AnalyticsTypography.caption)
                            .foregroundColor(AnalyticsPalette.textSecondary)
                    }
                }
                Spacer(minLength: AnalyticsSpacing.s)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 13.0, weight: .semibold))
                    .foregroundColor(AnalyticsPalette.textSecondary)
            }
            .frame(minHeight: 44.0)
            .contentShape(Rectangle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

private struct HomGramCard<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12.0) {
            Text(self.title)
                .font(AnalyticsTypography.headline)
                .foregroundColor(AnalyticsPalette.textPrimary)
            self.content
        }
        .padding(AnalyticsSpacing.m)
        .analyticsGlassSurface(cornerRadius: AnalyticsRadius.large, fallbackFill: AnalyticsPalette.cardTop, fallbackShadow: true)
    }
}

struct HomGramSettingsView: View {
    let onClose: () -> Void
    let context: AccountContext?
    @StateObject private var settings = HomGramSettingsStore.shared
    @State private var builtinProxy = UserDefaults.standard.bool(forKey: "homgram_builtin_proxy")

    init(context: AccountContext? = nil, onClose: @escaping () -> Void) {
        self.context = context
        self.onClose = onClose
    }

    var body: some View {
        ZStack {
            AnalyticsBackdrop()
            VStack(spacing: 0.0) {
                HStack {
                    AnalyticsGlassBackButton(action: self.onClose)
                    Spacer()
                }
                .padding(.horizontal, AnalyticsSpacing.m)
                .padding(.top, 48.0)
                ScrollView {
                    VStack(spacing: AnalyticsSpacing.m) {
                        Text("HomGram")
                            .font(AnalyticsTypography.display)
                            .foregroundColor(AnalyticsPalette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, AnalyticsSpacing.xs)

                        HomGramCard(title: "Обход") {
                            HomGramRowToggle(title: "Встроенный мост HomGram (без VPN)", subtitle: "Скрытый MTProto-прокси для обхода блокировок", value: Binding(get: {
                                return self.builtinProxy
                            }, set: { value in
                                self.builtinProxy = value
                                if let context = self.context {
                                    HomGramBuiltinProxy.setEnabled(value, context: context)
                                }
                            }))
                        }

                        HomGramCard(title: "Режим призрака") {
                            HomGramRowToggle(title: "Режим призрака", subtitle: "Общий переключатель для всех функций ниже", value: self.$settings.ghostEnabled)
                            Rectangle()
                                .fill(AnalyticsPalette.separator.opacity(0.5))
                                .frame(height: 0.5)
                            VStack(spacing: 12.0) {
                                HomGramRowToggle(title: "Не читать сообщения", subtitle: "Не отправлять readHistory / readMessageContents", value: self.$settings.ghostDontRead)
                                HomGramRowToggle(title: "Скрывать «печатает…»", subtitle: "Не отправлять setTyping", value: self.$settings.ghostHideTyping)
                                HomGramRowToggle(title: "Не отправлять «в сети»", subtitle: "Оставаться «был(а) недавно»", value: self.$settings.ghostOffline)
                                HomGramRowToggle(title: "Анонимный просмотр сторис", subtitle: "Не отправлять stories.readStories", value: self.$settings.ghostStories)
                                HomGramRowToggle(title: "Авто-чтение при ответе", subtitle: "Помечать входящие прочитанными после отправки", value: self.$settings.ghostReadOnSend)
                            }
                            .disabled(!self.settings.ghostEnabled)
                            .opacity(self.settings.ghostEnabled ? 1.0 : 0.5)
                        }

                        HomGramCard(title: "Анти-удаление и история правок") {
                            HomGramRowToggle(title: "Сохранять удалённые сообщения", subtitle: "Помечать удалённые в локальном хранилище", value: self.$settings.saveDeleted)
                            HomGramRowToggle(title: "Сохранять историю редактирования", subtitle: "Хранить предыдущие версии текста", value: self.$settings.saveEdits)
                            Text("Сохранённые данные лежат только на этом iPhone и не отправляются на сервер.")
                                .font(AnalyticsTypography.caption)
                                .foregroundColor(AnalyticsPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HomGramCard(title: "Удобство и приватность") {
                            HomGramRowToggle(title: "Точное время с секундами", value: self.$settings.exactTime)
                            HomGramRowToggle(title: "Очищать ссылки от трекеров", subtitle: "UTM, fbclid, yclid, igshid, si", value: self.$settings.cleanLinks)
                            Button(action: {
                                HomGramStorage.shared.clear()
                                HomGramPersistence.write([:])
                            }) {
                                HStack {
                                    Image(systemName: "trash")
                                    Text("Очистить локальный кэш правок и удалёнки")
                                }
                                .font(AnalyticsTypography.calloutMedium)
                                .foregroundColor(AnalyticsPalette.destructive)
                                .frame(minHeight: 44.0)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(PlainButtonStyle())
                            .padding(.top, AnalyticsSpacing.xs)
                        }

                        HomGramCard(title: "О проекте") {
                            HomGramLinkRow(title: "Официальный канал HomGram", subtitle: "Новости и обновления", systemImage: "megaphone", action: {
                                if let context = self.context {
                                    context.sharedContext.applicationBindings.openUrl("https://t.me/Hom_Gram")
                                }
                            })
                        }
                    }
                    .padding(.horizontal, AnalyticsSpacing.m)
                    .padding(.top, AnalyticsSpacing.s)
                    .padding(.bottom, AnalyticsSpacing.xl)
                }
            }
        }
    }
}

public struct HomGramCustomizationView: View {
    @ObservedObject private var appearance = HomGramAppearanceManager.shared
    @Environment(\.presentationMode) private var presentationMode
    private let onClose: (() -> Void)?

    public init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    private func close() {
        if let onClose {
            onClose()
        } else {
            self.presentationMode.wrappedValue.dismiss()
        }
    }

    private var bubbleColor: Color {
        return Color(homgramHex: self.appearance.bubbleColorHex)
    }

    private var incomingBubbleColor: Color {
        return Color(homgramHex: self.appearance.incomingBubbleColorHex)
    }

    public var body: some View {
        ZStack {
            AnalyticsBackdrop()
            ScrollView {
                VStack(spacing: AnalyticsSpacing.m) {
                    Color.clear.frame(height: 52.0)
                    self.livePreview

                    HomGramCard(title: "Пузыри сообщений") {
                        VStack(alignment: .leading, spacing: AnalyticsSpacing.s) {
                            HStack {
                                Text("Скругление углов")
                                Spacer()
                                Text("\(Int(self.appearance.bubbleRadius)) pt")
                                    .foregroundColor(AnalyticsPalette.textSecondary)
                            }
                            Slider(value: self.$appearance.bubbleRadius, in: 4.0 ... 24.0, step: 1.0)
                                .accentColor(AnalyticsPalette.accent)
                            Toggle("Кастомный цвет пузырей", isOn: self.$appearance.customBubbleColorEnabled)
                                .toggleStyle(SwitchToggleStyle(tint: AnalyticsPalette.accent))
                            if self.appearance.customBubbleColorEnabled {
                                ColorPicker("Цвет исходящих", selection: Binding(get: {
                                    return self.bubbleColor
                                }, set: { color in
                                    self.appearance.bubbleColorHex = color.homgramHex
                                }), supportsOpacity: false)
                            }
                            HStack {
                                Text("Прозрачность")
                                Spacer()
                                Text("\(Int(self.appearance.bubbleOpacity * 100.0))%")
                                    .foregroundColor(AnalyticsPalette.textSecondary)
                            }
                            Slider(value: self.$appearance.bubbleOpacity, in: 0.5 ... 1.0, step: 0.05)
                                .accentColor(AnalyticsPalette.accent)
                            Rectangle()
                                .fill(AnalyticsPalette.separator.opacity(0.5))
                                .frame(height: 0.5)
                            Toggle("Кастомный цвет входящих", isOn: self.$appearance.customIncomingBubbleColorEnabled)
                                .toggleStyle(SwitchToggleStyle(tint: AnalyticsPalette.accent))
                            if self.appearance.customIncomingBubbleColorEnabled {
                                ColorPicker("Цвет входящих", selection: Binding(get: {
                                    return self.incomingBubbleColor
                                }, set: { color in
                                    self.appearance.incomingBubbleColorHex = color.homgramHex
                                }), supportsOpacity: false)
                            }
                            HStack {
                                Text("Прозрачность входящих")
                                Spacer()
                                Text("\(Int(self.appearance.incomingBubbleOpacity * 100.0))%")
                                    .foregroundColor(AnalyticsPalette.textSecondary)
                            }
                            Slider(value: self.$appearance.incomingBubbleOpacity, in: 0.5 ... 1.0, step: 0.05)
                                .accentColor(AnalyticsPalette.accent)
                        }
                        .font(AnalyticsTypography.callout)
                        .foregroundColor(AnalyticsPalette.textPrimary)
                    }

                    HomGramCard(title: "Список чатов и аватарки") {
                        VStack(alignment: .leading, spacing: 12.0) {
                            Picker("Форма аватарок", selection: self.$appearance.avatarShape) {
                                Text("Круг").tag("circle")
                                Text("Squircle").tag("squircle")
                                Text("Квадрат 8pt").tag("rounded8")
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .font(AnalyticsTypography.callout)
                            HomGramRowToggle(title: "Скрыть панель историй", value: self.$appearance.hideStories)
                            HomGramRowToggle(title: "Скрыть кнопку подарков", value: self.$appearance.hideGiftButton)
                        }
                    }

                    HomGramCard(title: "Шапка и навигация") {
                        VStack(alignment: .leading, spacing: AnalyticsSpacing.s) {
                            Text("Свой заголовок вместо «Чаты»")
                                .font(AnalyticsTypography.caption)
                                .foregroundColor(AnalyticsPalette.textSecondary)
                            TextField("Например, HomGram", text: self.$appearance.customChatListTitle)
                                .textFieldStyle(RoundedBorderTextFieldStyle())
                                .font(AnalyticsTypography.callout)
                                .accentColor(AnalyticsPalette.accent)
                        }
                    }

                    HomGramCard(title: "Акцент и стекло") {
                        VStack(alignment: .leading, spacing: 12.0) {
                            ColorPicker("Акцентный цвет интерфейса", selection: Binding(get: {
                                return Color(homgramHex: self.appearance.accentColorHex)
                            }, set: { color in
                                self.appearance.accentColorHex = color.homgramHex
                            }), supportsOpacity: false)
                            if #available(iOS 26.0, *) {
                                HomGramRowToggle(title: "Liquid Glass", subtitle: "Стеклянные элементы всего Telegram (iOS 26+)", value: self.$appearance.useGlassCards)
                            }
                        }
                    }

                    Button(action: {
                        self.appearance.reset()
                    }) {
                        Text("Сбросить настройки по умолчанию")
                            .font(AnalyticsTypography.headline)
                            .foregroundColor(AnalyticsPalette.destructive)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12.0)
                            .analyticsGlassSurface(cornerRadius: AnalyticsRadius.medium, interactive: true, fallbackFill: AnalyticsPalette.cardTop)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.horizontal, AnalyticsSpacing.m)
                .padding(.top, AnalyticsSpacing.s)
                .padding(.bottom, AnalyticsSpacing.xl)
            }
            .navigationBarHidden(true)
            .overlay(alignment: .top) {
                HStack {
                    AnalyticsGlassBackButton(action: {
                        self.close()
                    })
                    Spacer()
                    Button(action: {
                        self.close()
                    }) {
                        Text("Готово")
                            .font(AnalyticsTypography.headline)
                            .foregroundColor(AnalyticsPalette.accent)
                            .padding(.horizontal, AnalyticsSpacing.s)
                            .frame(height: 44.0)
                            .analyticsGlassSurface(in: Capsule(), interactive: true)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.horizontal, AnalyticsSpacing.m)
                .padding(.top, 48.0)
            }
        }
    }

    private var livePreview: some View {
        VStack(alignment: .leading, spacing: 12.0) {
            Text("Живой предпросмотр")
                .font(AnalyticsTypography.captionMedium)
                .foregroundColor(AnalyticsPalette.textSecondary)
            HStack(spacing: 12.0) {
                self.previewAvatar(letters: "A", color: AnalyticsPalette.accent)
                VStack(alignment: .leading, spacing: AnalyticsSpacing.s) {
                    self.previewBubble(text: "Привет! Как тебе HomGram?", outgoing: false)
                    self.previewBubble(text: "Это живой предпросмотр настроек", outgoing: true)
                }
                Spacer(minLength: 0.0)
            }
            .padding(12.0)
            .background(RoundedRectangle(cornerRadius: AnalyticsRadius.medium, style: .continuous).fill(AnalyticsPalette.backgroundTop.opacity(0.70)))
        }
        .padding(AnalyticsSpacing.m)
        .analyticsGlassSurface(cornerRadius: AnalyticsRadius.large, fallbackFill: AnalyticsPalette.cardTop, fallbackShadow: true)
    }

    private func previewAvatar(letters: String, color: Color) -> some View {
        let shape: HomGramAnyShape
        switch self.appearance.avatarShape {
        case "squircle":
            shape = HomGramAnyShape(RoundedRectangle(cornerRadius: 10.0, style: .continuous))
        case "rounded8":
            shape = HomGramAnyShape(RoundedRectangle(cornerRadius: 8.0, style: .continuous))
        default:
            shape = HomGramAnyShape(Circle())
        }
        return ZStack {
            color
            Text(letters)
                .font(AnalyticsTypography.headline)
                .foregroundColor(AnalyticsPalette.onAccent)
        }
        .frame(width: 44.0, height: 44.0)
        .clipShape(shape)
    }

    private func previewBubble(text: String, outgoing: Bool) -> some View {
        Text(text)
            .font(AnalyticsTypography.callout)
            .foregroundColor(outgoing ? AnalyticsPalette.onAccent : AnalyticsPalette.textPrimary)
            .padding(.horizontal, 12.0)
            .padding(.vertical, AnalyticsSpacing.s)
            .background(
                RoundedRectangle(cornerRadius: CGFloat(self.appearance.bubbleRadius), style: .continuous)
                    .fill(outgoing ? (self.appearance.customBubbleColorEnabled ? self.bubbleColor.opacity(self.appearance.bubbleOpacity) : AnalyticsPalette.accent.opacity(self.appearance.bubbleOpacity)) : (self.appearance.customIncomingBubbleColorEnabled ? self.incomingBubbleColor.opacity(self.appearance.incomingBubbleOpacity) : AnalyticsPalette.cardTop.opacity(self.appearance.incomingBubbleOpacity)))
            )
            .frame(maxWidth: 220.0, alignment: outgoing ? .trailing : .leading)
    }
}

final class HomGramCustomizationBox {
    weak var controller: ViewController?
}

final class HomGramCustomizationViewController: AnalyticsHostingViewController<HomGramCustomizationView> {
    private let box: HomGramCustomizationBox

    init(context: AccountContext) {
        let box = HomGramCustomizationBox()
        self.box = box
        super.init(rootView: HomGramCustomizationView(onClose: {
            box.controller?.navigationController?.popViewController(animated: true)
        }))
        box.controller = self
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

public func homgramCustomizationController(context: AccountContext) -> ViewController {
    return HomGramCustomizationViewController(context: context)
}

final class HomGramSettingsBox {
    weak var controller: ViewController?
}

final class HomGramSettingsViewController: AnalyticsHostingViewController<HomGramSettingsView> {
    private let box: HomGramSettingsBox
    private let context: AccountContext

    init(context: AccountContext) {
        let box = HomGramSettingsBox()
        self.box = box
        self.context = context
        super.init(rootView: HomGramSettingsView(context: context, onClose: {
            box.controller?.navigationController?.popViewController(animated: true)
        }))
        box.controller = self
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        HomGramBuiltinProxy.applyIfNeeded(context: self.context)
    }
}

public func homgramSettingsController(context: AccountContext) -> ViewController {
    return HomGramSettingsViewController(context: context)
}

private extension Color {
    init(homgramHex: String) {
        let hex = homgramHex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var value: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&value)
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }

    var homgramHex: String {
        let color = UIColor(self)
        var red: CGFloat = 0.0
        var green: CGFloat = 0.0
        var blue: CGFloat = 0.0
        var alpha: CGFloat = 0.0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else {
            return "#3390EC"
        }
        return String(format: "#%02X%02X%02X", Int(red * 255.0), Int(green * 255.0), Int(blue * 255.0))
    }
}

private struct HomGramAnyShape: Shape {
    private let path: (CGRect) -> Path

    init<S: Shape>(_ shape: S) {
        self.path = { rect in
            return shape.path(in: rect)
        }
    }

    func path(in rect: CGRect) -> Path {
        return self.path(rect)
    }
}
