import Foundation
import Postbox
import TelegramCore
import SwiftSignalKit

extension ChatControllerImpl {
    /// Marks one-time media as consumed on the server while keeping it locally forever.
    func homGramPrepareViewOnce(_ message: Message) {
        let isViewOnce = message.attributes.contains { attribute in
            if let timer = attribute as? AutoremoveTimeoutMessageAttribute {
                return timer.timeout == viewOnceTimeout
            }
            if let timer = attribute as? AutoclearTimeoutMessageAttribute {
                return timer.timeout == viewOnceTimeout
            }
            return false
        }
        guard isViewOnce else {
            return
        }
        let key = "\(message.id.peerId.toInt64()):\(message.id.id)"
        var keys = Set(UserDefaults.standard.stringArray(forKey: "homgram_view_once_kept") ?? [])
        keys.insert(key)
        UserDefaults.standard.set(Array(keys), forKey: "homgram_view_once_kept")
        let _ = self.context.engine.messages.markMessageContentAsConsumedInteractively(messageId: message.id).startStandalone()
    }
}
