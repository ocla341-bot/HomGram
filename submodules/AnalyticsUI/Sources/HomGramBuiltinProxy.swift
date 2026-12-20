import Foundation
import TelegramCore
import AccountContext

/// Hidden built-in MTProto bridge. It is kept out of `servers`, so Telegram's
/// proxy list never shows or shares it; only `activeServer` points at it.
public enum HomGramBuiltinProxy {
    public static let host = "13.141.37.24"
    public static let port: Int32 = 8443
    public static let secretHex = "eee605c2a2a405c9cb83e3fd8823f5c6b379616e6465782e7275"

    public static var isEnabled: Bool {
        return UserDefaults.standard.bool(forKey: "homgram_builtin_proxy")
    }

    private static var server: ProxyServerSettings? {
        var secret = Data()
        var index = self.secretHex.startIndex
        while index < self.secretHex.endIndex {
            let next = self.secretHex.index(index, offsetBy: 2, limitedBy: self.secretHex.endIndex) ?? self.secretHex.endIndex
            if let byte = UInt8(self.secretHex[index..<next], radix: 16) {
                secret.append(byte)
            }
            index = next
        }
        guard !secret.isEmpty else {
            return nil
        }
        return ProxyServerSettings(host: self.host, port: self.port, connection: .mtp(secret: secret))
    }

    public static func applyIfNeeded(context: AccountContext) {
        guard self.isEnabled else {
            return
        }
        self.setEnabled(true, context: context)
    }

    public static func setEnabled(_ enabled: Bool, context: AccountContext) {
        UserDefaults.standard.set(enabled, forKey: "homgram_builtin_proxy")
        guard let server = self.server else {
            return
        }
        let _ = updateProxySettingsInteractively(accountManager: context.sharedContext.accountManager) { settings in
            var settings = settings
            if enabled {
                settings.activeServer = server
                settings.enabled = true
            } else if settings.activeServer?.host == self.host {
                settings.activeServer = nil
                settings.enabled = false
            }
            return settings
        }.start()
    }
}
