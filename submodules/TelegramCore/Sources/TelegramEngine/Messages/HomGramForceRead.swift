import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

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

        let readHistory: Signal<Api.Bool, MTRpcError>
        switch inputPeer {
        case let .inputPeerChannel(channelData):
            readHistory = account.network.request(Api.functions.channels.readHistory(
                channel: Api.InputChannel.inputChannel(.init(channelId: channelData.channelId, accessHash: channelData.accessHash)),
                maxId: Int32.max - 1
            ))
        default:
            readHistory = account.network.request(Api.functions.messages.readHistory(
                peer: inputPeer,
                maxId: Int32.max - 1
            ))
            |> map { _ -> Api.Bool in
                return .boolTrue
            }
        }
        signals.append(readHistory
        |> map { _ in Void() }
        |> `catch` { _ -> Signal<Void, NoError> in
            return .complete()
        })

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
