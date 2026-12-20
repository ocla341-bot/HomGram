import Foundation
import UIKit
import Postbox
import TelegramCore
import AccountContext
import AvatarNode
import SwiftSignalKit

public struct AnalyticsChatRef {
    public let peerId: PeerId
    public let title: String
    public let username: String?
    public let phone: String?
    public let isBot: Bool
    public let isGroup: Bool
    public let isChannel: Bool
    public let isSavedMessages: Bool
    public let avatarRepresentation: TelegramMediaImageRepresentation?

    public init(peerId: PeerId, title: String, username: String?, phone: String?, isBot: Bool, isGroup: Bool, isChannel: Bool, isSavedMessages: Bool, avatarRepresentation: TelegramMediaImageRepresentation?) {
        self.peerId = peerId
        self.title = title
        self.username = username
        self.phone = phone
        self.isBot = isBot
        self.isGroup = isGroup
        self.isChannel = isChannel
        self.isSavedMessages = isSavedMessages
        self.avatarRepresentation = avatarRepresentation
    }

    public var id: Int64 {
        return self.peerId.toInt64()
    }

    public var subtitle: String {
        if self.isSavedMessages {
            return "Избранное"
        }
        if let username = self.username, !username.isEmpty {
            return "@" + username
        }
        if let phone = self.phone, !phone.isEmpty {
            return phone
        }
        if self.isBot {
            return "Бот"
        }
        if self.isChannel {
            return "Канал"
        }
        if self.isGroup {
            return "Группа"
        }
        return "Личный чат"
    }
}

extension AnalyticsChatRef: Equatable {
    public static func == (lhs: AnalyticsChatRef, rhs: AnalyticsChatRef) -> Bool {
        return lhs.peerId == rhs.peerId && lhs.title == rhs.title && lhs.username == rhs.username && lhs.phone == rhs.phone
    }
}

extension AnalyticsChatRef: Identifiable {
}

public struct AnalyticsAccountInfo {
    public let peerId: PeerId
    public let name: String
    public let username: String?
    public let phone: String?
    public let avatarRepresentation: TelegramMediaImageRepresentation?

    public init(peerId: PeerId, name: String, username: String?, phone: String?, avatarRepresentation: TelegramMediaImageRepresentation?) {
        self.peerId = peerId
        self.name = name
        self.username = username
        self.phone = phone
        self.avatarRepresentation = avatarRepresentation
    }
}

