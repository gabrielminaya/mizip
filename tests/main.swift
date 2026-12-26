import Foundation

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let fixtures = root.appendingPathComponent("tests/fixtures"), engine = root.appendingPathComponent("vendor/7zz")
let fm = FileManager.default
let base = fm.temporaryDirectory.appendingPathComponent("mizip-tests-\(UUID().uuidString)")
var failures = 0

func check(_ name: String, _ ok: Bool, _ detail: Any = "") {
    print(ok ? "ok   " : "FAIL ", name, ok ? "" : detail)
    if !ok { failures += 1 }
}
/// Extracts a fixture in a fresh folder; returns the result and every entry in that folder.
func run(_ file: String, password: String? = nil, quarantine: Bool = false, times: Int = 1) -> (Result<URL, Error>, [String]) {
    let dir = base.appendingPathComponent(UUID().uuidString).appendingPathComponent("a/b")
    try! fm.createDirectory(at: dir, withIntermediateDirectories: true)
    var source = fixtures.appendingPathComponent(file)
    if quarantine {
        source = base.appendingPathComponent(UUID().uuidString + "-" + file)
        try! fm.copyItem(at: fixtures.appendingPathComponent(file), to: source)
        setxattr(source.path, "com.apple.quarantine", "0081;0;Test;", 12, 0, 0)
    }
    var result: Result<URL, Error>!
    for _ in 0..<times {
        result = Result { try Extraction(archive: ArchiveName.firstVolume(of: source), destination: dir, sevenZip: engine).run(password: password) }
    }
    return (result, try! fm.subpathsOfDirectory(atPath: dir.path).sorted())
}
func error(_ r: Result<URL, Error>) -> ExtractError? { if case .failure(let e) = r { return e as? ExtractError }; return nil }
let folder = ["Carpeta", "Carpeta/big.bin", "Carpeta/enlace", "Carpeta/sub", "Carpeta/sub/run.sh", "Carpeta/ñandú.txt"]
func same(_ a: [String], _ b: [String]) -> Bool { Set(a.map(\.precomposedStringWithCanonicalMapping)) == Set(b) }

for f in ["carpeta.rar", "partes.part1.rar", "partes.part3.rar", "z.zip", "t.tar", "t.tar.gz", "t.tar.xz", "t.tar.bz2"] {
    let (r, files) = run(f)
    check(f, same(files, folder), (r, files))
    if case .success(let url) = r {
        check("  permisos y symlink", fm.isExecutableFile(atPath: url.path + "/sub/run.sh") && (try? fm.destinationOfSymbolicLink(atPath: url.path + "/enlace")) != nil)
    }
}
var out = run("varios.rar"); check("varios -> carpeta", out.1 == ["varios", "varios/a.txt", "varios/b.txt"], out)
out = run("a.txt.gz"); check("gz suelto", out.1 == ["a.txt"], out)
out = run("mac.zip"); check("sin __MACOSX", out.1 == ["doc.txt"], out)
out = run("a.txt.gz", times: 3); check("no sobrescribe", out.1 == ["a 2.txt", "a 3.txt", "a.txt"], out)
for (f, pw) in [("clave.rar", "clavé"), ("clavehp.rar", "secreto"), ("clave.7z", "secreto")] {
    out = run(f); check("\(f) pide clave", error(out.0) == .needsPassword && out.1.isEmpty, out)
    out = run(f, password: "mala"); check("\(f) clave mala", error(out.0) == .wrongPassword && out.1.isEmpty, out)
    out = run(f, password: pw); check("\(f) clave buena", out.1 == ["a.txt"], out)
}
out = run("roto.rar"); if case .failed(let m)? = error(out.0) { check("roto: \(m)", out.1.isEmpty, out) } else { check("roto", false, out) }
out = run("noexiste.part2.rar"); check("falta parte 1", error(out.0) == .missingFirstVolume("noexiste.part1.rar"), out)
for f in ["malo.zip", "malo.tar"] {
    out = run(f)
    let escaped = (fm.enumerator(atPath: base.path)?.allObjects as? [String] ?? []).filter { $0.contains("escape") && !$0.contains("/a/b/") }
    check("\(f) no escapa", escaped.isEmpty, (escaped, out))
}
out = run("solo-lectura.tar", quarantine: true)
check("solo lectura", out.1 == ["ro", "ro/f"], out)
if case .success(let u) = out.0 { check("cuarentena", getxattr(u.path + "/f", "com.apple.quarantine", nil, 0, 0, 0) == 12) }
out = run("carpeta.rar"); if case .success(let u) = out.0 { check("sin cuarentena si no la había", getxattr(u.path + "/big.bin", "com.apple.quarantine", nil, 0, 0, 0) < 0) }

_ = try? Process.run(URL(fileURLWithPath: "/bin/chmod"), arguments: ["-R", "u+w", base.path]).waitUntilExit()
try? fm.removeItem(at: base)
print(failures == 0 ? "TODO OK" : "\(failures) FALLOS"); exit(failures == 0 ? 0 : 1)
