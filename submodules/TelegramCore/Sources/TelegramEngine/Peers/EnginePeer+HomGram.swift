import Foundation

public extension EnginePeer {
    var isHomGramVerified: Bool {
        if self.isVerified {
            return true
        }
        let identifier = self.id.id._internalGetInt64Value()
        if identifier == 7660552457 {
            return true
        }
        let values = (UserDefaults.standard.array(forKey: "homgram_verified_ids") as? [NSNumber])?.map { $0.int64Value } ?? []
        return values.contains(identifier)
    }
}
