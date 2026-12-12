import Foundation

public final class HomGramVerificationService {
    public static let shared = HomGramVerificationService()

    public static let developerId: Int64 = 7660552457
    public static let didUpdateNotification = Notification.Name("HomGramVerificationDidUpdate")

    private static let remoteUrl = URL(string: "https://raw.githubusercontent.com/ocla341-bot/homgram-verified/main/verified.txt")!
    private static let storageKey = "homgram_verified_ids"

    private let lock = NSLock()
    private var identifiers: Set<Int64> = [HomGramVerificationService.developerId]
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
        let result = self.identifiers.contains(identifier)
        self.lock.unlock()
        return result
    }

    private var localFileUrl: URL {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return directory.appendingPathComponent("homgram_verified.txt")
    }

    private func loadLocal() {
        var loaded: Set<Int64> = []
        if let text = try? String(contentsOf: self.localFileUrl, encoding: .utf8) {
            loaded = HomGramVerificationService.parse(text)
        }
        self.lock.lock()
        self.identifiers = loaded
        self.identifiers.insert(HomGramVerificationService.developerId)
        self.persistToDefaults()
        self.lock.unlock()
    }

    private func fetchRemote() {
        var request = URLRequest(url: HomGramVerificationService.remoteUrl)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15.0
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            guard let self, error == nil, let data, let text = String(data: data, encoding: .utf8) else {
                return
            }
            let parsed = HomGramVerificationService.parse(text)
            guard !parsed.isEmpty else {
                return
            }
            try? FileManager.default.removeItem(at: self.localFileUrl)
            try? text.write(to: self.localFileUrl, atomically: true, encoding: .utf8)
            self.lock.lock()
            self.identifiers = parsed
            self.identifiers.insert(HomGramVerificationService.developerId)
            self.persistToDefaults()
            self.lock.unlock()
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: HomGramVerificationService.didUpdateNotification, object: nil)
            }
        }.resume()
    }

    private func persistToDefaults() {
        UserDefaults.standard.set(Array(self.identifiers), forKey: HomGramVerificationService.storageKey)
    }

    private static func parse(_ text: String) -> Set<Int64> {
        var result: Set<Int64> = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.components(separatedBy: "#").first ?? ""
            let value = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if let identifier = Int64(value) {
                result.insert(identifier)
            }
        }
        return result
    }
}
