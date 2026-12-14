import Foundation

private func homGramNormalizedIdentifier(_ identifier: Int64) -> Int64 {
    guard identifier < 0 else {
        return identifier
    }
    var text = String(identifier)
    if text.hasPrefix("-") {
        text.removeFirst()
        if text.hasPrefix("100") && text.count > 3 {
            text.removeFirst(3)
        }
    }
    return Int64(text) ?? identifier
}

private func homGramVerifiedIdentifier(_ identifier: Int64) -> Bool {
    let normalized: Int64
    if identifier == 7660552457 {
        normalized = identifier
    } else {
        normalized = homGramNormalizedIdentifier(identifier)
    }
    if normalized == 7660552457 {
        return true
    }
    let values = (UserDefaults.standard.array(forKey: "homgram_verified_ids") as? [NSNumber])?.map { homGramNormalizedIdentifier($0.int64Value) } ?? []
    return values.contains(normalized)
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
