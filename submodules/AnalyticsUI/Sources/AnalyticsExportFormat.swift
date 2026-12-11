import Foundation
import UIKit
import Postbox
import TelegramCore

public struct AnalyticsExportMessage {
    public let id: Int32
    public let timestamp: Int32
    public let senderName: String
    public let senderId: String
    public let text: String
    public let mediaRelativePath: String?
    public let mediaKind: AnalyticsMediaKind?
    public let replyToId: Int32?
    public let forwardName: String?
    public let reactions: [AnalyticsCountItem]
    public let durationSeconds: Int?

    public init(id: Int32, timestamp: Int32, senderName: String, senderId: String, text: String, mediaRelativePath: String?, mediaKind: AnalyticsMediaKind?, replyToId: Int32?, forwardName: String?, reactions: [AnalyticsCountItem], durationSeconds: Int?) {
        self.id = id
        self.timestamp = timestamp
        self.senderName = senderName
        self.senderId = senderId
        self.text = text
        self.mediaRelativePath = mediaRelativePath
        self.mediaKind = mediaKind
        self.replyToId = replyToId
        self.forwardName = forwardName
        self.reactions = reactions
        self.durationSeconds = durationSeconds
    }

    public static let jsonDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }()

    public var dateString: String {
        return AnalyticsExportMessage.jsonDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(self.timestamp)))
    }
}

