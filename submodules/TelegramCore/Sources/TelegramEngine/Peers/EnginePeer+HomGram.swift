import Foundation
import Postbox

private func homGramVerifiedPeerId(_ peerId: PeerId) -> Bool {
    if peerId.namespace == Namespaces.CloudUser && peerId.id._internalGetInt64Value() == 7660552457 {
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
