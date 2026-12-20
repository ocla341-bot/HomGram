import Foundation
import UIKit
import SwiftUI
import UniformTypeIdentifiers
import AccountContext
import Display

public struct HomGramPluginsView: View {
    @ObservedObject private var engine = HomGramPluginEngine.shared
    @Environment(\.presentationMode) private var presentationMode
    @State private var alertText: String?
    @State private var isDropTargeted = false
    private let onClose: (() -> Void)?

    public init(onClose: (() -> Void)? = nil) {
        self.onClose = onClose
    }

    private func close() {
        if let onClose {
            onClose()
        } else {
            self.presentationMode.wrappedValue.dismiss()
        }
    }

    public var body: some View {
        ZStack {
            AnalyticsBackdrop()
            VStack(spacing: 0.0) {
                HStack {
                    AnalyticsGlassBackButton(action: { self.close() })
                    Spacer()
                }
                .padding(.horizontal, AnalyticsSpacing.m)
                .padding(.top, 48.0)

                Text("Плагины")
                    .font(AnalyticsTypography.display)
                    .foregroundColor(AnalyticsPalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AnalyticsSpacing.m)
                    .padding(.top, AnalyticsSpacing.xs)

                if self.engine.plugins.isEmpty {
                    VStack(spacing: AnalyticsSpacing.s) {
                        Spacer()
                        Image(systemName: "puzzlepiece.extension")
                            .font(.system(size: 36.0, weight: .regular))
                            .foregroundColor(AnalyticsPalette.textSecondary)
                        Text("Пока нет плагинов")
                            .font(AnalyticsTypography.headline)
                            .foregroundColor(AnalyticsPalette.textPrimary)
                        Text("Зажми файл .hgplugin или .js в «Файлах» и перетащи его сюда. Плагин добавится автоматически.")
                            .font(AnalyticsTypography.callout)
                            .foregroundColor(AnalyticsPalette.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2.0)
                            .padding(.horizontal, AnalyticsSpacing.xl)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(self.engine.plugins) { plugin in
                            VStack(alignment: .leading, spacing: AnalyticsSpacing.s) {
                                HStack {
                                    VStack(alignment: .leading, spacing: AnalyticsSpacing.xs) {
                                        Text(plugin.name)
                                            .font(AnalyticsTypography.headline)
                                            .foregroundColor(AnalyticsPalette.textPrimary)
                                        Text("v\(plugin.version) · \(plugin.author)")
                                            .font(AnalyticsTypography.caption)
                                            .foregroundColor(AnalyticsPalette.textSecondary)
                                    }
                                    Spacer()
                                    Toggle("", isOn: Binding(get: {
                                        return plugin.isEnabled
                                    }, set: { value in
                                        self.engine.setEnabled(pluginId: plugin.id, enabled: value)
                                    }))
                                    .labelsHidden()
                                    .toggleStyle(SwitchToggleStyle(tint: AnalyticsPalette.accent))
                                }
                                if !plugin.description.isEmpty {
                                    Text(plugin.description)
                                        .font(AnalyticsTypography.callout)
                                        .foregroundColor(AnalyticsPalette.textSecondary)
                                }
                            }
                            .padding(.horizontal, AnalyticsSpacing.m)
                            .padding(.vertical, 12.0)
                            .analyticsGlassSurface(cornerRadius: AnalyticsRadius.large, fallbackFill: AnalyticsPalette.cardTop, fallbackShadow: true)
                            .listRowInsets(EdgeInsets(top: 4.0, leading: AnalyticsSpacing.m, bottom: 4.0, trailing: AnalyticsSpacing.m))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive, action: {
                                    self.engine.deletePlugin(pluginId: plugin.id)
                                }) {
                                    Label("Удалить", systemImage: "trash")
                                }
                            }
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                if index < self.engine.plugins.count {
                                    self.engine.deletePlugin(pluginId: self.engine.plugins[index].id)
                                }
                            }
                        }
                    }
                    .listStyle(PlainListStyle())
                    .analyticsTransparentScrollBackground()
                    .frame(maxHeight: .infinity)
                }
            }
        }

        .alert(self.alertText ?? "", isPresented: Binding(get: {
            return self.alertText != nil
        }, set: { value in
            if !value { self.alertText = nil }
        })) {
            Button("OK", role: .cancel) {
            }
        }
        .onDrop(of: [UTType.item.identifier, UTType.data.identifier, UTType.content.identifier, UTType.fileURL.identifier], isTargeted: self.$isDropTargeted) { providers in
            var handled = false
            for provider in providers {
                guard provider.hasItemConformingToTypeIdentifier(UTType.item.identifier) || provider.hasItemConformingToTypeIdentifier(UTType.data.identifier) else {
                    continue
                }
                handled = true
                let typeIdentifier = provider.registeredTypeIdentifiers.first ?? UTType.data.identifier
                provider.loadFileRepresentation(forTypeIdentifier: typeIdentifier) { url, error in
                    guard let url else {
                        DispatchQueue.main.async {
                            self.alertText = error?.localizedDescription ?? "Не удалось прочитать файл"
                        }
                        return
                    }
                    let suggestedName = provider.suggestedName ?? url.lastPathComponent
                    let fileExtension = (suggestedName as NSString).pathExtension.lowercased()
                    guard fileExtension == "hgplugin" || fileExtension == "js" else {
                        DispatchQueue.main.async {
                            self.alertText = "Поддерживаются только .hgplugin и .js"
                        }
                        return
                    }
                    let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + fileExtension)
                    try? FileManager.default.copyItem(at: url, to: destination)
                    DispatchQueue.main.async {
                        self.importPlugin(url: destination)
                    }
                }
            }
            return handled
        }
    }

    private func importPlugin(url: URL) {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            try HomGramPluginEngine.shared.importPlugin(from: url)
            self.alertText = "Плагин добавлен. Включите его тумблером в списке."
        } catch {
            self.alertText = error.localizedDescription
        }
        DispatchQueue.main.async {
            self.isDropTargeted = false
        }
    }

}

final class HomGramPluginsBox {
    weak var controller: ViewController?
}

final class HomGramPluginsViewController: AnalyticsHostingViewController<HomGramPluginsView> {
    private let box: HomGramPluginsBox

    init(context: AccountContext) {
        let box = HomGramPluginsBox()
        self.box = box
        super.init(rootView: HomGramPluginsView(onClose: {
            box.controller?.navigationController?.popViewController(animated: true)
        }))
        box.controller = self
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

public func homgramPluginsController(context: AccountContext) -> ViewController {
    return HomGramPluginsViewController(context: context)
}
