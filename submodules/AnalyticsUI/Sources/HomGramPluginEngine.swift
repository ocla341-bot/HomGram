import Foundation
import UIKit
import Combine
import JavaScriptCore

public struct HomGramPlugin: Codable, Identifiable, Equatable {
    public let id: String
    public var name: String
    public var version: String
    public var author: String
    public var description: String
    public var isEnabled: Bool
    public var fileName: String

    public init(id: String, name: String, version: String, author: String, description: String, isEnabled: Bool, fileName: String) {
        self.id = id
        self.name = name
        self.version = version
        self.author = author
        self.description = description
        self.isEnabled = isEnabled
        self.fileName = fileName
    }
}

public struct HomGramChatInfo {
    public var chatId: Int64
    public var title: String
    public var isGroup: Bool
    public var isChannel: Bool
    public var myUserId: Int64

    public init(chatId: Int64 = 0, title: String = "", isGroup: Bool = false, isChannel: Bool = false, myUserId: Int64 = 0) {
        self.chatId = chatId
        self.title = title
        self.isGroup = isGroup
        self.isChannel = isChannel
        self.myUserId = myUserId
    }
}

public struct HomGramOutgoingRequest {
    public var text: String
    public var chatId: Int64?
    public var replyToMessageId: Int32?
    public var parseMode: String?

    public init(text: String, chatId: Int64? = nil, replyToMessageId: Int32? = nil, parseMode: String? = nil) {
        self.text = text
        self.chatId = chatId
        self.replyToMessageId = replyToMessageId
        self.parseMode = parseMode
    }
}

public final class HomGramPluginEngine: ObservableObject {
    public static let shared = HomGramPluginEngine()

    public static let didChangeNotification = Notification.Name("HomGramPluginsDidChange")

    @Published public private(set) var plugins: [HomGramPlugin] = []

    public var sendMessageHandler: ((String) -> Void)?
    public var sendRequestHandler: ((HomGramOutgoingRequest) -> Void)?
    public var toastHandler: ((String) -> Void)?
    public var currentChatInfo = HomGramChatInfo()

    private var contexts: [String: JSContext] = [:]
    private var commandHandlers: [String: [String: JSValue]] = [:]
    private var outgoingHandlers: [String: [JSValue]] = [:]
    private var incomingHandlers: [String: [JSValue]] = [:]
    private var sentCounts: [String: Int] = [:]
    private var lastSentAt = Date.distantPast
    private let stateFileName = "homgram_plugins.json"

    private init() {
        self.ensureDirectory()
        self.reload()
    }

