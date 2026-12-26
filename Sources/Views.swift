import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class ProgressModel: ObservableObject {
    @Published var name = ""
    @Published var value: Double?
    @Published var pending = 0
    var cancel: () -> Void = {}
}

struct ProgressContent: View {
    @ObservedObject var model: ProgressModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(model.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
            if let value = model.value { ProgressView(value: value) } else { ProgressView().progressViewStyle(.linear) }
            HStack {
                Text(status).font(.callout).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button("Cancelar", action: model.cancel).keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(width: 380)
    }

    private var status: String {
        let percent = model.value.map { "\(Int($0 * 100)) %" } ?? "Descomprimiendo…"
        return model.pending > 0 ? "\(percent) · faltan \(model.pending) más" : percent
    }
}

enum DefaultApp {
    static let rar = ["rar"]
    static let others = ["zip", "7z", "tar", "gz", "tgz", "bz2", "xz"]

    static func isDefault(_ extensions: [String]) -> Bool {
        extensions.compactMap { UTType(filenameExtension: $0) }.allSatisfy {
            NSWorkspace.shared.urlForApplication(toOpen: $0)?.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
        }
    }

    static func claim(_ extensions: [String]) async throws {
        for type in extensions.compactMap({ UTType(filenameExtension: $0) }) {
            try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
        }
    }
}

struct HomeContent: View {
    let open: ([URL]) -> Void
    @State private var targeted = false
    @State private var rarDefault = DefaultApp.isDefault(DefaultApp.rar)
    @State private var othersDefault = DefaultApp.isDefault(DefaultApp.others)
    @State private var error: String?

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 8) {
                Image(systemName: "archivebox").font(.system(size: 34)).foregroundStyle(.secondary)
                Text("Arrastra aquí un archivo comprimido")
                Button("Elegir archivo…", action: choose)
            }
            .frame(maxWidth: .infinity, minHeight: 150)
            .background(RoundedRectangle(cornerRadius: 10).fill(targeted ? Color.accentColor.opacity(0.15) : Color.primary.opacity(0.05)))
            .dropDestination(for: URL.self) { urls, _ in open(urls); return true } isTargeted: { targeted = $0 }

            row("Abrir los .rar con MiZip", done: rarDefault, DefaultApp.rar)
            row("Abrir también ZIP, 7Z y TAR", done: othersDefault, DefaultApp.others)
            if let error { Text(error).font(.callout).foregroundStyle(.red) }
        }
        .padding(16)
        .frame(width: 380)
    }

    private func row(_ title: String, done: Bool, _ extensions: [String]) -> some View {
        HStack {
            Text(title)
            Spacer()
            if done { Label("Activado", systemImage: "checkmark").foregroundStyle(.secondary) } else {
                Button("Activar") {
                    Task {
                        do { try await DefaultApp.claim(extensions); error = nil } catch { self.error = error.localizedDescription }
                        rarDefault = DefaultApp.isDefault(DefaultApp.rar)
                        othersDefault = DefaultApp.isDefault(DefaultApp.others)
                    }
                }
            }
        }
        .frame(height: 24)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = "Descomprimir"
        if panel.runModal() == .OK { open(panel.urls) }
    }
}
