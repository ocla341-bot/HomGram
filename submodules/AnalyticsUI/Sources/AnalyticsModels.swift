import Foundation

/// Self-contained, Telegram-independent representation of a chat message.
/// The Telegram adapters convert `Postbox.Message` into this value type so that
/// all statistics and export rendering can be unit-tested without the app.
public struct AnalyticsMessage: Equatable {
    public let id: Int32
    public let timestamp: Int32
    public let isOutgoing: Bool
    public let text: String
    public let mediaKind: AnalyticsMediaKind?
    public let forwardName: String?
    public let replyToId: Int32?
    public let authorName: String?

    public init(id: Int32, timestamp: Int32, isOutgoing: Bool, text: String, mediaKind: AnalyticsMediaKind?, forwardName: String?, replyToId: Int32?, authorName: String?) {
        self.id = id
        self.timestamp = timestamp
        self.isOutgoing = isOutgoing
        self.text = text
        self.mediaKind = mediaKind
        self.forwardName = forwardName
        self.replyToId = replyToId
        self.authorName = authorName
    }

    public var date: Date {
        return Date(timeIntervalSince1970: TimeInterval(self.timestamp))
    }
}

public enum AnalyticsMediaKind: String, CaseIterable {
    case photo
    case video
    case voice
    case roundVideo
    case sticker
    case file
    case other

    public var title: String {
        switch self {
        case .photo:
            return "Фото"
        case .video:
            return "Видео"
        case .voice:
            return "Голосовое"
        case .roundVideo:
            return "Кружок"
        case .sticker:
            return "Стикер"
        case .file:
            return "Файл"
        case .other:
            return "Медиа"
        }
    }

    public var folderName: String {
        switch self {
        case .photo:
            return "photos"
        case .video:
            return "video_files"
        case .voice:
            return "voice_messages"
        case .roundVideo:
            return "round_video_messages"
        case .sticker:
            return "stickers"
        case .file, .other:
            return "files"
        }
    }
}

public struct AnalyticsCountItem: Equatable, Identifiable {
    public let value: String
    public let count: Int

    public init(_ value: String, _ count: Int) {
        self.value = value
        self.count = count
    }

    public var id: String {
        return self.value
    }
}

public struct AnalyticsParticipantStats: Equatable {
    public var messageCount: Int
    public var wordCount: Int
    public var characterCount: Int
    public var topWords: [AnalyticsCountItem]
    public var topEmojis: [AnalyticsCountItem]
    public var mediaCount: Int

    public init(messageCount: Int = 0, wordCount: Int = 0, characterCount: Int = 0, topWords: [AnalyticsCountItem] = [], topEmojis: [AnalyticsCountItem] = [], mediaCount: Int = 0) {
        self.messageCount = messageCount
        self.wordCount = wordCount
        self.characterCount = characterCount
        self.topWords = topWords
        self.topEmojis = topEmojis
        self.mediaCount = mediaCount
    }

    public var averageMessageLength: Double {
        guard self.messageCount > 0 else {
            return 0.0
        }
        return Double(self.characterCount) / Double(self.messageCount)
    }
}

public struct AnalyticsChatStats: Equatable {
    public let totalMessages: Int
    public let sentByMe: Int
    public let sentByPeer: Int
    public let myInitiatorPercent: Double
    public let peerInitiatorPercent: Double
    public let myAverageResponse: TimeInterval?
    public let peerAverageResponse: TimeInterval?
    public let me: AnalyticsParticipantStats
    public let peer: AnalyticsParticipantStats
    public let hourlyActivity: [Int]
    public let monthlyActivity: [Int]
    public let firstMessageDate: Date?
    public let topDayDate: Date?
    public let topDayCount: Int
    public let activeDays: Int
    public let averageMessagesPerDay: Double

    public init(totalMessages: Int, sentByMe: Int, sentByPeer: Int, myInitiatorPercent: Double, peerInitiatorPercent: Double, myAverageResponse: TimeInterval?, peerAverageResponse: TimeInterval?, me: AnalyticsParticipantStats, peer: AnalyticsParticipantStats, hourlyActivity: [Int], monthlyActivity: [Int], firstMessageDate: Date?, topDayDate: Date?, topDayCount: Int, activeDays: Int, averageMessagesPerDay: Double) {
        self.totalMessages = totalMessages
        self.sentByMe = sentByMe
        self.sentByPeer = sentByPeer
        self.myInitiatorPercent = myInitiatorPercent
        self.peerInitiatorPercent = peerInitiatorPercent
        self.myAverageResponse = myAverageResponse
        self.peerAverageResponse = peerAverageResponse
        self.me = me
        self.peer = peer
        self.hourlyActivity = hourlyActivity
        self.monthlyActivity = monthlyActivity
        self.firstMessageDate = firstMessageDate
        self.topDayDate = topDayDate
        self.topDayCount = topDayCount
        self.activeDays = activeDays
        self.averageMessagesPerDay = averageMessagesPerDay
    }