public enum AnalyticsData {
    public static func read<T>(context: AccountContext, timeout: TimeInterval = 60.0, _ block: @escaping (Transaction) -> T) -> T? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: T?
        let disposable = context.account.postbox.transaction { transaction -> Void in
            result = block(transaction)
            semaphore.signal()
        }.startStandalone(completed: {
            semaphore.signal()
        })
        _ = disposable
        _ = semaphore.wait(timeout: .now() + timeout)
        return result
    }

    public static func displayName(peer: Peer) -> String {
        if let user = peer as? TelegramUser {
            var components: [String] = []
            if let firstName = user.firstName, !firstName.isEmpty {
                components.append(firstName)
            }
            if let lastName = user.lastName, !lastName.isEmpty {
                components.append(lastName)
            }
            if !components.isEmpty {
                return components.joined(separator: " ")
            }
            if let username = user.username, !username.isEmpty {
                return "@" + username
            }
            if let phone = user.phone, !phone.isEmpty {
                return phone
            }
            return "Пользователь"
        }
        if let group = peer as? TelegramGroup {
            return group.title
        }
        if let channel = peer as? TelegramChannel {
            return channel.title
        }
        return "Чат"
    }

    private static func makeChatRef(peer: Peer, accountPeerId: PeerId) -> AnalyticsChatRef? {
        let isSavedMessages = peer.id == accountPeerId
        if let user = peer as? TelegramUser {
            return AnalyticsChatRef(
                peerId: user.id,
                title: isSavedMessages ? "Избранное" : AnalyticsData.displayName(peer: user),
                username: user.username,
                phone: user.phone,
                isBot: user.botInfo != nil,
                isGroup: false,
                isChannel: false,
                isSavedMessages: isSavedMessages,
                avatarRepresentation: user.photo.last
            )
        }
        if let group = peer as? TelegramGroup {
            return AnalyticsChatRef(peerId: group.id, title: group.title, username: nil, phone: nil, isBot: false, isGroup: true, isChannel: false, isSavedMessages: false, avatarRepresentation: group.photo.last)
        }
        if let channel = peer as? TelegramChannel {
            var isGroup = false
            if case .group = channel.info {
                isGroup = true
            }
            return AnalyticsChatRef(peerId: channel.id, title: channel.title, username: channel.username, phone: nil, isBot: false, isGroup: isGroup, isChannel: !isGroup, isSavedMessages: false, avatarRepresentation: channel.photo.last)
        }
        return nil
    }

    /// Loads the *private* chats with real humans, filtered exactly like the analytics list requires.
    public static func loadPrivateChats(context: AccountContext) -> [AnalyticsChatRef] {
        let accountPeerId = context.account.peerId
        let peers = AnalyticsData.read(context: context) { transaction -> [Peer] in
            var result: [Peer] = []
            for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                result.append(contentsOf: transaction.getChatListPeers(groupId: groupId, filterPredicate: nil, additionalFilter: nil))
            }
            return result
        } ?? []
        var result: [AnalyticsChatRef] = []
        for peer in peers {
            guard let user = peer as? TelegramUser else {
                continue
            }
            if user.botInfo != nil {
                continue
            }
            if user.id.id._internalGetInt64Value() == 777000 {
                continue
            }
            if user.id == accountPeerId {
                continue
            }
            if let ref = AnalyticsData.makeChatRef(peer: user, accountPeerId: accountPeerId) {
                result.append(ref)
            }
        }
        return result
    }

    /// All chats that may take part in a full account export.
    public static func loadAllChats(context: AccountContext, includePrivate: Bool, includeGroups: Bool, includeChannels: Bool, includeSavedMessages: Bool) -> [AnalyticsChatRef] {
        let accountPeerId = context.account.peerId
        let peers = AnalyticsData.read(context: context) { transaction -> [Peer] in
            var result: [Peer] = []
            for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
                result.append(contentsOf: transaction.getChatListPeers(groupId: groupId, filterPredicate: nil, additionalFilter: nil))
            }
            return result
        } ?? []
        var result: [AnalyticsChatRef] = []
        for peer in peers {
            guard let ref = AnalyticsData.makeChatRef(peer: peer, accountPeerId: accountPeerId) else {
                continue
            }
            if ref.isSavedMessages {
                if includeSavedMessages {
                    result.append(ref)
                }
                continue
            }
            if ref.isBot {
                continue
            }
            if ref.isChannel {
                if includeChannels {
                    result.append(ref)
                }
            } else if ref.isGroup {
                if includeGroups {
                    result.append(ref)
                }
            } else if includePrivate {
                result.append(ref)
            }
        }
        return result
    }

    public static func chatRef(context: AccountContext, peerId: PeerId) -> AnalyticsChatRef? {
        let accountPeerId = context.account.peerId
        let peer = AnalyticsData.read(context: context) { transaction -> Peer? in
            return transaction.getPeer(peerId)
        } ?? nil
        guard let peer else {
            return nil
        }
        return AnalyticsData.makeChatRef(peer: peer, accountPeerId: accountPeerId)
    }

    public static func loadAccountInfo(context: AccountContext) -> AnalyticsAccountInfo? {        let accountPeerId = context.account.peerId
        let peer = AnalyticsData.read(context: context) { transaction -> Peer? in
            return transaction.getPeer(accountPeerId)
        } ?? nil
        guard let user = peer as? TelegramUser else {
            return nil
        }
        return AnalyticsAccountInfo(peerId: user.id, name: AnalyticsData.displayName(peer: user), username: user.username, phone: user.phone, avatarRepresentation: user.photo.last)
    }

    public static func loadContacts(context: AccountContext) -> [(name: String, phone: String?)] {
        let contacts = AnalyticsData.read(context: context) { transaction -> [(String, String?)] in
            var result: [(String, String?)] = []
            for peerId in transaction.getContactPeerIds() {
                if let user = transaction.getPeer(peerId) as? TelegramUser {
                    result.append((AnalyticsData.displayName(peer: user), user.phone))
                }
            }
            return result
        } ?? []
        return contacts
    }

    public static func analyzeChat(context: AccountContext, peerId: PeerId, limit: Int, shouldCancel: @escaping () -> Bool, progress: @escaping (Int) -> Void) -> [AnalyticsMessage] {
        AnalyticsData.loadMessages(context: context, peerId: peerId, limit: limit, shouldCancel: shouldCancel, progress: progress)
    }

    /// Opens a tracked Postbox history view. This is what makes TelegramCore's
    /// `ManagedMessageHistoryHoles` fetch the missing older messages from the
    /// server in the background: as soon as the view reports a hole, the core
    /// fills it in batches.
    /// Fetches cloud history metadata only: media resources are not downloaded.
    public static func loadCloudHistory(context: AccountContext, peerId: PeerId, limit: Int, progress: @escaping (Int) -> Void, completion: @escaping () -> Void) -> Disposable {
        return AnalyticsHistoryLoader.load(account: context.account, peerId: peerId, limit: limit, progress: progress).startStandalone(next: { _ in
        }, completed: {
            completion()
        })
    }

    public static func preloadHistory(context: AccountContext, peerId: PeerId, count: Int, onUpdate: @escaping (Int, Bool) -> Void) -> Disposable {        let key = PostboxViewKey.HistoryView(
            peerId: peerId,
            threadId: nil,
            clipHoles: false,
            trackHoles: true,
            anchor: .upperBound,
            appendMessagesFromTheSameGroup: false,
            namespaces: .just(Set([Namespaces.Message.Cloud])),
            count: count
        )
        return context.account.postbox.combinedView(keys: [.historyView(key)]).startStandalone(next: { combined in
            guard let view = combined.views[.historyView(key)] as? MessageHistoryView else {
                return
            }
            onUpdate(view.entries.count, view.holeEarlier)
        })
    }

    public static func loadMessages(context: AccountContext, peerId: PeerId, limit: Int = Int.max, shouldCancel: (() -> Bool)? = nil, progress: ((Int) -> Void)? = nil) -> [AnalyticsMessage] {
        let accountPeerId = context.account.peerId
        let namespace = Namespaces.Message.Cloud
        var from = MessageIndex.upperBound(peerId: peerId, namespace: namespace)
        let to = MessageIndex.lowerBound(peerId: peerId, namespace: namespace)
        var result: [AnalyticsMessage] = []
        let batchSize = 100
        while result.count < limit {
            if let shouldCancel, shouldCancel() {
                break
            }
            let batch = AnalyticsData.read(context: context) { transaction -> [Message] in
                return transaction.getMessages(peerId: peerId, namespace: namespace, from: from, includeFrom: false, to: to, limit: batchSize)
            } ?? []
            if batch.isEmpty {
                break
            }
            for message in batch {
                if let converted = AnalyticsData.convert(message: message, accountPeerId: accountPeerId) {
                    result.append(converted)
                }
            }
            progress?(result.count)
            guard let oldest = batch.min(by: { $0.index < $1.index }) else {
                break
            }
            if oldest.index <= to {
                break
            }
            from = oldest.index
            if batch.count < batchSize {
                break
            }
        }
        result.sort { lhs, rhs in
            if lhs.timestamp == rhs.timestamp {
                return lhs.id < rhs.id
            }
            return lhs.timestamp < rhs.timestamp
        }
        return result
    }

    public static func loadRawMessages(context: AccountContext, peerId: PeerId, limit: Int = Int.max, shouldCancel: (() -> Bool)? = nil, progress: ((Int) -> Void)? = nil) -> [Message] {
        let namespace = Namespaces.Message.Cloud
        var from = MessageIndex.upperBound(peerId: peerId, namespace: namespace)
        let to = MessageIndex.lowerBound(peerId: peerId, namespace: namespace)
        var result: [Message] = []
        while result.count < limit {
            if let shouldCancel, shouldCancel() {
                break
            }
            let batch = AnalyticsData.read(context: context) { transaction -> [Message] in
                return transaction.getMessages(peerId: peerId, namespace: namespace, from: from, includeFrom: false, to: to, limit: 100)
            } ?? []
            if batch.isEmpty {
                break
            }
            result.append(contentsOf: batch)
            progress?(result.count)
            guard let oldest = batch.min(by: { $0.index < $1.index }) else {
                break
            }
            if oldest.index <= to {
                break
            }
            from = oldest.index
            if batch.count < 100 {
                break
            }
        }
        result.sort { lhs, rhs in
            if lhs.index == rhs.index {
                return lhs.id.id < rhs.id.id
            }
            return lhs.index < rhs.index
        }
        return result
    }

    public static func convert(message: Message, accountPeerId: PeerId) -> AnalyticsMessage? {
        let isOutgoing = !message.flags.contains(.Incoming)
        var forwardName: String?
        if let forwardInfo = message.forwardInfo {
            if let author = forwardInfo.author {
                forwardName = AnalyticsData.displayName(peer: author)
            } else if let source = forwardInfo.source {
                forwardName = AnalyticsData.displayName(peer: source)
            } else {
                forwardName = "Переслано"
            }
        }
        var replyToId: Int32?
        for attribute in message.attributes {
            if let reply = attribute as? ReplyMessageAttribute {
                replyToId = reply.messageId.id
                break
            }
        }
        return AnalyticsMessage(
            id: message.id.id,
            timestamp: message.timestamp,
            isOutgoing: isOutgoing,
            text: message.text,
            mediaKind: AnalyticsData.mediaKind(for: message.media),
            forwardName: forwardName,
            replyToId: replyToId,
            authorName: message.author.flatMap { AnalyticsData.displayName(peer: $0) }
        )
    }

    public static func mediaKind(for media: [Media]) -> AnalyticsMediaKind? {
        for item in media {
            if let file = item as? TelegramMediaFile {
                if file.isVoice {
                    return .voice
                }
                if file.isSticker {
                    return .sticker
                }
                if file.isInstantVideo {
                    return .roundVideo
                }
                if file.isVideo {
                    return .video
                }
                if file.mimeType.hasPrefix("image/") {
                    return .photo
                }
                return .file
            }
            if item is TelegramMediaImage {
                return .photo
            }
        }
        return nil
    }

    public static func avatarSignal(context: AccountContext, peerId: PeerId, representation: TelegramMediaImageRepresentation?, size: CGFloat) -> Signal<UIImage?, NoError>? {
        let peer = AnalyticsData.read(context: context) { transaction -> Peer? in
            return transaction.getPeer(peerId)
        } ?? nil
        guard let peer else {
            return nil
        }
        let reference = PeerReference(peer)
        guard let signal = peerAvatarImage(account: context.account, peerReference: reference, authorOfMessage: nil, representation: representation, displayDimensions: CGSize(width: size, height: size), synchronousLoad: false) else {
            return nil
        }
        return signal |> map { value -> UIImage? in
            return value?.0
        }
    }
}
