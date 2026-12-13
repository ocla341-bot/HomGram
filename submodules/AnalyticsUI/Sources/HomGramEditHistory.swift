import Foundation
import UIKit
import SwiftUI
import AccountContext
import Display

public struct HomGramEditVersion {
    public let text: String
    public let date: Date

    public init(text: String, date: Date) {
        self.text = text
        self.date = date
    }
}

public final class HomGramEditHistoryStore {
    public static let shared = HomGramEditHistoryStore()

    private init() {
    }

    private func key(peerId: Int64, messageId: Int32) -> String {
        return "\(peerId):\(messageId)"
    }

    public func versions(peerId: Int64, messageId: Int32) -> [HomGramEditVersion] {
        let history = UserDefaults.standard.dictionary(forKey: "homgram_edit_history") as? [String: [[String: Any]]] ?? [:]
        let entries = history[self.key(peerId: peerId, messageId: messageId)] ?? []
        return entries.compactMap { entry in
            guard let text = entry["text"] as? String, let date = entry["date"] as? Double else {
                return nil
            }
            return HomGramEditVersion(text: text, date: Date(timeIntervalSince1970: date))
        }
    }

    public func hasHistory(peerId: Int64, messageId: Int32) -> Bool {
        return !self.versions(peerId: peerId, messageId: messageId).isEmpty
    }

    public func clear() {
        UserDefaults.standard.removeObject(forKey: "homgram_edit_history")
    }
}

private enum HomGramDiffKind {
    case same
    case removed
    case added
}

private struct HomGramDiffToken: Identifiable {
    let id = UUID()
    let text: String
    let kind: HomGramDiffKind
}

private func homGramDiff(old: String, new: String) -> [HomGramDiffToken] {
    let oldWords = old.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    let newWords = new.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
    let n = oldWords.count
    let m = newWords.count
    var table = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
    if n > 0 && m > 0 {
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                if oldWords[i] == newWords[j] {
                    table[i][j] = table[i + 1][j + 1] + 1
                } else {
                    table[i][j] = max(table[i + 1][j], table[i][j + 1])
                }
            }
        }
    }
    var result: [HomGramDiffToken] = []
    var i = 0
    var j = 0
    while i < n && j < m {
        if oldWords[i] == newWords[j] {
            result.append(HomGramDiffToken(text: oldWords[i], kind: .same))
            i += 1
            j += 1
        } else if table[i + 1][j] >= table[i][j + 1] {
            result.append(HomGramDiffToken(text: oldWords[i], kind: .removed))
            i += 1
        } else {
            result.append(HomGramDiffToken(text: newWords[j], kind: .added))
            j += 1
        }
    }
    while i < n {
        result.append(HomGramDiffToken(text: oldWords[i], kind: .removed))
        i += 1
    }
    while j < m {
        result.append(HomGramDiffToken(text: newWords[j], kind: .added))
        j += 1
    }
    return result
}

public struct MessageEditHistoryView: View {
    let versions: [HomGramEditVersion]
    let onClose: () -> Void

    public init(versions: [HomGramEditVersion], onClose: @escaping () -> Void) {
        self.versions = versions
        self.onClose = onClose
    }

    public var body: some View {
        ZStack {
            AnalyticsPalette.backgroundTop.edgesIgnoringSafeArea(.all)
            VStack(spacing: 0.0) {
                HStack {
                    AnalyticsGlassBackButton(action: self.onClose)
                    Spacer()
                }
                .padding(.horizontal, 16.0)
                .padding(.top, 50.0)
                Text("История изменений")
                    .font(.system(size: 30.0, weight: .bold))
                    .foregroundColor(AnalyticsPalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16.0)
                    .padding(.top, 4.0)
                if self.versions.isEmpty {
                    Spacer()
                    Text("История правок пуста")
                        .foregroundColor(AnalyticsPalette.textSecondary)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12.0) {
                            ForEach(Array(self.versions.enumerated()), id: \.offset) { item in
                                let index = item.offset
                                let version = item.element
                                VStack(alignment: .leading, spacing: 6.0) {
                                    Text(Self.dateFormatter.string(from: version.date))
                                        .font(.system(size: 11.0, weight: .semibold))
                                        .foregroundColor(AnalyticsPalette.textSecondary)
                                    Text("Версия \(index + 1)")
                                        .font(.system(size: 12.0))
                                        .foregroundColor(AnalyticsPalette.textSecondary)
                                    Text(version.text)
                                        .font(.system(size: 14.0))
                                        .foregroundColor(AnalyticsPalette.textPrimary)
                                    if index + 1 < self.versions.count {
                                        let next = self.versions[index + 1]
                                        VStack(alignment: .leading, spacing: 4.0) {
                                            Text("До / После")
                                                .font(.system(size: 11.0, weight: .semibold))
                                                .foregroundColor(AnalyticsPalette.textSecondary)
                                            self.diffText(old: version.text, new: next.text)
                                        }
                                        .padding(.top, 4.0)
                                    }
                                }
                                .padding(12.0)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 14.0).fill(AnalyticsPalette.cardTop))
                            }
                        }
                        .padding(14.0)
                    }
                }
            }
        }
    }

    private func diffText(old: String, new: String) -> Text {
        let tokens = homGramDiff(old: old, new: new)
        var result = Text("")
        for token in tokens {
            let piece = Text(token.text + " ")
            switch token.kind {
            case .same:
                result = result + piece
            case .removed:
                result = result + piece.strikethrough().foregroundColor(.red)
            case .added:
                result = result + piece.foregroundColor(.green)
            }
        }
        return result.font(.system(size: 13.0))
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMM, HH:mm"
        return formatter
    }()
}

final class MessageEditHistoryBox {
    weak var controller: ViewController?
}

final class MessageEditHistoryViewController: AnalyticsHostingViewController<MessageEditHistoryView> {
    private let box: MessageEditHistoryBox

    init(versions: [HomGramEditVersion]) {
        let box = MessageEditHistoryBox()
        self.box = box
        super.init(rootView: MessageEditHistoryView(versions: versions, onClose: {
            box.controller?.dismiss()
        }))
        box.controller = self
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

public func messageEditHistoryController(peerId: Int64, messageId: Int32) -> ViewController {
    return MessageEditHistoryViewController(versions: HomGramEditHistoryStore.shared.versions(peerId: peerId, messageId: messageId))
}
