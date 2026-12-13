import Foundation
import UIKit
import SwiftUI
import Postbox
import AccountContext
import TelegramCore
import SwiftSignalKit
import Display

public enum AnalyticsPalette {
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        return Color(uiColor: UIColor { traits in
            return traits.userInterfaceStyle == .dark ? dark : light
        })
    }

    public static let backgroundTop = adaptive(light: UIColor(rgb: 0xEFEFF4), dark: UIColor(rgb: 0x17212B))
    public static let backgroundBottom = adaptive(light: UIColor(rgb: 0xEFEFF4), dark: UIColor(rgb: 0x17212B))
    public static let cardTop = adaptive(light: UIColor(rgb: 0xFFFFFF), dark: UIColor(rgb: 0x232E3C))
    public static let cardBottom = adaptive(light: UIColor(rgb: 0xFFFFFF), dark: UIColor(rgb: 0x232E3C))
    public static var accent: Color {
        let hex = UserDefaults.standard.string(forKey: "homgram_accent_color_hex") ?? "#3390EC"
        return Color(uiColor: UIColor(homgramHex: hex))
    }
    public static let accentSecondary = Color(uiColor: UIColor(rgb: 0x5EB5F7))
    public static let positive = Color(uiColor: UIColor(rgb: 0x4DCD5E))
    public static let warm = Color(uiColor: UIColor(rgb: 0xFF9F0A))
    public static let textPrimary = adaptive(light: UIColor(rgb: 0x000000), dark: UIColor(rgb: 0xFFFFFF))
    public static let textSecondary = adaptive(light: UIColor(rgb: 0x8E8E93), dark: UIColor(rgb: 0x7D8E9E))
    public static let separator = adaptive(light: UIColor(rgb: 0xC8C7CC), dark: UIColor(rgb: 0x2F3B47))
    public static let searchFill = adaptive(light: UIColor(rgb: 0xE9E9EB), dark: UIColor(rgb: 0x1B2733))
    public static let navBackground = adaptive(light: UIColor(rgb: 0xF7F7F7), dark: UIColor(rgb: 0x1B2733))

    public static let cardGradient = LinearGradient(colors: [cardTop, cardBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    public static var accentGradient: LinearGradient {
        return LinearGradient(colors: [accent, accentSecondary], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    public static let backgroundGradient = LinearGradient(colors: [backgroundTop, backgroundBottom], startPoint: .top, endPoint: .bottom)
}

extension UIColor {
    convenience init(homgramHex: String) {
        let cleaned = homgramHex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255.0, green: CGFloat((value >> 8) & 0xFF) / 255.0, blue: CGFloat(value & 0xFF) / 255.0, alpha: 1.0)
    }
}

public enum AnalyticsUIFormat {    public static func duration(_ value: TimeInterval?) -> String {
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

struct AnalyticsGlassBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: self.action) {
            Image(systemName: "chevron.left")
                .font(.system(size: 18.0, weight: .semibold))
                .foregroundColor(AnalyticsPalette.textPrimary)
                .frame(width: 44.0, height: 44.0)
                .background {
                    if #available(iOS 26.0, *) {
                        Circle().fill(.ultraThinMaterial)
                    } else {
                        Circle().fill(AnalyticsPalette.cardTop)
                    }
                }
                .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.5))
                .contentShape(Circle())
        }
        .buttonStyle(PlainButtonStyle())
    }
}

struct AnalyticsNavigationBar: View {
    let title: String
    let onBack: () -> Void
    var rightIcon: String? = nil
    var onRight: (() -> Void)? = nil

    var body: some View {
        ZStack {
            Text(self.title)
                .font(.system(size: 17.0, weight: .semibold))
                .foregroundColor(AnalyticsPalette.textPrimary)
                .lineLimit(1)
                .padding(.horizontal, 64.0)
            HStack(spacing: 0.0) {
                Button(action: self.onBack) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18.0, weight: .semibold))
                        .foregroundColor(AnalyticsPalette.accent)
                        .frame(width: 44.0, height: 44.0)
                        .contentShape(Rectangle())
                }
                Spacer(minLength: 0.0)
                if let rightIcon, let onRight {
                    Button(action: onRight) {
                        Image(systemName: rightIcon)
                            .font(.system(size: 18.0, weight: .regular))
                            .foregroundColor(AnalyticsPalette.accent)
                            .frame(width: 44.0, height: 44.0)
                            .contentShape(Rectangle())
                    }
                }
            }
            .padding(.horizontal, 4.0)
        }
        .frame(height: 44.0)
        .padding(.top, 44.0)
        .background(AnalyticsPalette.navBackground)
        .overlay(
            Rectangle()
                .fill(AnalyticsPalette.separator)
                .frame(height: 0.5),
            alignment: .bottom
        )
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
