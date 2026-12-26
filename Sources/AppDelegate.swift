import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Opens, extracts and quits. Nothing stays running in the background.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var queue: [URL] = []
    private var working = false
    private var openedWithFiles = false
    private var current: Extraction?
    private let progress = ProgressModel()
    private var progressWindow: NSWindow?
    private var homeWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        progress.cancel = { [weak self] in self?.cancelAll() }
        // Files arrive as a separate event; give it a moment before assuming there are none.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
            if !openedWithFiles { showHome() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        openedWithFiles = true
        extract(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !working { showHome() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { current?.cancel() }

    // MARK: - Queue

    func extract(_ urls: [URL]) {
        // Selecting every part of a split archive must extract it once.
        for url in urls.filter(\.isFileURL).map(ArchiveName.firstVolume) where !queue.contains(url) {
            queue.append(url)
        }
        if !working { next() }
    }

    private func next() {
        guard !queue.isEmpty else {
            working = false
            progressWindow?.orderOut(nil)
            if homeWindow?.isVisible != true { NSApp.terminate(nil) }
            return
        }
        working = true
        let archive = queue.removeFirst()
        start(archive, in: archive.deletingLastPathComponent(), password: nil)
    }

    private func start(_ archive: URL, in folder: URL, password: String?) {
        progress.name = archive.lastPathComponent
        progress.value = nil
        progress.pending = queue.count
        let job = Extraction(archive: archive, destination: folder,
                             sevenZip: Bundle.main.url(forAuxiliaryExecutable: "7zz")!) { [weak self] value in
            DispatchQueue.main.async { self?.progress.value = value }
        }
        current = job
        // Small archives finish before this fires, so no window flashes.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            if let self, self.current === job { self.showProgress() }
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try job.run(password: password) }
            DispatchQueue.main.async { self.finish(archive, folder, result) }
        }
    }

    private func finish(_ archive: URL, _ folder: URL, _ result: Result<URL, Error>) {
        current = nil
        switch result {
        case .success:
            next()
        case .failure(let error):
            switch error as? ExtractError {
            case .cancelled:
                next()
            case .needsPassword, .wrongPassword:
                progressWindow?.orderOut(nil)
                if let password = askPassword(archive, retry: error as? ExtractError == .wrongPassword) {
                    start(archive, in: folder, password: password)
                } else { next() }
            case .notWritable:
                progressWindow?.orderOut(nil)
                if let other = askFolder(archive) { start(archive, in: other, password: nil) } else { next() }
            case .missingFirstVolume(let name):
                fail(archive, "Falta «\(name)». Todas las partes deben estar en la misma carpeta.")
            case .failed(let message):
                fail(archive, message)
            case nil:
                fail(archive, error.localizedDescription)
            }
        }
    }

    private func cancelAll() {
        queue.removeAll()
        current?.cancel()
    }

    // MARK: - Dialogs

    private func fail(_ archive: URL, _ message: String) {
        progressWindow?.orderOut(nil)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "No se pudo descomprimir «\(archive.lastPathComponent)»"
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
        next()
    }

    private func askPassword(_ archive: URL, retry: Bool) -> String? {
        let alert = NSAlert()
        alert.messageText = retry ? "Contraseña incorrecta" : "«\(archive.lastPathComponent)» tiene contraseña"
        alert.informativeText = retry ? "Vuelve a escribir la contraseña de «\(archive.lastPathComponent)»." : "Escríbela para descomprimirlo."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 230, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Descomprimir")
        alert.addButton(withTitle: "Cancelar")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn ? field.stringValue : nil
    }

    private func askFolder(_ archive: URL) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Descomprimir aquí"
        panel.message = "MiZip no puede escribir en la carpeta de «\(archive.lastPathComponent)». Elige otra."
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: - Windows

    private func showProgress() {
        if progressWindow == nil { progressWindow = makeWindow(ProgressContent(model: progress), closable: false) }
        progressWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showHome() {
        if homeWindow == nil {
            homeWindow = makeWindow(HomeContent(open: { [weak self] in self?.extract($0) }), closable: true)
            homeWindow?.delegate = self
        }
        homeWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        if !working { NSApp.terminate(nil) }
    }

    private func makeWindow(_ view: some View, closable: Bool) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = closable ? [.titled, .closable] : [.titled]
        window.title = "MiZip"
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
