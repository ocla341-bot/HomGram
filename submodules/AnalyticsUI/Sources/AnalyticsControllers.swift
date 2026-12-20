import Foundation
import UIKit
import SwiftUI
import AsyncDisplayKit
import Display
import Postbox
import TelegramCore
import AccountContext

enum HomGramLayout {
    static var keyWindowTopInset: CGFloat {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else {
            return 0.0
        }
        return scene.windows.first(where: { $0.isKeyWindow })?.safeAreaInsets.top ?? 0.0
    }

    static func effectiveTopInset(layoutSafeTop: CGFloat, statusBarHeight: CGFloat?) -> CGFloat {
        let candidates = [layoutSafeTop, statusBarHeight ?? 0.0, self.keyWindowTopInset, 54.0]
        return (candidates.max() ?? 54.0) + 10.0
    }
}

class AnalyticsHostingViewController<Content: View>: ViewController {
    let host: UIHostingController<Content>

    init(rootView: Content) {
        self.host = UIHostingController(rootView: rootView)
        super.init(navigationBarPresentationData: nil)
        self.host.view.backgroundColor = UIColor.clear
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        return .default
    }

    override func loadDisplayNode() {
        let node = ASDisplayNode()
        node.backgroundColor = AnalyticsPalette.backgroundColor
        node.clipsToBounds = true
        self.displayNode = node
        self.displayNodeDidLoad()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.addChild(self.host)
        self.host.view.frame = self.displayNode.view.bounds
        self.host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.displayNode.view.addSubview(self.host.view)
        self.host.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.displayNode.view.bounds.isEmpty ? self.view.bounds : self.displayNode.view.bounds
        if !bounds.isEmpty && self.host.view.frame.size != bounds.size {
            self.host.view.frame = bounds
        }
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.host.view.frame = CGRect(origin: CGPoint(), size: layout.size)
        var safeInsets = layout.safeInsets
        let targetTop = HomGramLayout.effectiveTopInset(layoutSafeTop: layout.safeInsets.top, statusBarHeight: layout.statusBarHeight)
        let inheritedTop = self.host.view.safeAreaInsets.top
        safeInsets.top = max(0.0, targetTop - inheritedTop)
        if safeInsets.bottom <= 0.0, let window = self.view.window {
            safeInsets.bottom = window.safeAreaInsets.bottom
        }
        self.host.additionalSafeAreaInsets = safeInsets
        self.host.view.insetsLayoutMarginsFromSafeArea = true
        self.host.view.setNeedsLayout()
        self.host.view.layoutIfNeeded()
    }
}

final class AnalyticsFlowCoordinator {
    let context: AccountContext
    weak var viewController: ViewController?
    weak var presenter: UIViewController?

    init(context: AccountContext) {
        self.context = context
    }

    func close() {
        guard let viewController else {
            return
        }
        if let navigationController = viewController.navigationController {
            navigationController.popViewController(animated: true)
        }
    }

    func openChat(peerId: PeerId, title: String) {
        let controller = ChatAnalyticsDetailViewController(context: self.context, peerId: peerId, peerTitle: title, coordinator: self)
        self.viewController?.push(controller)
    }

    func openExport(peerId: PeerId?, title: String?) {
        let controller = AnalyticsExportViewController(context: self.context, presetPeerId: peerId?.toInt64(), presetTitle: title, coordinator: self)
        self.viewController?.push(controller)
    }

