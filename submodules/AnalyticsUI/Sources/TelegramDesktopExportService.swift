import Foundation
import UIKit
import Postbox
import TelegramCore
import AccountContext
import AvatarNode
import SwiftSignalKit

public final class TelegramDesktopExportService {
    private let context: AccountContext
    private let options: AnalyticsExportOptions
    private let queue = DispatchQueue(label: "org.homgram.analytics.export", qos: .userInitiated)
    private let lock = NSLock()
    private var cancelled = false

    public init(context: AccountContext, options: AnalyticsExportOptions) {
        self.context = context
        self.options = options
    }

    public func cancel() {
        self.lock.lock()
        self.cancelled = true
        self.lock.unlock()
    }

    private var isCancelled: Bool {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.cancelled
    }

    public func start(progress: @escaping (AnalyticsExportProgress) -> Void, completion: @escaping (Result<URL, Error>) -> Void) {
        self.queue.async { [weak self] in
            guard let self else {
                return
            }
            do {
                let url = try self.run(progress: progress)
                DispatchQueue.main.async {
                    completion(.success(url))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    private func run(progress: @escaping (AnalyticsExportProgress) -> Void) throws -> URL {
        if !self.options.formatHTML && !self.options.formatJSON {
            throw AnalyticsExportError.noFormatSelected
        }

        var chats: [AnalyticsChatRef] = []
        if let selected = self.options.selectedPeerIds {
            for peerIdValue in selected {
                let peerId = PeerId(Int64(peerIdValue))
                if let ref = AnalyticsData.chatRef(context: self.context, peerId: peerId) {
                    chats.append(ref)
                }
            }
        } else {
            chats = AnalyticsData.loadAllChats(context: self.context, includePrivate: self.options.includePrivateChats, includeGroups: self.options.includeGroups, includeChannels: self.options.includeChannels, includeSavedMessages: self.options.includeSavedMessages)
        }
        if chats.isEmpty {
            throw AnalyticsExportError.noChatsSelected
        }

        let accountInfo = AnalyticsData.loadAccountInfo(context: self.context)
        let isSingleChat = self.options.selectedPeerIds?.count == 1

        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let folderName = "DataExport_" + dateFormatter.string(from: Date())

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(folderName)
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: nil)

        let cssDirectory = root.appendingPathComponent("css")
        let jsDirectory = root.appendingPathComponent("js")
        try FileManager.default.createDirectory(at: cssDirectory, withIntermediateDirectories: true, attributes: nil)
        try FileManager.default.createDirectory(at: jsDirectory, withIntermediateDirectories: true, attributes: nil)
        try AnalyticsExportAssets.css.write(to: cssDirectory.appendingPathComponent("style.css"), atomically: true, encoding: .utf8)
        try AnalyticsExportAssets.js.write(to: jsDirectory.appendingPathComponent("script.js"), atomically: true, encoding: .utf8)

        if self.options.includeAccountInfo, let accountInfo, let avatar = AnalyticsData.avatarSignal(context: self.context, peerId: accountInfo.peerId, representation: accountInfo.avatarRepresentation, size: 160.0) {
            if let image = self.awaitAvatar(signal: avatar), let data = image.jpegData(compressionQuality: 0.9) {
                try? data.write(to: root.appendingPathComponent("profile_photo.jpg"))
            }
        }

        var jsonHandle: FileHandle?
        if self.options.formatJSON {
            let jsonURL = root.appendingPathComponent("result.json")
            FileManager.default.createFile(atPath: jsonURL.path, contents: nil, attributes: nil)
            jsonHandle = try FileHandle(forWritingTo: jsonURL)
        }
        defer {
            try? jsonHandle?.close()
        }

        var indexRows: [String] = []
        let totalChats = chats.count
        var processedMessages = 0
        var totalBytes: Int64 = 0

        if let handle = jsonHandle {
            if isSingleChat {
                let chat = chats[0]
                let header = "{\"name\":" + AnalyticsFormat.jsonString(chat.title) + ",\"type\":" + AnalyticsFormat.jsonString(self.chatTypeName(chat)) + ",\"id\":" + String(chat.id) + ",\"messages\":["
                try handle.write(contentsOf: Data(header.utf8))
            } else {
                var header = "{\"about\":\"Exported with HomGram\""
                if self.options.includeAccountInfo {
                    header += ",\"personal_information\":"
                    if let accountInfo {
                        header += "{\"first_name\":" + AnalyticsFormat.jsonString(accountInfo.name) + ",\"username\":" + AnalyticsFormat.jsonString(accountInfo.username ?? "") + ",\"phone_number\":" + AnalyticsFormat.jsonString(accountInfo.phone ?? "") + "}"
                    } else {
                        header += "{}"
                    }
                }
                header += ",\"contacts\":{\"list\":["
                var contactItems: [String] = []
                if self.options.includeContacts {
                    let contacts = AnalyticsData.loadContacts(context: self.context)
                    for contact in contacts {
                        var item = "{\"first_name\":" + AnalyticsFormat.jsonString(contact.name)
                        if let phone = contact.phone {
                            item += ",\"phone_number\":" + AnalyticsFormat.jsonString(phone)
                        }
                        item += "}"
                        contactItems.append(item)
                    }
                }
                header += contactItems.joined(separator: ",")
                header += "]},\"chats\":{\"list\":["
                try handle.write(contentsOf: Data(header.utf8))
            }
        }

        for (index, chat) in chats.enumerated() {
            if self.isCancelled {
                throw AnalyticsExportError.cancelled
            }
            let chatDirectory: URL
            if isSingleChat {
                chatDirectory = root
            } else {
                chatDirectory = root.appendingPathComponent("chats").appendingPathComponent("chat_\(chat.id)")
            }
            try FileManager.default.createDirectory(at: chatDirectory, withIntermediateDirectories: true, attributes: nil)

            let cssHref = isSingleChat ? "css/style.css" : "../../css/style.css"
            let jsHref = isSingleChat ? "js/script.js" : "../../js/script.js"
            let htmlExporter: DesktopHTMLExporter?
            if self.options.formatHTML {
                htmlExporter = DesktopHTMLExporter(directory: chatDirectory, chatTitle: chat.title, accountName: accountInfo?.name ?? "HomGram", cssHref: cssHref, jsHref: jsHref)
            } else {
                htmlExporter = nil
            }

            if let handle = jsonHandle, !isSingleChat {
                let chatHeader = "{\"name\":" + AnalyticsFormat.jsonString(chat.title) + ",\"type\":" + AnalyticsFormat.jsonString(self.chatTypeName(chat)) + ",\"id\":" + String(chat.id) + ",\"messages\":["
                try handle.write(contentsOf: Data(chatHeader.utf8))
            }

            var wroteJSONMessage = false
            let messages = AnalyticsData.loadRawMessages(context: self.context, peerId: chat.peerId, shouldCancel: { [weak self] in
                return self?.isCancelled ?? true
            }, progress: { _ in
            })

            for message in messages {
                if self.isCancelled {
                    throw AnalyticsExportError.cancelled
                }
                if let dateFrom = self.options.dateFrom, Int64(message.timestamp) < Int64(dateFrom.timeIntervalSince1970) {
                    continue
                }
                if let dateTo = self.options.dateTo, Int64(message.timestamp) > Int64(dateTo.timeIntervalSince1970) {
                    continue
                }
                let kind = AnalyticsData.mediaKind(for: message.media)
                var mediaRelativePath: String?
                var duration: Int?
                if let kind, self.options.allows(kind: kind) {
                    if let result = self.exportMedia(message: message, kind: kind, chatDirectory: chatDirectory) {
                        mediaRelativePath = result.relativePath
                        duration = result.duration
                    }
                }
                let exportMessage = self.makeExportMessage(message: message, mediaRelativePath: mediaRelativePath, mediaKind: mediaRelativePath != nil ? kind : nil, duration: duration)
                if let htmlExporter {
                    try htmlExporter.append(exportMessage)
                }
                if let handle = jsonHandle {
                    if wroteJSONMessage {
                        try handle.write(contentsOf: Data(",".utf8))
                    }
                    try handle.write(contentsOf: Data(AnalyticsFormat.messageJSON(exportMessage).utf8))
                    wroteJSONMessage = true
                }
                processedMessages += 1
                if processedMessages % 250 == 0 {
                    totalBytes = self.directorySize(root)
                    progress(AnalyticsExportProgress(chatTitle: chat.title, chatIndex: index, chatCount: totalChats, messagesProcessed: processedMessages, bytesWritten: totalBytes))
                }
            }

            let pages = (try htmlExporter?.finish()) ?? []
            if let handle = jsonHandle, !isSingleChat {
                try handle.write(contentsOf: Data("]}".utf8))
                if index != chats.count - 1 {
                    try handle.write(contentsOf: Data(",".utf8))
                }
            }
            if !pages.isEmpty {
                var row = "<div class=\"chat_row\"><div><div class=\"name\">" + AnalyticsFormat.escapeHTML(chat.title) + "</div><div class=\"meta\">" + AnalyticsFormat.escapeHTML(chat.subtitle) + " &middot; " + String(messages.count) + " сообщений</div></div>"
                if isSingleChat {
                    row += "<a class=\"meta\" href=\"messages.html\">Открыть</a>"
                } else {
                    row += "<a class=\"meta\" href=\"chats/chat_\(chat.id)/" + pages[0] + "\">Открыть</a>"
                }
                row += "</div>"
                indexRows.append(row)
            }
            progress(AnalyticsExportProgress(chatTitle: chat.title, chatIndex: index + 1, chatCount: totalChats, messagesProcessed: processedMessages, bytesWritten: self.directorySize(root)))
        }

        if let handle = jsonHandle {
            if isSingleChat {
                try handle.write(contentsOf: Data("]}".utf8))
            } else {
                try handle.write(contentsOf: Data("]},\"left_chats\":{\"list\":[]}}".utf8))
            }
            try handle.close()
        }

        if self.options.formatHTML {
            try self.writeIndex(root: root, rows: indexRows, accountName: accountInfo?.name ?? "HomGram")
        }

        totalBytes = self.directorySize(root)
        progress(AnalyticsExportProgress(chatTitle: "", chatIndex: totalChats, chatCount: totalChats, messagesProcessed: processedMessages, bytesWritten: totalBytes))

        let zipURL = FileManager.default.temporaryDirectory.appendingPathComponent(folderName + ".zip")
        try? FileManager.default.removeItem(at: zipURL)
        let zip = try AnalyticsZipWriter(url: zipURL)
        try self.addDirectoryToZip(root: root, baseName: folderName, zip: zip)
        try zip.finish()
        return zipURL
    }

    private func writeIndex(root: URL, rows: [String], accountName: String) throws {
        var html = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"/><title>Экспорт данных HomGram</title><link rel=\"stylesheet\" href=\"css/style.css\"/></head><body><div class=\"export_index\"><h1>Экспорт данных HomGram</h1><div class=\"subtitle\">" + AnalyticsFormat.escapeHTML(accountName) + " &middot; " + AnalyticsFormat.escapeHTML(DateFormatter.localizedString(from: Date(), dateStyle: .long, timeStyle: .short)) + "</div>"
        html += rows.joined(separator: "")
        html += "</div></body></html>"
        try html.write(to: root.appendingPathComponent("export_results.html"), atomically: true, encoding: .utf8)
    }

    private func chatTypeName(_ chat: AnalyticsChatRef) -> String {
        if chat.isSavedMessages {
            return "saved_messages"
        }
        if chat.isChannel {
            return "private_channel"
        }
        if chat.isGroup {
            return "private_group"
        }
        return "personal_chat"
    }

    private func makeExportMessage(message: Message, mediaRelativePath: String?, mediaKind: AnalyticsMediaKind?, duration: Int?) -> AnalyticsExportMessage {
        let accountPeerId = self.context.account.peerId
        var senderName = "HomGram"
        var senderId = "user" + String(accountPeerId.toInt64())
        if let author = message.author {
            senderName = AnalyticsData.displayName(peer: author)
            senderId = "user" + String(author.id.toInt64())
        } else if let peer = message.peers[message.id.peerId] {
            senderName = AnalyticsData.displayName(peer: peer)
            let value = peer.id.toInt64()
            if peer is TelegramChannel {
                senderId = "channel" + String(value)
            } else {
                senderId = "user" + String(value)
            }
        }
        var replyToId: Int32?
        for attribute in message.attributes {
            if let reply = attribute as? ReplyMessageAttribute {
                replyToId = reply.messageId.id
                break
            }
        }
        var forwardName: String?
        if let forwardInfo = message.forwardInfo {
            if let author = forwardInfo.author {
                forwardName = AnalyticsData.displayName(peer: author)
            } else if let source = forwardInfo.source {
                forwardName = AnalyticsData.displayName(peer: source)
            } else {
                forwardName = "Переслано"
            }
        }
        var reactions: [AnalyticsCountItem] = []
        for attribute in message.attributes {
            if let reactionsAttribute = attribute as? ReactionsMessageAttribute {
                for reaction in reactionsAttribute.reactions {
                    var value = "реакция"
                    switch reaction.value {
                    case let .builtin(emoji):
                        value = emoji
                    case .custom:
                        value = "стикер"
                    case .stars:
                        value = "звезда"
                    }
                    reactions.append(AnalyticsCountItem(value, Int(reaction.count)))
                }
            }
        }
        return AnalyticsExportMessage(id: message.id.id, timestamp: message.timestamp, senderName: senderName, senderId: senderId, text: message.text, mediaRelativePath: mediaRelativePath, mediaKind: mediaKind, replyToId: replyToId, forwardName: forwardName, reactions: reactions, durationSeconds: duration)
    }

    private struct MediaExportResult {
        let relativePath: String
        let duration: Int?
    }

    private func exportMedia(message: Message, kind: AnalyticsMediaKind, chatDirectory: URL) -> MediaExportResult? {
        var resource: MediaResource?
        var fileSize: Int64 = 0
        var duration: Int?
        var mimeType = ""
        for media in message.media {
            if let file = media as? TelegramMediaFile {
                resource = file.resource
                fileSize = file.size ?? 0
                mimeType = file.mimeType
                if let value = file.duration {
                    duration = Int(value)
                }
                break
            }
            if let image = media as? TelegramMediaImage {
                if let representation = image.representations.last {
                    resource = representation.resource
                    fileSize = 0
                }
                break
            }
        }
        guard let resource else {
            return nil
        }
        if fileSize > 0 && fileSize > self.options.maxFileSize {
            return nil
        }

        var resourceData = self.awaitResourceData(self.context.account.postbox.mediaBox.resourceData(resource))
        if resourceData == nil || resourceData?.complete == false {
            _ = self.awaitFetch(mediaBox: self.context.account.postbox.mediaBox, resource: resource)
            resourceData = self.awaitResourceData(self.context.account.postbox.mediaBox.resourceData(resource))
        }
        guard let resourceData, resourceData.complete else {
            return nil
        }
        if resourceData.size > 0 && resourceData.size > self.options.maxFileSize {
            return nil
        }

        let folder = chatDirectory.appendingPathComponent(kind.folderName)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: nil)
        let fileExtension: String
        if kind == .photo {
            fileExtension = "jpg"
        } else {
            fileExtension = self.fileExtension(mimeType: mimeType, kind: kind)
        }
        let fileName = kind.folderName.replacingOccurrences(of: "s", with: "") + "_\(message.id.id)." + fileExtension
        let destination = folder.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: destination)
        guard self.copyResource(resourceData: resourceData, to: destination) else {
            return nil
        }
        let relative = kind.folderName + "/" + fileName
        return MediaExportResult(relativePath: relative, duration: duration)
    }

    private func copyResource(resourceData: MediaResourceData, to url: URL) -> Bool {
        let mediaBox = self.context.account.postbox.mediaBox
        guard case let .reader(reader) = mediaBox.contentReader(path: resourceData.storagePath) else {
            return false
        }
        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            return false
        }
        var offset: Int64 = 0
        let bufferSize = 1024 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 1)
        defer {
            buffer.deallocate()
        }
        var success = true
        while offset < reader.contentSize {
            let remaining = reader.contentSize - offset
            let count = Int(min(Int64(bufferSize), remaining))
            let read = reader.read(buffer, count: count, at: offset)
            if read <= 0 {
                success = false
                break
            }
            let data = Data(bytes: buffer, count: read)
            do {
                try handle.write(contentsOf: data)
            } catch {
                success = false
                break
            }
            offset += Int64(read)
        }
        try? handle.close()
        if !success {
            try? FileManager.default.removeItem(at: url)
        }
        return success
    }

    private func fileExtension(mimeType: String, kind: AnalyticsMediaKind) -> String {
        if kind == .voice {
            return "ogg"
        }
        if mimeType.hasPrefix("image/jpeg") {
            return "jpg"
        }
        if mimeType.hasPrefix("image/png") {
            return "png"
        }
        if mimeType.hasPrefix("image/webp") {
            return "webp"
        }
        if mimeType.hasPrefix("video/mp4") {
            return "mp4"
        }
        if mimeType.hasPrefix("audio/ogg") {
            return "ogg"
        }
        if mimeType.hasPrefix("audio/mpeg") {
            return "mp3"
        }
        if mimeType.hasPrefix("application/pdf") {
            return "pdf"
        }
        return "dat"
    }

    private func awaitResourceData(_ signal: Signal<MediaResourceData, NoError>) -> MediaResourceData? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: MediaResourceData?
        let disposable = (signal |> take(1)).startStandalone(next: { value in
            result = value
            semaphore.signal()
        }, completed: {
            semaphore.signal()
        })
        _ = disposable
        _ = semaphore.wait(timeout: .now() + 20.0)
        return result
    }

    private func awaitFetch(mediaBox: MediaBox, resource: MediaResource) -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        var success = false
        let disposable = mediaBox.fetchedResource(resource, parameters: nil, implNext: true).startStandalone(next: { _ in
            success = true
            semaphore.signal()
        }, error: { _ in
            semaphore.signal()
        }, completed: {
            semaphore.signal()
        })
        _ = disposable
        _ = semaphore.wait(timeout: .now() + 20.0)
        return success
    }

    private func awaitAvatar(signal: Signal<UIImage?, NoError>) -> UIImage? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: UIImage?
        let disposable = (signal |> take(1)).startStandalone(next: { value in
            result = value
            semaphore.signal()
        }, completed: {
            semaphore.signal()
        })
        _ = disposable
        _ = semaphore.wait(timeout: .now() + 10.0)
        return result
    }

    private func directorySize(_ url: URL) -> Int64 {
        var size: Int64 = 0
        if let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles], errorHandler: nil) {
            for case let fileURL as URL in enumerator {
                if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]), let fileSize = values.fileSize {
                    size += Int64(fileSize)
                }
            }
        }
        return size
    }

    private func addDirectoryToZip(root: URL, baseName: String, zip: AnalyticsZipWriter) throws {
        let fileManager = FileManager.default
        guard let enumerator = fileManager.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [], errorHandler: nil) else {
            return
        }
        var files: [URL] = []
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: [.isDirectoryKey])
            if values?.isDirectory == true {
                continue
            }
            files.append(fileURL)
        }
        files.sort { $0.path < $1.path }
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        for file in files {
            let relative = file.path.replacingOccurrences(of: prefix, with: "")
            try zip.addFile(at: file, entryName: baseName + "/" + relative)
        }
    }
}
