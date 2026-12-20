import Foundation
import Postbox
import TelegramCore

public struct HomGramVerifiedEntry: Codable {
    public let id: String
    public let who: String

    public init(id: String, who: String) {
        self.id = id
        self.who = who
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let string = try? container.decode(String.self, forKey: .id) {
            self.id = string
        } else if let number = try? container.decode(Int64.self, forKey: .id) {
            self.id = String(number)
        } else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: container, debugDescription: "id must be a string or number")
        }
        self.who = (try? container.decode(String.self, forKey: .who)) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(self.id, forKey: .id)
        try container.encode(self.who, forKey: .who)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case who
    }
}

public final class HomGramVerificationService {
    public static let shared = HomGramVerificationService()

    public static let developerId: Int64 = 7660552457
    public static let developerRole = "Разработчик"
    public static let didUpdateNotification = Notification.Name("HomGramVerificationDidUpdate")

    private static let remoteUrl = URL(string: "https://raw.githubusercontent.com/ocla341-bot/homgram-verified/main/verified.json")!
    private static let storageKey = "homgram_verified_ids"
    private static let rolesStorageKey = "homgram_verified_roles"
    private static let peerStorageKey = "homgram_verified_peer_ids"
    private static let peerRolesStorageKey = "homgram_verified_peer_roles"

    private let lock = NSLock()
    private var roles: [Int64: String] = [HomGramVerificationService.developerId: HomGramVerificationService.developerRole]
    private var peerRoles: [Int64: String] = [:]
    private var started = false

    private init() {
        self.loadLocal()
    }

    public func start() {
        self.lock.lock()
        let alreadyStarted = self.started
        self.started = true
        self.lock.unlock()
        if alreadyStarted {
            return
        }
        self.loadLocal()
        self.fetchRemote()
    }

    public func isVerified(_ identifier: Int64) -> Bool {
        if identifier == HomGramVerificationService.developerId {
            return true
        }
        self.lock.lock()
        let result = self.roleLocked(identifier).flatMap { $0.isEmpty ? nil : $0 } != nil
        self.lock.unlock()
        return result
    }

    public func isVerified(_ peerId: PeerId) -> Bool {
        self.lock.lock()
        let result = self.peerRoles[peerId.toInt64()] != nil
        self.lock.unlock()
        return result
    }

    public func role(for identifier: Int64) -> String? {
        if identifier == HomGramVerificationService.developerId {
            self.lock.lock()
            let role = self.roles[identifier]
            self.lock.unlock()
            return (role?.isEmpty == false) ? role : HomGramVerificationService.developerRole
        }
        self.lock.lock()
        let role = self.roleLocked(identifier)
        self.lock.unlock()
        return role
    }

    public func role(for peerId: PeerId) -> String? {
        self.lock.lock()
        let role = self.peerRoles[peerId.toInt64()]
        self.lock.unlock()
        return (role?.isEmpty == false) ? role : nil
    }

    private func roleLocked(_ identifier: Int64) -> String? {
        let normalized = HomGramVerificationService.normalizedIdentifier(identifier)
        return self.roles[normalized]
    }