    public static let empty = AnalyticsChatStats(totalMessages: 0, sentByMe: 0, sentByPeer: 0, myInitiatorPercent: 0.0, peerInitiatorPercent: 0.0, myAverageResponse: nil, peerAverageResponse: nil, me: AnalyticsParticipantStats(), peer: AnalyticsParticipantStats(), hourlyActivity: Array(repeating: 0, count: 24), monthlyActivity: Array(repeating: 0, count: 12), firstMessageDate: nil, topDayDate: nil, topDayCount: 0, activeDays: 0, averageMessagesPerDay: 0.0)
}

public enum AnalyticsCalculator {
    private static let pauseThreshold: Int32 = 6 * 60 * 60
    private static let responseThreshold: Int32 = 24 * 60 * 60

    public static func compute(messages: [AnalyticsMessage]) -> AnalyticsChatStats {
        guard !messages.isEmpty else {
            return .empty
        }

        let sorted = messages.sorted { lhs, rhs in
            if lhs.timestamp == rhs.timestamp {
                return lhs.id < rhs.id
            }
            return lhs.timestamp < rhs.timestamp
        }

        var sentByMe = 0
        var sentByPeer = 0
        var me = AnalyticsParticipantStats()
        var peer = AnalyticsParticipantStats()
        var myWords: [String: Int] = [:]
        var peerWords: [String: Int] = [:]
        var myEmojis: [String: Int] = [:]
        var peerEmojis: [String: Int] = [:]

        var hourly = Array(repeating: 0, count: 24)
        var monthly = Array(repeating: 0, count: 12)
        var dayCounts: [Date: Int] = [:]

        let calendar = Calendar.current

        for message in sorted {
            if message.isOutgoing {
                sentByMe += 1
                me.messageCount += 1
                me.characterCount += message.text.count
                if message.mediaKind != nil {
                    me.mediaCount += 1
                }
                let words = AnalyticsTextProcessor.words(in: message.text)
                me.wordCount += words.count
                for word in words {
                    myWords[word, default: 0] += 1
                }
                for emoji in AnalyticsTextProcessor.emojis(in: message.text) {
                    myEmojis[emoji, default: 0] += 1
                }
            } else {
                sentByPeer += 1
                peer.messageCount += 1
                peer.characterCount += message.text.count
                if message.mediaKind != nil {
                    peer.mediaCount += 1
                }
                let words = AnalyticsTextProcessor.words(in: message.text)
                peer.wordCount += words.count
                for word in words {
                    peerWords[word, default: 0] += 1
                }
                for emoji in AnalyticsTextProcessor.emojis(in: message.text) {
                    peerEmojis[emoji, default: 0] += 1
                }
            }

            let date = message.date
            let hour = calendar.component(.hour, from: date)
            if hour >= 0 && hour < 24 {
                hourly[hour] += 1
            }
            let month = calendar.component(.month, from: date)
            if month >= 1 && month <= 12 {
                monthly[month - 1] += 1
            }
            let day = calendar.startOfDay(for: date)
            dayCounts[day, default: 0] += 1
        }

        var mySessions = 0
        var peerSessions = 0
        var lastTimestamp: Int32?
        for message in sorted {
            let startsNewSession: Bool
            if let last = lastTimestamp {
                startsNewSession = message.timestamp - last > pauseThreshold
            } else {
                startsNewSession = true
            }
            if startsNewSession {
                if message.isOutgoing {
                    mySessions += 1
                } else {
                    peerSessions += 1
                }
            }
            lastTimestamp = message.timestamp
        }
        let totalSessions = mySessions + peerSessions
        let myInitiatorPercent = totalSessions > 0 ? Double(mySessions) / Double(totalSessions) * 100.0 : 0.0
        let peerInitiatorPercent = totalSessions > 0 ? Double(peerSessions) / Double(totalSessions) * 100.0 : 0.0

        var myResponseTotal: TimeInterval = 0.0
        var myResponseCount = 0
        var peerResponseTotal: TimeInterval = 0.0
        var peerResponseCount = 0
        if sorted.count > 1 {
            for index in 1 ..< sorted.count {
                let previous = sorted[index - 1]
                let current = sorted[index]
                if previous.isOutgoing == current.isOutgoing {
                    continue
                }
                let gap = current.timestamp - previous.timestamp
                if gap >= 0 && gap <= responseThreshold && current.timestamp != previous.timestamp {
                    if current.isOutgoing {
                        myResponseTotal += TimeInterval(gap)
                        myResponseCount += 1
                    } else {
                        peerResponseTotal += TimeInterval(gap)
                        peerResponseCount += 1
                    }
                }
            }
        }

        me.topWords = AnalyticsTextProcessor.topItems(myWords)
        peer.topWords = AnalyticsTextProcessor.topItems(peerWords)
        me.topEmojis = AnalyticsTextProcessor.topItems(myEmojis)
        peer.topEmojis = AnalyticsTextProcessor.topItems(peerEmojis)

        let topDay = dayCounts.max { lhs, rhs in
            if lhs.value == rhs.value {
                return lhs.key < rhs.key
            }
            return lhs.value < rhs.value
        }

        let firstDate = sorted.first?.date

        return AnalyticsChatStats(
            totalMessages: sorted.count,
            sentByMe: sentByMe,
            sentByPeer: sentByPeer,
            myInitiatorPercent: myInitiatorPercent,
            peerInitiatorPercent: peerInitiatorPercent,
            myAverageResponse: myResponseCount > 0 ? myResponseTotal / Double(myResponseCount) : nil,
            peerAverageResponse: peerResponseCount > 0 ? peerResponseTotal / Double(peerResponseCount) : nil,
            me: me,
            peer: peer,
            hourlyActivity: hourly,
            monthlyActivity: monthly,
            firstMessageDate: firstDate,
            topDayDate: topDay?.key,
            topDayCount: topDay?.value ?? 0,
            activeDays: dayCounts.count,
            averageMessagesPerDay: dayCounts.isEmpty ? 0.0 : Double(sorted.count) / Double(dayCounts.count)
        )
    }
}