    func shareCard(stats: AnalyticsChatStats, peerTitle: String) {
        MainActor.assumeIsolated {
            guard let presenter = self.presenter else {
                return
            }
            let card = AnalyticsShareCardView(peerTitle: peerTitle, stats: stats)
            let cardSize = CGSize(width: 360.0, height: 450.0)
            if #available(iOS 16.0, *) {
                let renderer = ImageRenderer(content: card)
                renderer.scale = 3.0
                renderer.proposedSize = ProposedViewSize(width: cardSize.width, height: cardSize.height)
                if let image = renderer.uiImage {
                    self.presentShare(items: [image], presenter: presenter, cleanupURL: nil)
                    return
                }
            }
            let hostingController = UIHostingController(rootView: card)
            hostingController.view.frame = CGRect(origin: CGPoint(), size: cardSize)
            hostingController.view.backgroundColor = UIColor.clear
            let window = UIWindow(frame: CGRect(origin: CGPoint(), size: cardSize))
            window.rootViewController = hostingController
            window.isHidden = false
            hostingController.view.setNeedsLayout()
            hostingController.view.layoutIfNeeded()
            let format = UIGraphicsImageRendererFormat()
            format.scale = 3.0
            format.opaque = false
            let renderer = UIGraphicsImageRenderer(size: cardSize, format: format)
            let image = renderer.image { context in
                hostingController.view.layer.render(in: context.cgContext)
            }
            window.isHidden = true
            self.presentShare(items: [image], presenter: presenter, cleanupURL: nil)
        }
    }

    func presentShareURL(_ url: URL) {
        guard let presenter else {
            return
        }
        self.presentShare(items: [url], presenter: presenter, cleanupURL: url)
    }

    private func presentShare(items: [Any], presenter: UIViewController, cleanupURL: URL?) {
        let activityController = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let popover = activityController.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 1.0, height: 1.0)
            popover.permittedArrowDirections = []
        }
        activityController.completionWithItemsHandler = { _, _, _, _ in
            if let cleanupURL {
                try? FileManager.default.removeItem(at: cleanupURL)
                let directory = cleanupURL.deletingPathExtension()
                try? FileManager.default.removeItem(at: directory)
            }
        }
        presenter.present(activityController, animated: true, completion: nil)
    }
}

public func analyticsChatsListController(context: AccountContext) -> ViewController {
    return AnalyticsChatsListViewController(context: context)
}

final class AnalyticsChatsListViewController: AnalyticsHostingViewController<AnalyticsChatsRootView> {
    private let coordinator: AnalyticsFlowCoordinator

    init(context: AccountContext) {
        let coordinator = AnalyticsFlowCoordinator(context: context)
        self.coordinator = coordinator
        super.init(rootView: AnalyticsChatsRootView(context: context, onClose: {
            coordinator.close()
        }, onSelect: { peerId, title in
            coordinator.openChat(peerId: peerId, title: title)
        }, onExport: {
            coordinator.openExport(peerId: nil, title: nil)
        }))
        coordinator.viewController = self
        coordinator.presenter = self.host
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.coordinator.viewController = self
        self.coordinator.presenter = self.host
    }
}

final class ChatAnalyticsDetailViewController: AnalyticsHostingViewController<ChatAnalyticsRootView> {
    private let coordinator: AnalyticsFlowCoordinator

    init(context: AccountContext, peerId: PeerId, peerTitle: String, coordinator: AnalyticsFlowCoordinator) {
        self.coordinator = coordinator
        super.init(rootView: ChatAnalyticsRootView(context: context, peerId: peerId, peerTitle: peerTitle, onClose: {
            coordinator.close()
        }, onShare: { stats in
            coordinator.shareCard(stats: stats, peerTitle: peerTitle)
        }, onExport: {
            coordinator.openExport(peerId: peerId, title: peerTitle)
        }))
        coordinator.presenter = self.host
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.coordinator.viewController = self
        self.coordinator.presenter = self.host
    }
}

final class AnalyticsExportViewController: AnalyticsHostingViewController<AnalyticsExportRootView> {
    private let coordinator: AnalyticsFlowCoordinator
    private let model: AnalyticsExportViewModel
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid

    init(context: AccountContext, presetPeerId: Int64?, presetTitle: String?, coordinator: AnalyticsFlowCoordinator) {
        let model = AnalyticsExportViewModel(presetPeerId: presetPeerId, presetTitle: presetTitle)
        self.coordinator = coordinator
        self.model = model
        super.init(rootView: AnalyticsExportRootView(context: context, model: model, onClose: {
            coordinator.close()
        }))
        coordinator.presenter = self.host
        model.onStarted = { [weak self] in
            self?.beginBackgroundExecution()
        }
        model.onStopped = { [weak self] in
            self?.endBackgroundExecution()
        }
        model.onFinished = { [weak self] url in
            self?.endBackgroundExecution()
            coordinator.presentShareURL(url)
        }
    }

    deinit {
        self.endBackgroundExecution()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if self.isMovingFromParent {
            self.model.cancel()
        }
    }

    private func beginBackgroundExecution() {
        guard self.backgroundTask == .invalid else {
            return
        }
        self.backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "HomGramAnalyticsExport", expirationHandler: { [weak self] in
            self?.endBackgroundExecution()
        })
    }

    private func endBackgroundExecution() {
        guard self.backgroundTask != .invalid else {
            return
        }
        let task = self.backgroundTask
        self.backgroundTask = .invalid
        UIApplication.shared.endBackgroundTask(task)
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.coordinator.viewController = self
        self.coordinator.presenter = self.host
    }
}
