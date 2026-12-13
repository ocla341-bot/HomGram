import Foundation
import UIKit
import SwiftUI
import AVKit
import AVFoundation
import Photos
import Postbox
import TelegramCore
import AccountContext
import Display
import AsyncDisplayKit
import SwiftSignalKit

public enum SafeMediaKind {
    case photo
    case video
    case roundVideo
    case voice
}

public struct EphemeralMediaInfo {
    public let kind: SafeMediaKind
    public let resource: MediaResource
    public let mimeType: String
    public let file: TelegramMediaFile?
    public let image: TelegramMediaImage?

    public init(kind: SafeMediaKind, resource: MediaResource, mimeType: String, file: TelegramMediaFile?, image: TelegramMediaImage?) {
        self.kind = kind
        self.resource = resource
        self.mimeType = mimeType
        self.file = file
        self.image = image
    }
}

/// Detects media that carries a self-destruct / view-once timer.
public func ephemeralMediaInfo(for message: Message) -> EphemeralMediaInfo? {
    let timeout = message.minAutoremoveOrClearTimeout ?? 0
    let hasTimerAttribute = message.autoremoveAttribute != nil || message.autoclearAttribute != nil
    let isSecretChat = message.id.peerId.namespace == Namespaces.Peer.SecretChat
    guard message.hasMediaViewTimer || hasTimerAttribute || timeout > 0 || isSecretChat || message.containsSecretMedia else {
        return nil
    }
    for media in message.media {
        if let file = media as? TelegramMediaFile {
            if file.isVoice {
                return EphemeralMediaInfo(kind: .voice, resource: file.resource, mimeType: file.mimeType, file: file, image: nil)
            }
            if file.isInstantVideo {
                return EphemeralMediaInfo(kind: .roundVideo, resource: file.resource, mimeType: file.mimeType, file: file, image: nil)
            }
            if file.isVideo {
                return EphemeralMediaInfo(kind: .video, resource: file.resource, mimeType: file.mimeType, file: file, image: nil)
            }
            if file.mimeType.hasPrefix("image/") {
                return EphemeralMediaInfo(kind: .photo, resource: file.resource, mimeType: file.mimeType, file: file, image: nil)
            }
        }
        if let image = media as? TelegramMediaImage, let representation = image.representations.last {
            return EphemeralMediaInfo(kind: .photo, resource: representation.resource, mimeType: "image/jpeg", file: nil, image: image)
        }
    }
    return nil
}

enum SafeMediaPayload {
    case photo(UIImage)
    case video(URL)
    case voice(URL)
}

final class SafeMediaViewerModel: ObservableObject {
    @Published var payload: SafeMediaPayload?
    @Published var isLoading = true
    @Published var errorText: String?
    @Published var toast: String?
    @Published var isSaving = false

    let info: EphemeralMediaInfo
    private let context: AccountContext
    private let messageId: Int32
    private var tempURL: URL?

    init(context: AccountContext, info: EphemeralMediaInfo, messageId: Int32) {
        self.context = context
        self.info = info
        self.messageId = messageId
    }

    deinit {
        if let tempURL = self.tempURL {
            try? FileManager.default.removeItem(at: tempURL)
        }
    }

    private var isLoadingInFlight = false