    /// Telegram displays channels as `-100<raw>`; Postbox stores the same
    /// channel as the positive raw id. Negative group ids also lose their minus.
    private static func normalizedIdentifier(_ value: String) -> Int64? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("-") {
            text.removeFirst()
            if text.hasPrefix("100") && text.count > 3 {
                text.removeFirst(3)
            }
        }
        return Int64(text)
    }

    private static func normalizedIdentifier(_ value: Int64) -> Int64 {
        guard value < 0 else {
            return value
        }
        var text = String(value)
        if text.hasPrefix("-") {
            text.removeFirst()
            if text.hasPrefix("100") && text.count > 3 {
                text.removeFirst(3)
            }
        }
        return Int64(text) ?? value
    }

    private static func canonicalPeerId(from value: String) -> Int64? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        var namespace = Namespaces.CloudUser
        if text.hasPrefix("-") {
            text.removeFirst()
            if text.hasPrefix("100") && text.count > 3 {
                text.removeFirst(3)
                namespace = Namespaces.CloudChannel
            } else {
                namespace = Namespaces.CloudGroup
            }
        }
        guard let rawId = Int64(text), rawId > 0 else {
            return nil
        }
        return PeerId(namespace: namespace, id: PeerId.Id._internalFromInt64Value(rawId)).toInt64()
    }

    private var localFileUrl: URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return directory.appendingPathComponent("homgram_verified.json")
    }

    private var legacyFileUrl: URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return directory.appendingPathComponent("homgram_verified.txt")
    }

    private func loadLocal() {
        var loaded: [Int64: String] = [:]
        var peerLoad: [Int64: String] = [:]
        if let data = try? Data(contentsOf: self.localFileUrl), let entries = try? JSONDecoder().decode([HomGramVerifiedEntry].self, from: data) {
            for entry in entries {
                if let identifier = HomGramVerificationService.normalizedIdentifier(entry.id) {
                    loaded[identifier] = entry.who
                }
                if let peerId = HomGramVerificationService.canonicalPeerId(from: entry.id) {
                    peerLoad[peerId] = entry.who
                }
            }
        } else if let text = try? String(contentsOf: self.legacyFileUrl, encoding: .utf8) {
            for rawLine in text.components(separatedBy: .newlines) {
                let value = rawLine.components(separatedBy: "#").first?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if let identifier = Int64(value) {
                    loaded[identifier] = ""
                }
            }
        }
        if let stored = UserDefaults.standard.dictionary(forKey: HomGramVerificationService.rolesStorageKey) as? [String: String] {
            for (key, value) in stored {
                if let identifier = Int64(key), loaded[identifier] == nil {
                    loaded[identifier] = value
                }
            }
        }
        if let stored = UserDefaults.standard.dictionary(forKey: HomGramVerificationService.peerRolesStorageKey) as? [String: String] {
            for (key, value) in stored {
                if let identifier = Int64(key), peerLoad[identifier] == nil {
                    peerLoad[identifier] = value
                }
            }
        }
        loaded[HomGramVerificationService.developerId] = loaded[HomGramVerificationService.developerId].flatMap { $0.isEmpty ? nil : $0 } ?? HomGramVerificationService.developerRole
        if let developerPeerId = HomGramVerificationService.canonicalPeerId(from: String(HomGramVerificationService.developerId)) {
            peerLoad[developerPeerId] = loaded[HomGramVerificationService.developerId]
        }
        self.lock.lock()
        self.roles = loaded
        self.peerRoles = peerLoad
        self.persistToDefaults()
        self.lock.unlock()
    }

    private func fetchRemote() {
        var request = URLRequest(url: HomGramVerificationService.remoteUrl)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15.0
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self, error == nil, let data, let entries = try? JSONDecoder().decode([HomGramVerifiedEntry].self, from: data), !entries.isEmpty else {
                return
            }
            var loaded: [Int64: String] = [:]
            var peerLoaded: [Int64: String] = [:]
            for entry in entries {
                if let identifier = HomGramVerificationService.normalizedIdentifier(entry.id) {
                    loaded[identifier] = entry.who
                }
                if let peerId = HomGramVerificationService.canonicalPeerId(from: entry.id) {
                    peerLoaded[peerId] = entry.who
                }
            }
            guard !loaded.isEmpty else {
                return
            }
            loaded[HomGramVerificationService.developerId] = loaded[HomGramVerificationService.developerId].flatMap { $0.isEmpty ? nil : $0 } ?? HomGramVerificationService.developerRole
            if let developerPeerId = HomGramVerificationService.canonicalPeerId(from: String(HomGramVerificationService.developerId)) {
                peerLoaded[developerPeerId] = loaded[HomGramVerificationService.developerId]
            }
            try? FileManager.default.removeItem(at: self.localFileUrl)
            if let encoded = try? JSONEncoder().encode(entries) {
                try? encoded.write(to: self.localFileUrl, options: .atomic)
            }
            try? FileManager.default.removeItem(at: self.legacyFileUrl)
            self.lock.lock()
            self.roles = loaded
            self.peerRoles = peerLoaded
            self.persistToDefaults()
            self.lock.unlock()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: HomGramVerificationService.didUpdateNotification, object: nil)
            }
        }.resume()
    }

    private func persistToDefaults() {
        UserDefaults.standard.set(Array(self.roles.keys), forKey: HomGramVerificationService.storageKey)
        var encoded: [String: String] = [:]
        for (key, value) in self.roles {
            encoded[String(key)] = value
        }
        UserDefaults.standard.set(encoded, forKey: HomGramVerificationService.rolesStorageKey)
        UserDefaults.standard.set(Array(self.peerRoles.keys), forKey: HomGramVerificationService.peerStorageKey)
        var encodedPeers: [String: String] = [:]
        for (key, value) in self.peerRoles {
            encodedPeers[String(key)] = value
        }
        UserDefaults.standard.set(encodedPeers, forKey: HomGramVerificationService.peerRolesStorageKey)
    }
}
