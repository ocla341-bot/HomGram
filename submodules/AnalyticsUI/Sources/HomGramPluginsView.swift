import Foundation
import UIKit
import SwiftUI
import UniformTypeIdentifiers
import AccountContext
import Display

public struct HomGramPluginsView: View {
    @ObservedObject private var engine = HomGramPluginEngine.shared
    @Environment(\.presentationMode) private var presentationMode
    @State private var showImporter = false
    @State private var alertText: String?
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
            AnalyticsPalette.backgroundTop.edgesIgnoringSafeArea(.all)
            VStack(spacing: 0.0) {
                HStack {
                    AnalyticsGlassBackButton(action: { self.close() })
                    Spacer()
                    Button(action: { self.showImporter = true }) {
                        HStack(spacing: 6.0) {
                            Image(systemName: "square.and.arrow.down")
                            Text("Импорт")
                        }
                        .font(.system(size: 15.0, weight: .semibold))
                        .foregroundColor(AnalyticsPalette.accent)
                        .padding(.horizontal, 14.0)
                        .frame(height: 44.0)
                        .background {
                            if #available(iOS 26.0, *) {
                                Capsule().fill(.ultraThinMaterial)
                            } else {
                                Capsule().fill(AnalyticsPalette.cardTop)
                            }
                        }
                        .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.5))
                    }
                    .buttonStyle(PlainButtonStyle())
                }
                .padding(.horizontal, 16.0)
                .padding(.top, 50.0)

                Text("Плагины")
                    .font(.system(size: 34.0, weight: .bold))
                    .foregroundColor(AnalyticsPalette.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16.0)
                    .padding(.top, 4.0)

                if self.engine.plugins.isEmpty {
                    VStack(spacing: 10.0) {
                        Spacer()
                        Image(systemName: "puzzlepiece.extension")
                            .font(.system(size: 42.0))
                            .foregroundColor(AnalyticsPalette.textSecondary)
                        Text("Пока нет плагинов")
                            .font(.system(size: 17.0, weight: .semibold))
                            .foregroundColor(AnalyticsPalette.textPrimary)
                        Text("Нажми «Импорт» и выбери .hgplugin или .js из приложения «Файлы».")
                            .font(.system(size: 13.0))
                            .foregroundColor(AnalyticsPalette.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 30.0)
                        Spacer()
                    }
                } else {
                    List {
                        ForEach(self.engine.plugins) { plugin in
                            VStack(alignment: .leading, spacing: 6.0) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2.0) {
                                        Text(plugin.name)
                                            .font(.system(size: 17.0, weight: .semibold))
                                            .foregroundColor(AnalyticsPalette.textPrimary)
                                        Text("v\(plugin.version) · \(plugin.author)")
                                            .font(.system(size: 12.0))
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
                                        .font(.system(size: 13.0))
                                        .foregroundColor(AnalyticsPalette.textSecondary)
                                }
                            }
                            .padding(.vertical, 4.0)
                            .listRowBackground(AnalyticsPalette.cardTop)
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
                }
            }
        }
        .sheet(isPresented: self.$showImporter) {
            HomGramDocumentPicker(allowedTypes: HomGramPluginsView.allowedTypes, onPick: { url in
                self.showImporter = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    self.importPlugin(url: url)
                }
            }, onCancel: {
                self.showImporter = false
            })
        }
        .alert(self.alertText ?? "", isPresented: Binding(get: {
            return self.alertText != nil
        }, set: { value in
            if !value { self.alertText = nil }
        })) {
            Button("OK", role: .cancel) {
            }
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
            self.alertText = "Плагин успешно импортирован"
        } catch {
            self.alertText = error.localizedDescription
        }
    }

    private static var allowedTypes: [UTType] {
        var result: [UTType] = []
        if let hg = UTType(filenameExtension: "hgplugin") {
            result.append(hg)
        }
        if let js = UTType(filenameExtension: "js") {
            result.append(js)
        }
        if result.isEmpty {
            result.append(.data)
        }
        return result
    }
}

struct HomGramDocumentPicker: UIViewControllerRepresentable {
    let allowedTypes: [UTType]
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        return Coordinator(onPick: self.onPick, onCancel: self.onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: self.allowedTypes, asCopy: true)
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                self.onCancel()
                return
            }
            controller.dismiss(animated: true, completion: {
                self.onPick(url)
            })
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            controller.dismiss(animated: true, completion: {
                self.onCancel()
            })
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
