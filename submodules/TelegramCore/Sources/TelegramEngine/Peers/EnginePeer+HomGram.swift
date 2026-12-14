import Foundation

private func homGramVerifiedIdentifier(_ identifier: Int64, isChannel: Bool) -> Bool {
    if identifier == 7660552457 {
        return true
    }
    let values = (UserDefaults.standard.array(forKey: "homgram_verified_ids") as? [NSNumber])?.map { $0.int64Value } ?? []
    if values.contains(identifier) {
        return true
    }
    if isChannel {
        return values.contains(-1_000_000_000_000 - identifier)
    }
    return false
}

public extension EngineRawPeer {
    var isHomGramVerified: Bool {
        return homGramVerifiedIdentifier(self.id.id._internalGetInt64Value(), isChannel: self.id.namespace == Namespaces.Peer.CloudChannel)
    }
}

public extension EnginePeer {
    var isHomGramVerified: Bool {
        if self.isVerified {
            return true
        }
        return homGramVerifiedIdentifier(self.id.id._internalGetInt64Value(), isChannel: self.id.namespace == Namespaces.Peer.CloudChannel)
    }
}
