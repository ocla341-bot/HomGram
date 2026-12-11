import Foundation
import UIKit
import SwiftUI
import Postbox
import AccountContext
import TelegramCore
import SwiftSignalKit

public enum AnalyticsPalette {
    public static let backgroundTop = Color(red: 0.043, green: 0.063, blue: 0.106)
    public static let backgroundBottom = Color(red: 0.075, green: 0.11, blue: 0.18)
    public static let cardTop = Color(red: 0.12, green: 0.16, blue: 0.25)
    public static let cardBottom = Color(red: 0.09, green: 0.12, blue: 0.19)
    public static let accent = Color(red: 0.35, green: 0.62, blue: 1.0)
    public static let accentSecondary = Color(red: 0.62, green: 0.4, blue: 0.98)
    public static let positive = Color(red: 0.31, green: 0.85, blue: 0.68)
    public static let warm = Color(red: 1.0, green: 0.62, blue: 0.35)
    public static let textPrimary = Color.white
    public static let textSecondary = Color(red: 0.62, green: 0.69, blue: 0.79)

    public static let cardGradient = LinearGradient(colors: [cardTop, cardBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    public static let accentGradient = LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)
    public static let backgroundGradient = LinearGradient(colors: [backgroundTop, backgroundBottom], startPoint: .top, endPoint: .bottom)
}

public enum AnalyticsUIFormat {
    public static func duration(_ value: TimeInterval?) -> String {
        guard let value, value.isFinite, value >= 0 else {
            return "—"
        }
        if value < 60 {
            return String(format: "%.0f сек", value)
        }
        if value < 3600 {
            let minutes = value / 60
            return String(format: "%.0f мин", minutes)
        }
        let hours = value / 3600
        if hours < 24 {
            return String(format: "%.1f ч", hours)
        }
        return String(format: "%.1f дн", hours / 24)
    }

    public static func date(_ value: Date?) -> String {
        guard let value else {
            return "—"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM yyyy"
        return formatter.string(from: value)
    }

    public static func dayMonth(_ value: Date?) -> String {
        guard let value else {
            return "—"
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: value)
    }

    public static func number(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 1
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    public static func megabytes(_ value: Int64) -> String {
        let mb = Double(value) / (1024.0 * 1024.0)
        if mb < 1.0 {
            return String(format: "%.0f КБ", max(1.0, mb * 1024.0))
        }
        if mb < 1024.0 {
            return String(format: "%.1f МБ", mb)
        }
        return String(format: "%.2f ГБ", mb / 1024.0)
    }

    public static func percent(_ value: Double) -> String {
        return String(format: "%.0f%%", value)
    }
}

public final class AnalyticsSummaryCache {
    public static let shared = AnalyticsSummaryCache()

    private let lock = NSLock()
    private var storage: [Int64: String] = [:]

    private init() {
    }

    public func store(peerId: Int64, summary: String) {
        self.lock.lock()
        self.storage[peerId] = summary
        self.lock.unlock()
    }

    public func summary(for peerId: Int64) -> String? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.storage[peerId]
    }
}

public struct AnalyticsGradientBackground: View {
    public init() {
    }

    public var body: some View {
        AnalyticsPalette.backgroundGradient.edgesIgnoringSafeArea(.all)
    }
}

public struct AnalyticsAvatarView: View {
    private let context: AccountContext
    private let peerId: PeerId
    private let representation: TelegramMediaImageRepresentation?
    private let title: String
    private let size: CGFloat

    @State private var image: UIImage?

    public init(context: AccountContext, peerId: PeerId, representation: TelegramMediaImageRepresentation?, title: String, size: CGFloat) {
        self.context = context
        self.peerId = peerId
        self.representation = representation
        self.title = title
        self.size = size
    }

    public var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: self.size, height: self.size)
                    .clipShape(Circle())
            } else {
                Circle()
                    .fill(AnalyticsPalette.accentGradient)
                    .frame(width: self.size, height: self.size)
                Text(self.initials)
                    .font(.system(size: self.size * 0.4, weight: .semibold))
                    .foregroundColor(.white)
            }
        }
        .frame(width: self.size, height: self.size)
        .onAppear {
            self.loadImage()
        }
    }

    private var initials: String {
        let components = self.title.split(separator: " ")
        var result = ""
        for component in components.prefix(2) {
            if let first = component.first {
                result.append(first)
            }
        }
        if result.isEmpty {
            return "?"
        }
        return result.uppercased()
    }

    private func loadImage() {
        guard self.image == nil else {
            return
        }
        let context = self.context
        let peerId = self.peerId
        let representation = self.representation
        let size = self.size
        DispatchQueue.global(qos: .userInitiated).async {
            guard let signal = AnalyticsData.avatarSignal(context: context, peerId: peerId, representation: representation, size: size) else {
                return
            }
            let _ = (signal |> take(1) |> deliverOnMainQueue).startStandalone(next: { value in
                self.image = value
            })
        }
    }
}