    func load() {
        guard self.payload == nil, !self.isLoadingInFlight else {
            return
        }
        self.isLoadingInFlight = true
        self.isLoading = true
        self.errorText = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else {
                return
            }
            do {
                let result = try self.loadPayload()
                DispatchQueue.main.async {
                    self.isLoadingInFlight = false
                    self.payload = result
                    self.isLoading = false
                }
            } catch {
                DispatchQueue.main.async {
                    self.isLoadingInFlight = false
                    self.errorText = "Не удалось получить медиа из локального кэша"
                    self.isLoading = false
                }
            }
        }
    }

    private func loadPayload() throws -> SafeMediaPayload {
        let mediaBox = self.context.account.postbox.mediaBox
        var data = self.awaitResourceData(mediaBox: mediaBox, resource: self.info.resource)
        if data == nil || data?.complete == false {
            self.triggerFetch(mediaBox: mediaBox, resource: self.info.resource)
            data = self.awaitResourceData(mediaBox: mediaBox, resource: self.info.resource)
        }
        guard let data, data.complete else {
            throw NSError(domain: "HomGram.SafeMediaViewer", code: 1)
        }

        switch self.info.kind {
        case .photo:
            guard let imageData = mediaBox.readContent(data), let image = UIImage(data: imageData) else {
                throw NSError(domain: "HomGram.SafeMediaViewer", code: 2)
            }
            return .photo(image)
        case .video, .roundVideo, .voice:
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent("HomGramEphemeral_\(self.messageId).\(self.fileExtension())")
            try? FileManager.default.removeItem(at: destination)
            guard self.copyResource(mediaBox: mediaBox, data: data, to: destination) else {
                throw NSError(domain: "HomGram.SafeMediaViewer", code: 3)
            }
            self.tempURL = destination
            if self.info.kind == .voice {
                return .voice(destination)
            }
            return .video(destination)
        }
    }

    private func fileExtension() -> String {
        switch self.info.kind {
        case .voice:
            return "ogg"
        case .roundVideo, .video:
            if self.info.mimeType.hasPrefix("video/quicktime") {
                return "mov"
            }
            return "mp4"
        case .photo:
            return "jpg"
        }
    }

    private func awaitResourceData(mediaBox: MediaBox, resource: MediaResource) -> MediaResourceData? {
        let semaphore = DispatchSemaphore(value: 0)
        var result: MediaResourceData?
        let disposable = (mediaBox.resourceData(resource) |> take(1)).startStandalone(next: { value in
            result = value
            semaphore.signal()
        }, completed: {
            semaphore.signal()
        })
        _ = disposable
        _ = semaphore.wait(timeout: .now() + 15.0)
        return result
    }

    private func triggerFetch(mediaBox: MediaBox, resource: MediaResource) {
        let semaphore = DispatchSemaphore(value: 0)
        let disposable = mediaBox.fetchedResource(resource, parameters: nil).startStandalone(next: { _ in
            semaphore.signal()
        }, error: { _ in
            semaphore.signal()
        }, completed: {
            semaphore.signal()
        })
        _ = disposable
        _ = semaphore.wait(timeout: .now() + 20.0)
    }

    private func copyResource(mediaBox: MediaBox, data: MediaResourceData, to url: URL) -> Bool {
        guard case let .reader(reader) = mediaBox.contentReader(path: data.storagePath) else {
            return false
        }
        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            return false
        }
        let bufferSize = 1024 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: bufferSize, alignment: 1)
        defer {
            buffer.deallocate()
        }
        var offset: Int64 = 0
        while offset < reader.contentSize {
            let remaining = reader.contentSize - offset
            let count = Int(min(Int64(bufferSize), remaining))
            let read = reader.read(buffer, count: count, at: offset)
            if read <= 0 {
                try? handle.close()
                return false
            }
            let chunk = Data(bytes: buffer, count: read)
            do {
                try handle.write(contentsOf: chunk)
            } catch {
                try? handle.close()
                return false
            }
            offset += Int64(read)
        }
        try? handle.close()
        return true
    }

    func saveToPhotoLibrary() {
        guard !self.isSaving, let payload = self.payload else {
            return
        }
        self.isSaving = true
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard let self else {
                return
            }
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async {
                    self.isSaving = false
                    self.toast = "Нет доступа к Фото"
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                switch payload {
                case let .photo(image):
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                case let .video(url):
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                case .voice:
                    break
                }
            }, completionHandler: { success, _ in
                DispatchQueue.main.async {
                    self.isSaving = false
                    self.toast = success ? "Сохранено в Фото" : "Не удалось сохранить"
                }
            })
        }
    }

    func showToast(_ text: String) {
        self.toast = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in
            if self?.toast == text {
                self?.toast = nil
            }
        }
    }
}

