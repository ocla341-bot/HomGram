import Foundation

private func homGramVerifiedIdentifier(_ identifier: Int64) -> Bool {
    if identifier == 7660552457 {
        return true
    }
    let values = (UserDefaults.standard.array(forKey: "homgram_verified_ids") as? [NSNumber])?.map { $0.int64Value } ?? []
    return values.contains(identifier)
}

public extension EngineRawPeer {
    var isHomGramVerified: Bool {
        return homGramVerifiedIdentifier(self.id.id._internalGetInt64Value())
    }
}

public extension EnginePeer {
    var isHomGramVerified: Bool {
        if self.isVerified {
            return true
        }
        return homGramVerifiedIdentifier(self.id.id._internalGetInt64Value())
    }
}
