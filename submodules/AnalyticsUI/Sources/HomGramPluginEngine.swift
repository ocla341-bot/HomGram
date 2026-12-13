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

public final class HomGramPluginEngine: ObservableObject {
    public static let shared = HomGramPluginEngine()

    public static let didChangeNotification = Notification.Name("HomGramPluginsDidChange")

    @Published public private(set) var plugins: [HomGramPlugin] = []

    public var sendMessageHandler: ((String) -> Void)?
    public var toastHandler: ((String) -> Void)?

    private var contexts: [String: JSContext] = [:]
    private var commandHandlers: [String: [String: JSValue]] = [:]
    private var outgoingHandlers: [String: [JSValue]] = [:]
    private var sentThisCommand = 0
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

        let send: @convention(block) (String, Double) -> Void = { [weak self] text, delay in
            self?.sendMessage(text: text, delayMs: delay)
        }
        api.setObject(send, forKeyedSubscript: "sendMessage" as NSString)

        let toast: @convention(block) (String) -> Void = { [weak self] text in
            DispatchQueue.main.async {
                self?.toastHandler?(text)
            }
        }
        api.setObject(toast, forKeyedSubscript: "toast" as NSString)

        let storage = JSValue(newObjectIn: context)!
        let get: @convention(block) (String) -> String? = { key in
            return UserDefaults.standard.string(forKey: "homgram_plugin_\(pluginId)_\(key)")
        }
        let set: @convention(block) (String, String?) -> Void = { key, value in
            let storageKey = "homgram_plugin_\(pluginId)_\(key)"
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
        let fileName = url.lastPathComponent
        let destination = self.directoryUrl.appendingPathComponent(fileName)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        self.reload()
    }

    public func deletePlugin(pluginId: String) {
        guard let plugin = self.plugins.first(where: { $0.id == pluginId }) else {
            return
        }
        try? FileManager.default.removeItem(at: self.directoryUrl.appendingPathComponent(plugin.fileName))
        self.plugins.removeAll(where: { $0.id == pluginId })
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
                self.sentThisCommand = 0
                guard let jsContext = self.contexts[plugin.id] else { continue }
                let contextObject = JSValue(newObjectIn: jsContext)!
                contextObject.setObject(command, forKeyedSubscript: "command" as NSString)
                contextObject.setObject(arguments, forKeyedSubscript: "arguments" as NSString)
                handler.call(withArguments: [arguments, contextObject])
                return true
            }
        }
        return false
    }

    public func processOutgoingText(_ text: String) -> String {
        var result = text
        for plugin in self.plugins where plugin.isEnabled {
            for handler in self.outgoingHandlers[plugin.id] ?? [] {
                if let value = handler.call(withArguments: [result]), value.isString, let updated = value.toString() {
                    result = updated
                }
            }
        }
        return result
    }

    public func sendMessage(text: String, delayMs: Double) {
        guard self.sentThisCommand < 10 else {
            return
        }
        self.sentThisCommand += 1
        let delay = max(0.4, delayMs / 1000.0)
        let now = Date()
        let earliest = max(now.addingTimeInterval(delay), self.lastSentAt.addingTimeInterval(0.4))
        self.lastSentAt = earliest
        DispatchQueue.main.asyncAfter(deadline: .now() + earliest.timeIntervalSinceNow) { [weak self] in
            self?.sendMessageHandler?(text)
        }
    }
}
