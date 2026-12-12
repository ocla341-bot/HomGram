import Foundation

private let homGramTrackingParameters: Set<String> = ["igshid", "si", "fbclid", "yclid"]

func homgramCleanTrackingLinks(_ text: String) -> String {
    guard text.contains("http://") || text.contains("https://") else {
        return text
    }
    guard let expression = try? NSRegularExpression(pattern: "https?://[^\\s]+", options: []) else {
        return text
    }
    let matches = expression.matches(in: text, options: [], range: NSRange(text.startIndex..., in: text))
    var result = text
    for match in matches.reversed() {
        guard let range = Range(match.range, in: result) else {
            continue
        }
        let raw = String(result[range])
        guard var components = URLComponents(string: raw) else {
            continue
        }
        guard let items = components.queryItems, !items.isEmpty else {
            continue
        }
        components.queryItems = items.filter { item in
            let name = item.name.lowercased()
            if name.hasPrefix("utm_") {
                return false
            }
            return !homGramTrackingParameters.contains(name)
        }
        if let cleaned = components.url?.absoluteString {
            result.replaceSubrange(range, with: cleaned)
        }
    }
    return result
}