private struct SafeMediaPlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> SafeMediaPlayerUIView {
        let view = SafeMediaPlayerUIView()
        view.player = self.player
        return view
    }

    func updateUIView(_ uiView: SafeMediaPlayerUIView, context: Context) {
        uiView.player = self.player
    }
}

private final class SafeMediaPlayerUIView: UIView {
    override class var layerClass: AnyClass {
        return AVPlayerLayer.self
    }

    var playerLayer: AVPlayerLayer {
        return self.layer as! AVPlayerLayer
    }

    var player: AVPlayer? {
        get {
            return self.playerLayer.player
        }
        set {
            self.playerLayer.player = newValue
            self.playerLayer.videoGravity = .resizeAspect
        }
    }
}

final class SafeVoicePlayback: ObservableObject {
    @Published var isPlaying = false
    @Published var progress: Double = 0.0
    @Published var duration: Double = 0.0

    private var player: AVAudioPlayer?
    private var timer: Foundation.Timer?

    init(url: URL) {
        self.player = try? AVAudioPlayer(contentsOf: url)
        self.player?.prepareToPlay()
        self.duration = self.player?.duration ?? 0.0
    }

    deinit {
        self.timer?.invalidate()
    }

    func toggle() {
        guard let player = self.player else {
            return
        }
        if player.isPlaying {
            self.stop()
        } else {
            player.play()
            self.isPlaying = true
            self.timer?.invalidate()
            self.timer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true, block: { [weak self] _ in
                guard let self, let player = self.player, player.duration > 0 else {
                    return
                }
                self.progress = player.currentTime / player.duration
                if !player.isPlaying {
                    self.isPlaying = false
                    self.progress = 0.0
                    self.timer?.invalidate()
                }
            })
        }
    }

    func stop() {
        self.player?.pause()
        self.isPlaying = false
        self.timer?.invalidate()
        self.timer = nil
    }
}

struct SafeMediaViewerRootView: View {
    let info: EphemeralMediaInfo
    let onClose: () -> Void
    let onShareVoice: (URL) -> Void

    @StateObject private var model: SafeMediaViewerModel
    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var voice: SafeVoicePlayback?
    @State private var videoEndObserver: NSObjectProtocol?

    init(context: AccountContext, info: EphemeralMediaInfo, messageId: Int32, onClose: @escaping () -> Void, onShareVoice: @escaping (URL) -> Void) {
        self.info = info
        self.onClose = onClose
        self.onShareVoice = onShareVoice
        _model = StateObject(wrappedValue: SafeMediaViewerModel(context: context, info: info, messageId: messageId))
    }