    public var directoryUrl: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return documents.appendingPathComponent("HomGramPlugins", isDirectory: true)
    }

    private var stateUrl: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return documents.appendingPathComponent(self.stateFileName)
    }

    private func ensureDirectory() {
        try? FileManager.default.createDirectory(at: self.directoryUrl, withIntermediateDirectories: true)
    }

    public func reload() {
        self.reload(disabledIds: [])
    }

    private func reload(disabledIds: Set<String>) {
        self.ensureDirectory()
        var saved: [String: HomGramPlugin] = [:]
        if let data = try? Data(contentsOf: self.stateUrl), let decoded = try? JSONDecoder().decode([HomGramPlugin].self, from: data) {
            for plugin in decoded {
                saved[plugin.id] = plugin
            }
        }
        let files = (try? FileManager.default.contentsOfDirectory(at: self.directoryUrl, includingPropertiesForKeys: nil)) ?? []
        var result: [HomGramPlugin] = []
        for file in files where ["hgplugin", "js"].contains(file.pathExtension.lowercased()) {
            let id = file.lastPathComponent
            var plugin = saved[id] ?? HomGramPlugin(id: id, name: file.deletingPathExtension().lastPathComponent, version: "1.0", author: "Unknown", description: "", isEnabled: true, fileName: id)
            if disabledIds.contains(id) {
                plugin.isEnabled = false
            }
            plugin.fileName = id
            result.append(plugin)
        }
        result.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        self.plugins = result
        self.saveState()
        self.loadContexts()
        NotificationCenter.default.post(name: HomGramPluginEngine.didChangeNotification, object: nil)
    }

    private func saveState() {
        if let data = try? JSONEncoder().encode(self.plugins) {
            try? data.write(to: self.stateUrl, options: .atomic)
        }
    }

    private func loadContexts() {
        self.contexts.removeAll()
        self.commandHandlers.removeAll()
        self.outgoingHandlers.removeAll()
        self.incomingHandlers.removeAll()
        for plugin in self.plugins where plugin.isEnabled {
            self.loadContext(plugin: plugin)
        }
    }

    private func loadContext(plugin: HomGramPlugin) {
        guard let context = JSContext() else {
            return
        }
        context.exceptionHandler = { _, exception in
            if let exception {
                NSLog("HomGramPlugin[\(plugin.name)] JS error: \(exception)")
            }
        }
        let api = JSValue(newObjectIn: context)!
        let pluginId = plugin.id

        let register: @convention(block) (JSValue?) -> Void = { [weak self] value in
            guard let self, let value else {
                return
            }
            let name = value.objectForKeyedSubscript("name")?.toString()
            let version = value.objectForKeyedSubscript("version")?.toString()
            let author = value.objectForKeyedSubscript("author")?.toString()
            let description = value.objectForKeyedSubscript("description")?.toString()
            DispatchQueue.main.async {
                if let index = self.plugins.firstIndex(where: { $0.id == pluginId }) {
                    if let name, !name.isEmpty { self.plugins[index].name = name }
                    if let version, !version.isEmpty { self.plugins[index].version = version }
                    if let author, !author.isEmpty { self.plugins[index].author = author }
                    if let description { self.plugins[index].description = description }
                    self.saveState()
                }
            }
        }
        api.setObject(register, forKeyedSubscript: "register" as NSString)

        let onCommand: @convention(block) (String, JSValue) -> Void = { [weak self] name, callback in
            guard let self else { return }
            var handlers = self.commandHandlers[pluginId] ?? [:]
            handlers[name.lowercased()] = callback
            self.commandHandlers[pluginId] = handlers
        }
        api.setObject(onCommand, forKeyedSubscript: "onCommand" as NSString)

        let onOutgoing: @convention(block) (JSValue) -> Void = { [weak self] callback in
            self?.outgoingHandlers[pluginId, default: []].append(callback)
        }
        api.setObject(onOutgoing, forKeyedSubscript: "onOutgoingMessage" as NSString)

        let onIncoming: @convention(block) (JSValue) -> Void = { [weak self] callback in
            self?.incomingHandlers[pluginId, default: []].append(callback)
        }
        api.setObject(onIncoming, forKeyedSubscript: "onIncomingMessage" as NSString)

        let send: @convention(block) (String, JSValue?) -> Void = { [weak self] text, options in
            var delayMs = 0.0
            var request = HomGramOutgoingRequest(text: text)
            if let options {
                if options.isNumber {
                    let value = options.toDouble()
                    if value.isFinite && value >= 0.0 { delayMs = min(value, 60000.0) }
                } else if options.isObject {
                    if let chatId = options.objectForKeyedSubscript("chatId"), chatId.isNumber {
                        if let value = Int64(exactly: chatId.toDouble()), value != 0 { request.chatId = value }
                    }
                    if let replyTo = options.objectForKeyedSubscript("replyToMessageId"), replyTo.isNumber {
                        if let value = Int32(exactly: replyTo.toDouble()), value > 0 { request.replyToMessageId = value }
                    }
                    if let parseMode = options.objectForKeyedSubscript("parseMode")?.toString() {
                        request.parseMode = parseMode
                    }
                    if let delay = options.objectForKeyedSubscript("delayMs"), delay.isNumber {
                        let value = delay.toDouble()
                        if value.isFinite && value >= 0.0 { delayMs = min(value, 60000.0) }
                    }
                }
            }
            self?.send(request: request, delayMs: delayMs, pluginId: pluginId)
        }
        api.setObject(send, forKeyedSubscript: "sendMessage" as NSString)

        let toast: @convention(block) (String) -> Void = { [weak self] text in
            DispatchQueue.main.async {
                self?.toastHandler?(text)
            }
        }
        api.setObject(toast, forKeyedSubscript: "toast" as NSString)

        let getChatInfo: @convention(block) () -> JSValue? = { [weak self, weak context] in
            guard let self, let context else {
                return nil
            }
            let value = JSValue(newObjectIn: context)
            value?.setObject(self.currentChatInfo.chatId, forKeyedSubscript: "chatId" as NSString)
            value?.setObject(self.currentChatInfo.title, forKeyedSubscript: "title" as NSString)
            value?.setObject(self.currentChatInfo.isGroup, forKeyedSubscript: "isGroup" as NSString)
            value?.setObject(self.currentChatInfo.isChannel, forKeyedSubscript: "isChannel" as NSString)
            value?.setObject(self.currentChatInfo.myUserId, forKeyedSubscript: "myUserId" as NSString)
            return value
        }
        api.setObject(getChatInfo, forKeyedSubscript: "getChatInfo" as NSString)

        let fetch: @convention(block) (String, JSValue?, JSValue) -> Void = { [weak self] urlString, options, callback in
            guard let self, let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                DispatchQueue.main.async {
                    let value = JSValue(newObjectIn: callback.context)
                    value?.setObject("Некорректный URL", forKeyedSubscript: "error" as NSString)
                    callback.call(withArguments: value.map { [$0] } ?? [])
                }
                return
            }
            var request = URLRequest(url: url)
            request.timeoutInterval = 20.0
            if let options, options.isObject {
                if let method = options.objectForKeyedSubscript("method")?.toString() {
                    request.httpMethod = method.uppercased()
                }
                if let body = options.objectForKeyedSubscript("body")?.toString() {
                    request.httpBody = body.data(using: .utf8)
                }
                if let headers = options.objectForKeyedSubscript("headers")?.toDictionary() as? [String: String] {
                    for (key, value) in headers {
                        request.setValue(value, forHTTPHeaderField: key)
                    }
                }
            }
            URLSession.shared.dataTask(with: request) { data, response, error in
                DispatchQueue.main.async {
                    guard let self, self.isPluginActive(pluginId) else {
                        return
                    }
                    let value = JSValue(newObjectIn: callback.context)
                    if let error {
                        value?.setObject(error.localizedDescription, forKeyedSubscript: "error" as NSString)
                    } else {
                        if let http = response as? HTTPURLResponse {
                            value?.setObject(http.statusCode, forKeyedSubscript: "status" as NSString)
                        }
                        if let data, let body = String(data: data, encoding: .utf8) {
                            value?.setObject(body, forKeyedSubscript: "body" as NSString)
                        }
                    }
                    callback.call(withArguments: value.map { [$0] } ?? [])
                }
            }.resume()
        }
        api.setObject(fetch, forKeyedSubscript: "fetch" as NSString)

        let storage = JSValue(newObjectIn: context)!
        let storagePrefix = "homgram_plugin_v2_\(pluginId.utf8.count)_\(pluginId)_"
        let get: @convention(block) (String) -> String? = { key in
            return UserDefaults.standard.string(forKey: storagePrefix + key)
        }
        let set: @convention(block) (String, String?) -> Void = { key, value in
            let storageKey = storagePrefix + key
            if let value {
                UserDefaults.standard.set(value, forKey: storageKey)
            } else {
                UserDefaults.standard.removeObject(forKey: storageKey)
            }
        }
        storage.setObject(get, forKeyedSubscript: "get" as NSString)
        storage.setObject(set, forKeyedSubscript: "set" as NSString)
        api.setObject(storage, forKeyedSubscript: "storage" as NSString)

        context.setObject(api, forKeyedSubscript: "homgram" as NSString)
        let scriptUrl = self.directoryUrl.appendingPathComponent(plugin.fileName)
        guard let script = try? String(contentsOf: scriptUrl, encoding: .utf8) else {
            return
        }
        context.evaluateScript(script)
        self.contexts[plugin.id] = context
    }

    public func setEnabled(pluginId: String, enabled: Bool) {
        guard let index = self.plugins.firstIndex(where: { $0.id == pluginId }) else {
            return
        }
        self.plugins[index].isEnabled = enabled
        if !enabled {
            self.sentCounts.removeValue(forKey: pluginId)
        }
        self.saveState()
        self.loadContexts()
        NotificationCenter.default.post(name: HomGramPluginEngine.didChangeNotification, object: nil)
    }

    public func importPlugin(from url: URL) throws {
        let ext = url.pathExtension.lowercased()
        guard ext == "hgplugin" || ext == "js" else {
            throw NSError(domain: "HomGramPluginEngine", code: 1, userInfo: [NSLocalizedDescriptionKey: "Поддерживаются только .hgplugin и .js"])
        }
        self.ensureDirectory()
        let originalName = url.lastPathComponent
        var fileName = originalName
        var destination = self.directoryUrl.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: destination.path) {
            let base = url.deletingPathExtension().lastPathComponent
            let suffix = Int(Date().timeIntervalSince1970)
            fileName = "\(base)_\(suffix).\(ext)"
            destination = self.directoryUrl.appendingPathComponent(fileName)
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        self.reload(disabledIds: [fileName])
    }

    public func deletePlugin(pluginId: String) {
        guard let plugin = self.plugins.first(where: { $0.id == pluginId }) else {
            return
        }
        try? FileManager.default.removeItem(at: self.directoryUrl.appendingPathComponent(plugin.fileName))
        let storagePrefix = "homgram_plugin_v2_\(pluginId.utf8.count)_\(pluginId)_"
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(storagePrefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
        self.plugins.removeAll(where: { $0.id == pluginId })
        self.sentCounts.removeValue(forKey: pluginId)
        self.saveState()
        self.loadContexts()
        NotificationCenter.default.post(name: HomGramPluginEngine.didChangeNotification, object: nil)
    }

    public func handleCommand(text: String) -> Bool {
        guard text.hasPrefix("/") else {
            return false
        }
        let body = String(text.dropFirst())
        let parts = body.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let command = parts.first.map(String.init)?.lowercased() else {
            return false
        }
        let arguments = parts.count > 1 ? String(parts[1]) : ""
        for plugin in self.plugins where plugin.isEnabled {
            if let handler = self.commandHandlers[plugin.id]?[command] {
                self.sentCounts[plugin.id] = 0
                guard let jsContext = self.contexts[plugin.id] else { continue }
                let contextObject = JSValue(newObjectIn: jsContext)!
                contextObject.setObject(command, forKeyedSubscript: "command" as NSString)
                contextObject.setObject(arguments, forKeyedSubscript: "arguments" as NSString)
                contextObject.setObject(self.currentChatInfo.chatId, forKeyedSubscript: "chatId" as NSString)
                contextObject.setObject(self.currentChatInfo.myUserId, forKeyedSubscript: "myUserId" as NSString)
                contextObject.setObject(0, forKeyedSubscript: "replyToMessageId" as NSString)
                handler.call(withArguments: [arguments, contextObject])
                return true
            }
        }
        return false
    }

    public func setCurrentChat(_ info: HomGramChatInfo) {
        self.currentChatInfo = info
    }

    public func processIncomingMessage(id: Int32, text: String, senderId: Int64, senderName: String, chatId: Int64, isOutgoing: Bool) {
        for plugin in self.plugins where plugin.isEnabled {
            self.sentCounts[plugin.id] = 0
            for handler in self.incomingHandlers[plugin.id] ?? [] {
                guard let jsContext = self.contexts[plugin.id] else { continue }
                let value = JSValue(newObjectIn: jsContext)
                value?.setObject(id, forKeyedSubscript: "id" as NSString)
                value?.setObject(text, forKeyedSubscript: "text" as NSString)
                value?.setObject(senderId, forKeyedSubscript: "senderId" as NSString)
                value?.setObject(senderName, forKeyedSubscript: "senderName" as NSString)
                value?.setObject(chatId, forKeyedSubscript: "chatId" as NSString)
                value?.setObject(isOutgoing, forKeyedSubscript: "isOutgoing" as NSString)
                _ = handler.call(withArguments: value.map { [$0] } ?? [])
            }
        }
    }

    public func processOutgoingText(_ text: String) -> String {
        var result = text
        for plugin in self.plugins where plugin.isEnabled {
            self.sentCounts[plugin.id] = 0
            for handler in self.outgoingHandlers[plugin.id] ?? [] {
                if let value = handler.call(withArguments: [result]), value.isString, let updated = value.toString() {
                    result = updated
                }
            }
        }
        return result
    }

    public func sendMessage(text: String, delayMs: Double) {
        self.send(request: HomGramOutgoingRequest(text: text), delayMs: delayMs)
    }

    public func send(request: HomGramOutgoingRequest, delayMs: Double) {
        self.send(request: request, delayMs: delayMs, pluginId: "__host__")
    }

    private func isPluginActive(_ pluginId: String) -> Bool {
        return self.plugins.contains(where: { $0.id == pluginId && $0.isEnabled })
    }

    private func send(request: HomGramOutgoingRequest, delayMs: Double, pluginId: String) {
        let sent = self.sentCounts[pluginId] ?? 0
        guard sent < 15 else {
            return
        }
        self.sentCounts[pluginId] = sent + 1
        let delay = max(0.4, delayMs / 1000.0)
        let now = Date()
        let earliest = max(now.addingTimeInterval(delay), self.lastSentAt.addingTimeInterval(0.4))
        self.lastSentAt = earliest
        DispatchQueue.main.asyncAfter(deadline: .now() + earliest.timeIntervalSinceNow) { [weak self] in
            guard let self, pluginId == "__host__" || self.isPluginActive(pluginId) else {
                return
            }
            if let handler = self.sendRequestHandler {
                handler(request)
            } else {
                self.sendMessageHandler?(request.text)
            }
        }
    }
}