public enum AnalyticsFormat {
    static let htmlTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static let htmlFullFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "dd.MM.yyyy HH:mm:ss"
        return formatter
    }()

    public static func escapeHTML(_ value: String) -> String {
        var result = value
        result = result.replacingOccurrences(of: "&", with: "&amp;")
        result = result.replacingOccurrences(of: "<", with: "&lt;")
        result = result.replacingOccurrences(of: ">", with: "&gt;")
        result = result.replacingOccurrences(of: "\"", with: "&quot;")
        return result
    }

    public static func escapeJSON(_ value: String) -> String {
        var result = ""
        result.reserveCapacity(value.count + 8)
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"":
                result += "\\\""
            case "\\":
                result += "\\\\"
            case "\n":
                result += "\\n"
            case "\r":
                result += "\\r"
            case "\t":
                result += "\\t"
            default:
                if scalar.value < 0x20 {
                    result += String(format: "\\u%04x", scalar.value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }

    public static func jsonString(_ value: String) -> String {
        return "\"" + AnalyticsFormat.escapeJSON(value) + "\""
    }

    public static func messageJSON(_ message: AnalyticsExportMessage) -> String {
        var fields: [String] = []
        fields.append("\"id\":" + String(message.id))
        fields.append("\"type\":\"message\"")
        fields.append("\"date\":" + AnalyticsFormat.jsonString(message.dateString))
        fields.append("\"date_unixtime\":" + AnalyticsFormat.jsonString(String(message.timestamp)))
        fields.append("\"from\":" + AnalyticsFormat.jsonString(message.senderName))
        fields.append("\"from_id\":" + AnalyticsFormat.jsonString(message.senderId))
        fields.append("\"text\":" + AnalyticsFormat.jsonString(message.text))
        fields.append("\"text_entities\":[{\"type\":\"plain\",\"text\":" + AnalyticsFormat.jsonString(message.text) + "}]")
        if let replyToId = message.replyToId {
            fields.append("\"reply_to_message_id\":" + String(replyToId))
        }
        if let forwardName = message.forwardName {
            fields.append("\"forwarded_from\":" + AnalyticsFormat.jsonString(forwardName))
        }
        if let mediaRelativePath = message.mediaRelativePath, let mediaKind = message.mediaKind {
            let key: String
            switch mediaKind {
            case .photo:
                key = "photo"
            case .video:
                key = "file"
            case .voice:
                key = "file"
            case .roundVideo:
                key = "file"
            case .sticker:
                key = "file"
            case .file, .other:
                key = "file"
            }
            fields.append("\"" + key + "\":" + AnalyticsFormat.jsonString(mediaRelativePath))
            fields.append("\"media_type\":" + AnalyticsFormat.jsonString(AnalyticsFormat.mediaTypeName(mediaKind)))
            if let duration = message.durationSeconds {
                fields.append("\"duration_seconds\":" + String(duration))
            }
        }
        if !message.reactions.isEmpty {
            var items: [String] = []
            for reaction in message.reactions {
                items.append("{\"emoji\":" + AnalyticsFormat.jsonString(reaction.value) + ",\"count\":" + String(reaction.count) + "}")
            }
            fields.append("\"reactions\":[" + items.joined(separator: ",") + "]")
        }
        return "{" + fields.joined(separator: ",") + "}"
    }

    public static func mediaTypeName(_ kind: AnalyticsMediaKind) -> String {
        switch kind {
        case .photo:
            return "photo"
        case .video:
            return "video_file"
        case .voice:
            return "voice_message"
        case .roundVideo:
            return "video_message"
        case .sticker:
            return "sticker"
        case .file, .other:
            return "file"
        }
    }

    public static func messageHTML(_ message: AnalyticsExportMessage, cssPrefix: String) -> String {
        var result = "<div class=\"message default clearfix\" id=\"message\(message.id)\">\n"
        result += "<div class=\"body\">\n"
        let date = Date(timeIntervalSince1970: TimeInterval(message.timestamp))
        let timeFormatter = AnalyticsFormat.htmlTimeFormatter
        let fullFormatter = AnalyticsFormat.htmlFullFormatter
        result += "<div class=\"pull_right date details\" title=\"\(AnalyticsFormat.escapeHTML(fullFormatter.string(from: date)))\">\(timeFormatter.string(from: date))</div>\n"
        if let forwardName = message.forwardName {
            result += "<div class=\"forwarded body\"><div class=\"from_name\">\(AnalyticsFormat.escapeHTML(forwardName))</div></div>\n"
        }
        result += "<div class=\"from_name\">\(AnalyticsFormat.escapeHTML(message.senderName))</div>\n"
        if let replyToId = message.replyToId {
            result += "<div class=\"reply_to details\">В ответ на <a href=\"#message\(replyToId)\">сообщение</a></div>\n"
        }
        if !message.text.isEmpty {
            let text = AnalyticsFormat.escapeHTML(message.text).replacingOccurrences(of: "\n", with: "<br/>")
            result += "<div class=\"text\">\(text)</div>\n"
        }
        if let mediaRelativePath = message.mediaRelativePath, let mediaKind = message.mediaKind {
            switch mediaKind {
            case .photo:
                result += "<div class=\"media_wrap clearfix\"><a class=\"photo_wrap clearfix pull_left\" href=\"\(mediaRelativePath)\"><img class=\"photo\" src=\"\(mediaRelativePath)\" alt=\"\"/></a></div>\n"
            case .video, .roundVideo:
                result += "<div class=\"media_wrap clearfix\"><div class=\"video_file_wrap clearfix pull_left\"><div class=\"video_file_thumb\"></div><a href=\"\(mediaRelativePath)\" class=\"video_file\">Видео</a></div></div>\n"
            case .voice:
                result += "<div class=\"media_wrap clearfix\"><div class=\"voice_message_wrap\"><a href=\"\(mediaRelativePath)\" class=\"voice_message\">Голосовое сообщение</a></div></div>\n"
            case .sticker:
                result += "<div class=\"media_wrap clearfix\"><a class=\"sticker_wrap clearfix pull_left\" href=\"\(mediaRelativePath)\"><img class=\"sticker\" src=\"\(mediaRelativePath)\" alt=\"\"/></a></div>\n"
            case .file, .other:
                result += "<div class=\"media_wrap clearfix\"><div class=\"file_wrap\"><a href=\"\(mediaRelativePath)\" class=\"file\">Файл</a></div></div>\n"
            }
        }
        if !message.reactions.isEmpty {
            result += "<div class=\"reactions\">"
            for reaction in message.reactions {
                result += "<span class=\"reaction\">\(AnalyticsFormat.escapeHTML(reaction.value)) \(reaction.count)</span>"
            }
            result += "</div>\n"
        }
        result += "</div>\n</div>\n"
        return result
    }
}

public final class DesktopHTMLExporter {
    private let directory: URL
    private let chatTitle: String
    private let accountName: String
    private let cssHref: String
    private let jsHref: String
    private var currentHandle: FileHandle?
    private var currentPageNumber = 0
    private var messagesOnPage = 0
    private var pageNames: [String] = []
    private let pageSize = 1000

    public init(directory: URL, chatTitle: String, accountName: String, cssHref: String, jsHref: String) {
        self.directory = directory
        self.chatTitle = chatTitle
        self.accountName = accountName
        self.cssHref = cssHref
        self.jsHref = jsHref
    }

    public func append(_ message: AnalyticsExportMessage) throws {
        if self.currentHandle == nil {
            try self.openPage()
        }
        guard let handle = self.currentHandle else {
            return
        }
        let html = AnalyticsFormat.messageHTML(message, cssPrefix: self.cssHref)
        try handle.write(contentsOf: Data(html.utf8))
        self.messagesOnPage += 1
        if self.messagesOnPage >= self.pageSize {
            try self.closePage()
        }
    }

    public func finish() throws -> [String] {
        try self.closePage()
        for name in self.pageNames {
            let url = self.directory.appendingPathComponent(name)
            let handle = try FileHandle(forWritingTo: url)
            var footer = ""
            if self.pageNames.count > 1 {
                var links = "<div class=\"pagination\">"
                for (index, pageName) in self.pageNames.enumerated() {
                    links += "<a href=\"\(pageName)\">\(index + 1)</a>"
                }
                links += "</div>"
                footer += links
            }
            footer += "<script src=\"\(self.jsHref)\"></script>\n</body></html>\n"
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(footer.utf8))
            try handle.close()
        }
        return self.pageNames
    }

    private func openPage() throws {
        self.currentPageNumber += 1
        let name: String
        if self.currentPageNumber == 1 {
            name = "messages.html"
        } else {
            name = "messages\(self.currentPageNumber).html"
        }
        self.pageNames.append(name)
        let url = self.directory.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: nil)
        let handle = try FileHandle(forWritingTo: url)
        self.currentHandle = handle
        self.messagesOnPage = 0

        var header = "<!DOCTYPE html>\n<html><head><meta charset=\"utf-8\"/><meta name=\"viewport\" content=\"width=device-width, initial-scale=1\"/><title>\(AnalyticsFormat.escapeHTML(self.chatTitle))</title><link rel=\"stylesheet\" href=\"\(self.cssHref)\"/></head><body>\n"
        header += "<div class=\"page_wrap\"><div class=\"page_header\"><div class=\"page_header_wrap\"><div class=\"page_title\">\(AnalyticsFormat.escapeHTML(self.chatTitle))</div><div class=\"page_subtitle\">\(AnalyticsFormat.escapeHTML(self.accountName))</div></div></div>\n"
        header += "<div class=\"page_body chat_page\"><div class=\"history\">\n"
        try handle.write(contentsOf: Data(header.utf8))
    }

    private func closePage() throws {
        guard let handle = self.currentHandle else {
            return
        }
        try handle.write(contentsOf: Data("</div></div></div>\n".utf8))
        try handle.close()
        self.currentHandle = nil
    }
}