    var body: some View {
        ZStack {
            Color.black.edgesIgnoringSafeArea(.all)
            VStack(spacing: 0) {
                self.header
                ZStack {
                    if self.model.isLoading {
                        VStack(spacing: 12.0) {
                            ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white))
                            Text("Загружаем медиа из кэша…")
                                .font(.system(size: 13.0))
                                .foregroundColor(.white.opacity(0.7))
                        }
                    } else if let errorText = self.model.errorText {
                        VStack(spacing: 8.0) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 34.0))
                                .foregroundColor(.orange)
                            Text(errorText)
                                .font(.system(size: 14.0))
                                .foregroundColor(.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32.0)
                            Button(action: {
                                self.model.load()
                            }) {
                                Text("Повторить")
                                    .font(.system(size: 13.0, weight: .semibold))
                                    .foregroundColor(.black)
                                    .padding(.horizontal, 16.0)
                                    .padding(.vertical, 8.0)
                                    .background(Capsule().fill(Color.white))
                            }
                            .padding(.top, 4.0)
                        }
                    } else if let payload = self.model.payload {
                        self.content(payload: payload)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if let toast = self.model.toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 14.0, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 18.0)
                        .padding(.vertical, 10.0)
                        .background(Capsule().fill(Color.white.opacity(0.18)))
                        .padding(.bottom, 34.0)
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            self.model.load()
        }
        .onDisappear {
            self.player?.pause()
            self.voice?.stop()
        }
    }

    private var header: some View {
        HStack(spacing: 12.0) {
            Button(action: self.onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 15.0, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 44.0, height: 44.0)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            VStack(alignment: .leading, spacing: 1.0) {
                Text(self.title)
                    .font(.system(size: 16.0, weight: .semibold))
                    .foregroundColor(.white)
                Text("Просмотр без удаления · таймер не запускается")
                    .font(.system(size: 10.0))
                    .foregroundColor(.white.opacity(0.5))
            }
            Spacer()
            Button(action: {
                self.download()
            }) {
                HStack(spacing: 5.0) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 14.0, weight: .bold))
                    Text(self.info.kind == .voice ? "Поделиться" : "Скачать")
                        .font(.system(size: 13.0, weight: .semibold))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 13.0)
                .padding(.vertical, 8.0)
                .background(Capsule().fill(Color.white))
            }
            .disabled(self.model.payload == nil || self.model.isSaving)
        }
        .padding(.horizontal, 16.0)
        .padding(.top, 50.0)
        .padding(.bottom, 10.0)
    }

    private var title: String {
        switch self.info.kind {
        case .photo:
            return "Исчезающее фото"
        case .video:
            return "Исчезающее видео"
        case .roundVideo:
            return "Исчезающий кружок"
        case .voice:
            return "Исчезающее голосовое"
        }
    }

    @ViewBuilder
    private func content(payload: SafeMediaPayload) -> some View {
        switch payload {
        case let .photo(image):
            ZoomableImageView(image: image)
                .padding(8.0)
        case let .video(url):
            VStack(spacing: 12.0) {
                ZStack {
                    SafeMediaPlayerView(player: self.playerFor(url: url))
                    if !self.isPlaying {
                        Button(action: {
                            self.player?.play()
                            self.isPlaying = true
                        }) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 26.0, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 66.0, height: 66.0)
                                .background(Circle().fill(Color.black.opacity(0.45)))
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture {
                    if self.isPlaying {
                        self.player?.pause()
                        self.isPlaying = false
                    } else {
                        self.player?.play()
                        self.isPlaying = true
                    }
                }
            }
            .padding(8.0)
            .onAppear {
                self.player = self.playerFor(url: url)
                self.player?.play()
                self.isPlaying = true
                if let observer = self.videoEndObserver {
                    NotificationCenter.default.removeObserver(observer)
                }
                self.videoEndObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: self.player?.currentItem, queue: .main) { _ in
                    self.player?.seek(to: .zero)
                    self.player?.play()
                }
            }
            .onDisappear {
                self.player?.pause()
                if let observer = self.videoEndObserver {
                    NotificationCenter.default.removeObserver(observer)
                    self.videoEndObserver = nil
                }
            }
        case let .voice(url):
            if let voice = self.voice {
                VoicePlayerView(playback: voice)
            } else {
                Color.clear
                    .onAppear {
                        self.voice = SafeVoicePlayback(url: url)
                    }
            }
        }
    }

    private func playerFor(url: URL) -> AVPlayer {
        if let player = self.player, (player.currentItem?.asset as? AVURLAsset)?.url == url {
            return player
        }
        let player = AVPlayer(url: url)
        player.isMuted = false
        return player
    }

    private func download() {
        switch self.model.payload {
        case .photo, .video:
            self.model.saveToPhotoLibrary()
        case let .voice(url):
            self.onShareVoice(url)
        case nil:
            break
        }
    }
}

