import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi

/// Loads a chat's cloud history into Postbox page by page. Only message metadata is stored:
/// media resources are never fetched, so photos and videos do not consume device storage.
public final class AnalyticsHistoryLoader {
    public static func load(account: Account, peerId: PeerId, limit: Int, progress: @escaping (Int) -> Void) -> Signal<Void, NoError> {
        func fetchPage(startId: Int32, loaded: Int) -> Signal<Void, NoError> {
            if loaded >= limit || startId <= 1 {
                return .complete()
            }
            let namespace = Namespaces.Message.Cloud
            let direction = MessageHistoryViewRelativeHoleDirection.range(
                start: MessageId(peerId: peerId, namespace: namespace, id: startId),
                end: MessageId(peerId: peerId, namespace: namespace, id: 1)
            )
            return fetchMessageHistoryHole(
                accountPeerId: account.peerId,
                source: .network(account.network),
                postbox: account.postbox,
                peerInput: .direct(peerId: peerId, threadId: nil),
                namespace: namespace,
                direction: direction,
                space: .everywhere,
                count: 100
            )
            |> mapToSignal { result -> Signal<Void, NoError> in
                guard let result, !result.ids.isEmpty else {
                    return .complete()
                }
                let newCount = loaded + result.ids.count
                progress(newCount)
                if newCount >= limit {
                    return .complete()
                }
                guard let oldestId = result.ids.map({ $0.id }).min(), oldestId > 1 else {
                    return .complete()
                }
                return fetchPage(startId: oldestId - 1, loaded: newCount)
            }
        }
        return fetchPage(startId: Int32.max - 1, loaded: 0)
    }
}
