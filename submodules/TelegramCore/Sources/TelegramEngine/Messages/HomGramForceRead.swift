import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

private let homGramAutoReadPeersKey = "homgram_auto_read_peers"

private func homGramAutoReadDeadlines() -> [String: Double] {
    guard let stored = UserDefaults.standard.dictionary(forKey: homGramAutoReadPeersKey) else {
        return [:]
    }
    var result: [String: Double] = [:]
    for (key, value) in stored {
        if let number = value as? NSNumber {
            result[key] = number.doubleValue
        }
    }
    return result
}

public func homGramAllowAutoRead(for peerId: PeerId, lifetime: TimeInterval = 15.0) {
    let now = Date().timeIntervalSince1970
    var deadlines = homGramAutoReadDeadlines().filter { $0.value > now }
    deadlines[String(peerId.toInt64())] = now + max(1.0, lifetime)
    UserDefaults.standard.set(deadlines, forKey: homGramAutoReadPeersKey)
    UserDefaults.standard.removeObject(forKey: "homgram_auto_read_peer")
}

public func homGramIsAutoReadAllowed(for peerId: PeerId) -> Bool {
    guard let deadline = homGramAutoReadDeadlines()[String(peerId.toInt64())] else {
        return false
    }
    return deadline > Date().timeIntervalSince1970
}

/// Force-reads a whole chat: the local read index goes to its newest message and the
/// server is asked directly, ignoring the ghost-mode blockers.
public func homGramForceReadChat(account: Account, peerId: PeerId) -> Signal<Void, NoError> {
    return account.postbox.transaction { transaction -> (Peer, MessageIndex?)? in
        guard let peer = transaction.getPeer(peerId) else {
            return nil
        }
        let latestIndex = transaction.getMessages(
            peerId: peerId,
            namespace: Namespaces.Message.Cloud,
            from: MessageIndex.upperBound(peerId: peerId, namespace: Namespaces.Message.Cloud),
            includeFrom: false,
            to: MessageIndex.lowerBound(peerId: peerId, namespace: Namespaces.Message.Cloud),
            limit: 1
        ).first?.index
        if let latestIndex {
            _internal_applyMaxReadIndexInteractively(transaction: transaction, stateManager: account.stateManager, index: latestIndex)
        }
        return (peer, latestIndex)
    }
    |> mapToSignal { result -> Signal<Void, NoError> in
        guard let (peer, _) = result, let inputPeer = apiInputPeer(peer) else {
            return .complete()
        }

        var signals: [Signal<Void, NoError>] = []

        let readHistorySignal: Signal<Void, NoError>
        switch inputPeer {
        case let .inputPeerChannel(channelData):
            readHistorySignal = account.network.request(Api.functions.channels.readHistory(
                channel: Api.InputChannel.inputChannel(.init(channelId: channelData.channelId, accessHash: channelData.accessHash)),
                maxId: Int32.max - 1
            ))
            |> map { _ in Void() }
            |> `catch` { _ -> Signal<Void, NoError> in
                return .complete()
            }
        default:
            readHistorySignal = account.network.request(Api.functions.messages.readHistory(
                peer: inputPeer,
                maxId: Int32.max - 1
            ))
            |> map { _ -> Api.Bool in
                return .boolTrue
            }
            |> map { _ in Void() }
            |> `catch` { _ -> Signal<Void, NoError> in
                return .complete()
            }
        }
        signals.append(readHistorySignal)

        signals.append(account.network.request(Api.functions.messages.readMentions(flags: 0, peer: inputPeer, topMsgId: nil))
        |> map { _ in Void() }
        |> `catch` { _ -> Signal<Void, NoError> in
            return .complete()
        })

        signals.append(account.network.request(Api.functions.messages.readReactions(flags: 0, peer: inputPeer, topMsgId: nil, savedPeerId: nil))
        |> map { _ in Void() }
        |> `catch` { _ -> Signal<Void, NoError> in
            return .complete()
        })

        signals.append(account.network.request(Api.functions.messages.readPollVotes(flags: 0, peer: inputPeer, topMsgId: nil))
        |> map { _ in Void() }
        |> `catch` { _ -> Signal<Void, NoError> in
            return .complete()
        })

        return combineLatest(signals)
        |> map { _ in Void() }
    }
}