public enum AnalyticsTextProcessor {
    public static let stopWords: Set<String> = [
        // Russian
        "это", "этот", "эта", "эти", "этого", "этому", "этим", "этих", "как", "так", "также", "такой", "такая", "такие", "такого",
        "что", "чтобы", "чем", "чего", "чему", "кто", "кого", "кому", "когда", "где", "куда", "откуда", "почему", "зачем",
        "если", "или", "либо", "но", "однако", "потому", "поэтому", "при", "про", "без", "для", "из", "от", "до", "по", "под",
        "над", "за", "на", "в", "во", "с", "со", "к", "ко", "о", "об", "обо", "у", "не", "ни", "нет", "да", "ну", "вот", "там",
        "тут", "здесь", "сейчас", "потом", "уже", "ещё", "еще", "все", "всё", "вся", "весь", "они", "она", "оно", "он", "мы",
        "вы", "ты", "я", "меня", "мне", "мной", "тебя", "тебе", "тобой", "его", "ему", "им", "её", "ей", "ею", "их", "ими",
        "нас", "нам", "нами", "вас", "вам", "вами", "себя", "себе", "собой", "быть", "был", "была", "было", "были", "будет",
        "будут", "есть", "бы", "ли", "же", "ведь", "даже", "только", "просто", "очень", "можно", "нельзя", "надо", "нужно",
        "который", "которая", "которое", "которые", "которого", "которой", "которым", "которых", "какой", "какая", "какое",
        "какие", "какого", "каким", "каких", "свой", "своя", "своё", "свое", "свои", "своего", "своей", "своим", "своих",
        "чей", "чья", "чьё", "чьи", "кроме", "между", "через", "после", "перед", "около", "вокруг", "вместе", "опять", "снова",
        "тоже", "конечно", "вообще", "кстати", "например", "впрочем", "именно", "почти", "совсем", "теперь", "сегодня", "вчера",
        "завтра", "всегда", "никогда", "иногда", "часто", "редко", "сначала", "затем", "давай", "давайте", "привет", "пока",
        // English
        "the", "and", "you", "that", "with", "have", "this", "your", "from", "they", "will", "would", "there", "their", "what",
        "about", "which", "when", "make", "like", "time", "just", "know", "take", "into", "year", "good", "some", "could",
        "them", "than", "then", "look", "only", "come", "over", "think", "also", "back", "after", "work", "first", "well",
        "even", "want", "because", "these", "give", "most", "find", "here", "thing", "many", "such", "very", "really", "much",
        "were", "been", "being", "does", "did", "doing", "done", "should", "shall", "might", "must", "can", "cannot", "could",
        "please", "thanks", "thank", "hello", "yeah", "yes", "okay", "sure", "still", "never", "always", "sometimes", "often",
        "every", "each", "other", "another", "same", "different", "something", "anything", "nothing", "everything", "someone",
        "anyone", "everyone", "somebody", "anybody", "nobody"
    ]

    public static func words(in text: String) -> [String] {
        guard !text.isEmpty else {
            return []
        }
        let lowered = text.lowercased()
        let raw = lowered.split(whereSeparator: { character in
            return !character.isLetter && !character.isNumber
        })
        var result: [String] = []
        result.reserveCapacity(raw.count)
        for word in raw {
            if word.count > 3 && !stopWords.contains(String(word)) {
                result.append(String(word))
            }
        }
        return result
    }

    public static func emojis(in text: String) -> [String] {
        guard !text.isEmpty else {
            return []
        }
        var result: [String] = []
        for character in text {
            var isEmoji = false
            var isAscii = true
            for scalar in character.unicodeScalars {
                if scalar.value >= 128 {
                    isAscii = false
                }
                if scalar.properties.isEmojiPresentation {
                    isEmoji = true
                }
            }
            if isEmoji && !isAscii {
                result.append(String(character))
            }
        }
        return result
    }

    public static func topItems(_ counts: [String: Int], limit: Int = 5) -> [AnalyticsCountItem] {
        let items = counts.map { AnalyticsCountItem($0.key, $0.value) }
        let sorted = items.sorted { lhs, rhs in
            if lhs.count == rhs.count {
                return lhs.value < rhs.value
            }
            return lhs.count > rhs.count
        }
        if sorted.count > limit {
            return Array(sorted.prefix(limit))
        }
        return sorted
    }
}