private struct ZoomableImageView: View {
    let image: UIImage
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geometry in
            Image(uiImage: self.image)
                .resizable()
                .scaledToFit()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .scaleEffect(self.scale)
                .offset(self.offset)
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            self.scale = min(max(self.lastScale * value, 1.0), 6.0)
                        }
                        .onEnded { _ in
                            self.lastScale = self.scale
                            if self.scale <= 1.01 {
                                self.scale = 1.0
                                self.lastScale = 1.0
                                self.offset = .zero
                                self.lastOffset = .zero
                            }
                        }
                )
                .simultaneousGesture(
                    DragGesture()
                        .onChanged { value in
                            guard self.scale > 1.01 else {
                                return
                            }
                            self.offset = CGSize(width: self.lastOffset.width + value.translation.width, height: self.lastOffset.height + value.translation.height)
                        }
                        .onEnded { _ in
                            self.lastOffset = self.offset
                        }
                )
                .onTapGesture(count: 2) {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if self.scale > 1.01 {
                            self.scale = 1.0
                            self.lastScale = 1.0
                            self.offset = .zero
                            self.lastOffset = .zero
                        } else {
                            self.scale = 2.5
                            self.lastScale = 2.5
                        }
                    }
                }
        }
    }
}

private final class SafeMediaViewerBox {
    weak var controller: ViewController?
}

private struct VoicePlayerView: View {
    @ObservedObject var playback: SafeVoicePlayback

    var body: some View {
        VStack(spacing: 20.0) {
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 0.29, green: 0.56, blue: 1.0), Color(red: 0.55, green: 0.36, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 150.0, height: 150.0)
                Image(systemName: "waveform")
                    .font(.system(size: 56.0, weight: .medium))
                    .foregroundColor(.white)
            }
            Text("Голосовое сообщение")
                .font(.system(size: 18.0, weight: .semibold))
                .foregroundColor(.white)
            if self.playback.duration <= 0 {
                Text("Формат аудио не поддерживается встроенным плеером. Файл можно сохранить.")
                    .font(.system(size: 12.0))
                    .foregroundColor(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30.0)
            } else {
                VStack(spacing: 8.0) {
                    ProgressView(value: self.playback.progress)
                        .progressViewStyle(LinearProgressViewStyle(tint: .white))
                    HStack {
                        Text(VoicePlayerView.formatTime(self.playback.progress * self.playback.duration))
                        Spacer()
                        Text(VoicePlayerView.formatTime(self.playback.duration))
                    }
                    .font(.system(size: 11.0))
                    .foregroundColor(.white.opacity(0.6))
                }
                .padding(.horizontal, 30.0)
                Button(action: {
                    self.playback.toggle()
                }) {
                    Image(systemName: self.playback.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 24.0, weight: .bold))
                        .foregroundColor(.black)
                        .frame(width: 64.0, height: 64.0)
                        .background(Circle().fill(Color.white))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static func formatTime(_ value: Double) -> String {
        guard value.isFinite, value >= 0 else {
            return "0:00"
        }
        let total = Int(value)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

public func safeMediaViewerController(context: AccountContext, message: Message) -> ViewController? {
    guard let info = ephemeralMediaInfo(for: message) else {
        return nil
    }
    return SafeMediaViewerController(context: context, info: info, messageId: message.id.id)
}

final class SafeMediaViewerController: AnalyticsHostingViewController<SafeMediaViewerRootView>, StandalonePresentableController {
    private let box: SafeMediaViewerBox

    init(context: AccountContext, info: EphemeralMediaInfo, messageId: Int32) {
        let box = SafeMediaViewerBox()
        self.box = box
        super.init(rootView: SafeMediaViewerRootView(context: context, info: info, messageId: messageId, onClose: {
            box.controller?.dismiss()
        }, onShareVoice: { url in
            guard let controller = box.controller as? SafeMediaViewerController else {
                return
            }
            controller.shareVoice(url)
        }))
        box.controller = self
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if self.host.view.frame.isEmpty {
            self.host.view.frame = self.view.bounds
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .lightContent
    }

    private func shareVoice(_ url: URL) {
        let activityController = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activityController.popoverPresentationController {
            popover.sourceView = self.host.view
            popover.sourceRect = CGRect(x: self.host.view.bounds.midX, y: self.host.view.bounds.midY, width: 1.0, height: 1.0)
            popover.permittedArrowDirections = []
        }
        self.host.present(activityController, animated: true, completion: nil)
    }
}