public enum AnalyticsExportAssets {
    public static let css = """
    body { margin: 0; padding: 0; background: #0e1621; color: #ffffff; font-family: -apple-system, "Helvetica Neue", Arial, sans-serif; }
    a { color: #66b2ff; text-decoration: none; }
    .page_wrap { max-width: 960px; margin: 0 auto; }
    .page_header { background: #17212b; border-bottom: 1px solid #101921; padding: 18px 22px; }
    .page_header_wrap { display: flex; flex-direction: column; gap: 4px; }
    .page_title { font-size: 22px; font-weight: 600; }
    .page_subtitle { font-size: 13px; color: #7f91a4; }
    .page_body { padding: 18px 22px 60px 22px; }
    .history { display: flex; flex-direction: column; }
    .message { position: relative; padding: 4px 0; }
    .message .body { background: #182533; border-radius: 12px; padding: 10px 14px; max-width: 78%; display: inline-block; text-align: left; }
    .message.default { text-align: left; }
    .from_name { color: #66b2ff; font-weight: 600; font-size: 14px; margin-bottom: 2px; }
    .text { font-size: 15px; line-height: 1.35; word-wrap: break-word; white-space: normal; }
    .pull_right { float: right; margin-left: 12px; font-size: 11px; color: #7f91a4; }
    .reply_to { font-size: 12px; color: #7f91a4; border-left: 2px solid #66b2ff; padding-left: 8px; margin: 4px 0; }
    .forwarded { font-size: 12px; color: #7f91a4; margin-bottom: 2px; }
    .media_wrap { margin-top: 6px; }
    .photo { max-width: 320px; border-radius: 8px; display: block; }
    .sticker { max-width: 160px; display: block; }
    .reactions { margin-top: 6px; }
    .reaction { display: inline-block; background: #232e3c; border-radius: 12px; padding: 2px 8px; margin-right: 4px; font-size: 12px; color: #b9c9d9; }
    .pagination { margin-top: 18px; display: flex; gap: 8px; flex-wrap: wrap; }
    .pagination a { background: #17212b; border-radius: 8px; padding: 4px 10px; }
    .export_index { padding: 22px; }
    .export_index h1 { font-size: 24px; margin-bottom: 4px; }
    .export_index .subtitle { color: #7f91a4; margin-bottom: 18px; }
    .chat_row { background: #17212b; border-radius: 12px; padding: 12px 16px; margin-bottom: 8px; display: flex; justify-content: space-between; align-items: center; }
    .chat_row .name { font-size: 16px; font-weight: 500; }
    .chat_row .meta { font-size: 12px; color: #7f91a4; }
    """

    public static let js = """
    (function () {
      var links = document.querySelectorAll('a[href^="#message"]');
      for (var i = 0; i < links.length; i++) {
        links[i].addEventListener('click', function (event) {
          event.preventDefault();
          var id = this.getAttribute('href').substring(1);
          var target = document.getElementById(id);
          if (target) { target.scrollIntoView({ behavior: 'smooth', block: 'center' }); }
        });
      }
    })();
    """
}
