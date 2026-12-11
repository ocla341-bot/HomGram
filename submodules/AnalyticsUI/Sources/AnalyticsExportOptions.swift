import Foundation

public struct AnalyticsExportOptions {
    public var includeAccountInfo: Bool
    public var includeContacts: Bool
    public var includePrivateChats: Bool
    public var includeGroups: Bool
    public var includeChannels: Bool
    public var includeSavedMessages: Bool
    public var selectedPeerIds: Set<Int64>?

    public var includePhotos: Bool
    public var includeVideos: Bool
    public var includeVoiceMessages: Bool
    public var includeRoundVideos: Bool
    public var includeStickers: Bool
    public var includeFiles: Bool
    public var maxFileSize: Int64

    public var dateFrom: Date?
    public var dateTo: Date?

    public var formatHTML: Bool
    public var formatJSON: Bool

    public init(includeAccountInfo: Bool = true, includeContacts: Bool = true, includePrivateChats: Bool = true, includeGroups: Bool = true, includeChannels: Bool = true, includeSavedMessages: Bool = true, selectedPeerIds: Set<Int64>? = nil, includePhotos: Bool = true, includeVideos: Bool = false, includeVoiceMessages: Bool = true, includeRoundVideos: Bool = false, includeStickers: Bool = false, includeFiles: Bool = false, maxFileSize: Int64 = 8 * 1024 * 1024, dateFrom: Date? = nil, dateTo: Date? = nil, formatHTML: Bool = true, formatJSON: Bool = true) {
        self.includeAccountInfo = includeAccountInfo
        self.includeContacts = includeContacts
        self.includePrivateChats = includePrivateChats
        self.includeGroups = includeGroups
        self.includeChannels = includeChannels
        self.includeSavedMessages = includeSavedMessages
        self.selectedPeerIds = selectedPeerIds
        self.includePhotos = includePhotos
        self.includeVideos = includeVideos
        self.includeVoiceMessages = includeVoiceMessages
        self.includeRoundVideos = includeRoundVideos
        self.includeStickers = includeStickers
        self.includeFiles = includeFiles
        self.maxFileSize = maxFileSize
        self.dateFrom = dateFrom
        self.dateTo = dateTo
        self.formatHTML = formatHTML
        self.formatJSON = formatJSON
    }

    public func allows(kind: AnalyticsMediaKind) -> Bool {
        switch kind {
        case .photo:
            return self.includePhotos
        case .video:
            return self.includeVideos
        case .voice:
            return self.includeVoiceMessages
        case .roundVideo:
            return self.includeRoundVideos
        case .sticker:
            return self.includeStickers
        case .file, .other:
            return self.includeFiles
        }
    }
}

public struct AnalyticsExportProgress {
    public let chatTitle: String
    public let chatIndex: Int
    public let chatCount: Int
    public let messagesProcessed: Int
    public let bytesWritten: Int64

    public init(chatTitle: String, chatIndex: Int, chatCount: Int, messagesProcessed: Int, bytesWritten: Int64) {
        self.chatTitle = chatTitle
        self.chatIndex = chatIndex
        self.chatCount = chatCount
        self.messagesProcessed = messagesProcessed
        self.bytesWritten = bytesWritten
    }

    public var fraction: Double {
        guard self.chatCount > 0 else {
            return 0.0
        }
        let base = Double(self.chatIndex) / Double(self.chatCount)
        let inside = min(0.99, Double(self.messagesProcessed) / 1000.0) / Double(self.chatCount)
        return min(0.99, base + inside)
    }
}

public enum AnalyticsExportError: Error {
    case noChatsSelected
    case noFormatSelected
    case cancelled
    case failedToCreateDirectory
}
