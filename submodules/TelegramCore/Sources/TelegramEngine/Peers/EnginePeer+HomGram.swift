import Foundation
import Postbox

public func homGramCanonicalPeerId(from value: String) -> Int64? {
    var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
    var namespace = Namespaces.Peer.CloudUser
    if text.hasPrefix("-") {
        text.removeFirst()
        if text.hasPrefix("100") && text.count > 3 {
            text.removeFirst(3)
            namespace = Namespaces.Peer.CloudChannel
        } else {
            namespace = Namespaces.Peer.CloudGroup
        }
    }
    guard let rawId = Int64(text), rawId > 0 else {
        return nil
    }
    return PeerId(namespace: namespace, id: PeerId.Id._internalFromInt64Value(rawId)).toInt64()
}

private func homGramVerifiedPeerId(_ peerId: PeerId) -> Bool {
    if peerId.namespace == Namespaces.Peer.CloudUser && peerId.id._internalGetInt64Value() == 7660552457 {
        return true
    }
    let values = (UserDefaults.standard.array(forKey: "homgram_verified_peer_ids") as? [NSNumber])?.map { $0.int64Value } ?? []
    return values.contains(peerId.toInt64())
}

public extension EngineRawPeer {
    var isHomGramVerified: Bool {
        return homGramVerifiedPeerId(self.id)
    }
}

public extension EnginePeer {
    var isHomGramVerified: Bool {
        if self.isVerified {
            return true
        }
        return homGramVerifiedPeerId(self.id)
    }
}
