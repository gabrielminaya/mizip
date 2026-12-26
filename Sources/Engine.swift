import Foundation

enum ExtractError: Error, Equatable {
    case needsPassword
    case wrongPassword
    case cancelled
    case missingFirstVolume(String)
    case notWritable
    case failed(String)
}

/// Resolves names: which volume to open, and what to call the output folder.
enum ArchiveName {
    private static let tarSuffixes = [".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lzma", ".tar.z",
                                      ".tgz", ".tbz2", ".tbz", ".txz", ".tzst", ".taz"]

    static func isPlainTar(_ url: URL) -> Bool { url.pathExtension.lowercased() == "tar" }

    static func isCompressedTar(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        return tarSuffixes.contains { name.hasSuffix($0) }
    }

    /// Any volume of a split archive maps to the first one (part2.rar -> part1.rar, .r00 -> .rar, .002 -> .001).
    static func firstVolume(of url: URL) -> URL {
        let name = url.lastPathComponent
        let dir = url.deletingLastPathComponent()
        if let m = name.firstMatch(of: #/(?i)^(.*\.part)(\d+)(\.rar)$/#) {
            let digits = String(m.2)
            return dir.appendingPathComponent(m.1 + String(repeating: "0", count: digits.count - 1) + "1" + m.3)
        }
        if let m = name.firstMatch(of: #/(?i)^(.*)\.[r-z]\d\d$/#) {
            return dir.appendingPathComponent(m.1 + ".rar")
        }
        if let m = name.firstMatch(of: #/^(.*)\.\d{3}$/#) {
            return dir.appendingPathComponent(m.1 + ".001")
        }
        return url
    }

    static func folderName(for url: URL) -> String {
        let name = url.lastPathComponent
        if let m = name.firstMatch(of: #/(?i)^(.+)\.part\d+\.rar$/#) { return String(m.1) }
        if let m = name.firstMatch(of: #/(?i)^(.+)\.(7z|zip|rar)\.\d{3}$/#) { return String(m.1) }
        for suffix in tarSuffixes where name.lowercased().hasSuffix(suffix) && name.count > suffix.count {
            return String(name.dropLast(suffix.count))
        }
        let base = url.deletingPathExtension().lastPathComponent
        return base == name ? name + " (contenido)" : base
    }
}

/// Extracts one archive. `run` blocks, so call it off the main thread.
final class Extraction: @unchecked Sendable {
    private let archive: URL
    private let destination: URL
    private let sevenZip: URL
    private let onProgress: (Double) -> Void
    private let lock = NSLock()
    private var processes: [Process] = []
    private var cancelled = false

    init(archive: URL, destination: URL, sevenZip: URL, onProgress: @escaping (Double) -> Void = { _ in }) {
        self.archive = archive
        self.destination = destination
        self.sevenZip = sevenZip
        self.onProgress = onProgress
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            processes.filter(\.isRunning).forEach { $0.terminate() }
        }
    }

    private var isCancelled: Bool { lock.withLock { cancelled } }

    /// Returns the extracted file or folder.
    func run(password: String? = nil) throws -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: archive.path) else {
            throw ExtractError.missingFirstVolume(archive.lastPathComponent)
        }
        // Work in a hidden folder next to the result: nothing half-extracted is ever left
        // under a real name, and the final move is an instant rename.
        let work = destination.appendingPathComponent(".MiZip-\(UUID().uuidString)")
        do { try fm.createDirectory(at: work, withIntermediateDirectories: false) } catch { throw ExtractError.notWritable }
        defer { removeTree(work) }

        if ArchiveName.isPlainTar(archive) {
            try launch([tar(["-xpf", archive.path, "-C", work.path])])
        } else if ArchiveName.isCompressedTar(archive) {
            try launch([zip(["x", "-so", "-bsp2", "--", archive.path]), tar(["-xpf", "-", "-C", work.path])])
        } else {
            try launch([zip(["x", "-y", "-bb0", "-bso0", "-bsp1", "-xr!__MACOSX", "-o" + work.path, "--", archive.path])],
                       password: password)
        }
        if isCancelled { throw ExtractError.cancelled }

        copyQuarantine(to: work)
        let result = try publish(work)
        return result
    }

    // MARK: - Processes

    private func zip(_ args: [String]) -> Process { process(sevenZip, args) }
    private func tar(_ args: [String]) -> Process { process(URL(fileURLWithPath: "/usr/bin/bsdtar"), args) }

    private func process(_ url: URL, _ args: [String]) -> Process {
        let p = Process()
        p.executableURL = url
        p.arguments = args
        // Apps opened from Finder have no locale; without one, accented names break.
        p.environment = ["LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8", "PATH": "/usr/bin:/bin"]
        return p
    }

    /// Runs one process, or two joined by a pipe.
    private func launch(_ chain: [Process], password: String? = nil) throws {
        let input = Pipe()
        chain[0].standardInput = input
        if chain.count == 2 {
            let joint = Pipe()
            chain[0].standardOutput = joint
            chain[1].standardInput = joint
        }
        let output = Pipe()
        chain[chain.count - 1].standardOutput = output
        let errors = chain.map { p in let e = Pipe(); p.standardError = e; return e }

        try lock.withLock {
            if cancelled { throw ExtractError.cancelled }
            for p in chain {
                do { try p.run() } catch {
                    processes.forEach { $0.terminate() }
                    throw ExtractError.failed(error.localizedDescription)
                }
                processes.append(p)
            }
        }
        // The password goes through stdin so it never shows up in the process list.
        // Ignore SIGPIPE-style failures: the engine may exit before reading it.
        if let password { try? input.fileHandleForWriting.write(contentsOf: Data((password + "\n").utf8)) }
        try? input.fileHandleForWriting.close()

        let group = DispatchGroup()
        var texts = [String](repeating: "", count: errors.count)
        let textLock = NSLock()
        for (i, pipe) in ([output] + errors).enumerated() {
            DispatchQueue.global().async(group: group) { [self] in
                while case let data = pipe.fileHandleForReading.availableData, !data.isEmpty {
                    let chunk = String(decoding: data, as: UTF8.self)
                    if let m = chunk.matches(of: #/(\d{1,3})%/#).last, let v = Double(m.1) { onProgress(min(v, 100) / 100) }
                    if i > 0 { textLock.withLock { texts[i - 1] += chunk } }
                }
            }
        }
        group.wait()
        chain.forEach { $0.waitUntilExit() }
        if isCancelled { throw ExtractError.cancelled }
        guard chain.contains(where: { $0.terminationStatus != 0 }) else { return }

        let text = texts.joined(separator: "\n")
        if text.localizedCaseInsensitiveContains("wrong password") {
            throw password == nil ? ExtractError.needsPassword : ExtractError.wrongPassword
        }
        // With no password available the engine hits end-of-input at its prompt and "breaks".
        if password == nil, text.contains("Break signaled") { throw ExtractError.needsPassword }
        throw ExtractError.failed(Self.describe(text))
    }

    private static func describe(_ text: String) -> String {
        let known: [(String, String)] = [
            ("No space left", "No hay espacio suficiente en el disco."),
            ("Missing volume", "Falta una de las partes del archivo."),
            ("Unexpected end", "El archivo está incompleto. Puede que la descarga se cortara o que falte una parte."),
            ("Cannot open the file as", "El archivo está dañado o no es un formato compatible."),
            ("Unsupported Method", "Usa un método de compresión no compatible."),
            ("CRC Failed", "El archivo está dañado."),
            ("Data Error", "El archivo está dañado."),
            ("Headers Error", "El archivo está dañado o falta una parte."),
        ]
        if let hit = known.first(where: { text.localizedCaseInsensitiveContains($0.0) }) { return hit.1 }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.last { !$0.isEmpty && !$0.contains("%") } ?? "No se pudo descomprimir."
    }

    // MARK: - Result

    /// One item inside: it goes out as is. Several: they stay together in a folder named after the archive.
    private func publish(_ work: URL) throws -> URL {
        let fm = FileManager.default
        let items = try fm.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent != ".DS_Store" }
        guard !items.isEmpty else { throw ExtractError.failed("El archivo está vacío.") }
        let single = items.count == 1
        let source = single ? items[0] : work
        makeOwnerWritable(source)
        let name = single ? source.lastPathComponent : ArchiveName.folderName(for: archive)
        // moveItem never overwrites, so a name taken in the meantime just tries the next one.
        for n in 1...9999 {
            let target = destination.appendingPathComponent(n == 1 ? name : Self.numbered(name, n))
            if (try? fm.attributesOfItem(atPath: target.path)) != nil { continue }
            do {
                try fm.moveItem(at: source, to: target)
                return target
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw ExtractError.failed("Ya existen demasiadas copias de «\(name)».")
    }

    static func numbered(_ name: String, _ n: Int) -> String {
        let ns = name as NSString
        let ext = ns.pathExtension
        return ext.isEmpty ? "\(name) \(n)" : "\(ns.deletingPathExtension) \(n).\(ext)"
    }

    /// Files from a downloaded archive keep the "downloaded" mark, so Gatekeeper still checks them.
    private func copyQuarantine(to root: URL) {
        let key = "com.apple.quarantine"
        let size = getxattr(archive.path, key, nil, 0, 0, 0)
        guard size > 0 else { return }
        var value = [UInt8](repeating: 0, count: size)
        guard getxattr(archive.path, key, &value, size, 0, 0) == size else { return }
        guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in walker {
            if setxattr(url.path, key, value, size, 0, XATTR_NOFOLLOW) == 0 { continue }
            // Read-only files refuse new attributes: unlock, mark, restore.
            var info = stat()
            guard errno == EACCES, lstat(url.path, &info) == 0, info.st_mode & S_IFMT != S_IFLNK else { continue }
            chmod(url.path, info.st_mode | S_IWUSR)
            setxattr(url.path, key, value, size, 0, XATTR_NOFOLLOW)
            chmod(url.path, info.st_mode)
        }
    }

    private func makeOwnerWritable(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return }
        chmod(url.path, info.st_mode | S_IRWXU)
    }

    private func removeTree(_ root: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: root.path) else { return }
        if (try? fm.removeItem(at: root)) != nil { return }
        // Read-only folders block deletion of their contents.
        makeOwnerWritable(root)
        if let walker = fm.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let url as URL in walker { makeOwnerWritable(url) }
        }
        try? fm.removeItem(at: root)
    }
}
