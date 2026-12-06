import Foundation
import Observation

/// Una scansione salvata in Documents/Scans/<id>/
struct Scan: Identifiable, Codable, Hashable {
    let id: UUID
    var name: String
    let date: Date
}

@Observable
final class ScanStore {
    private(set) var scans: [Scan] = []

    private let fm = FileManager.default
    let root: URL

    init() {
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
        root = docs.appendingPathComponent("Scans", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    // MARK: - Percorsi

    func folder(for scan: Scan) -> URL { root.appendingPathComponent(scan.id.uuidString, isDirectory: true) }
    func imagesFolder(for scan: Scan) -> URL { folder(for: scan).appendingPathComponent("Images", isDirectory: true) }
    func checkpointFolder(for scan: Scan) -> URL { folder(for: scan).appendingPathComponent("Checkpoint", isDirectory: true) }
    func modelURL(for scan: Scan) -> URL { folder(for: scan).appendingPathComponent("model.usdz") }
    private func metaURL(for scan: Scan) -> URL { folder(for: scan).appendingPathComponent("meta.json") }

    func hasModel(_ scan: Scan) -> Bool { fm.fileExists(atPath: modelURL(for: scan).path) }

    // MARK: - Operazioni

    func reload() {
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        scans = dirs.compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent("meta.json")) else { return nil }
            return try? JSONDecoder().decode(Scan.self, from: data)
        }
        .sorted { $0.date > $1.date }
    }

    func createScan() throws -> Scan {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        let scan = Scan(id: UUID(), name: "Scansione \(formatter.string(from: Date()))", date: Date())
        try fm.createDirectory(at: imagesFolder(for: scan), withIntermediateDirectories: true)
        try fm.createDirectory(at: checkpointFolder(for: scan), withIntermediateDirectories: true)
        try save(scan)
        reload()
        return scan
    }

    /// Importa un file USDZ esterno (es. da File) per visualizzarlo e misurarlo.
    func importModel(from url: URL) throws -> Scan {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let scan = Scan(id: UUID(), name: url.deletingPathExtension().lastPathComponent, date: Date())
        try fm.createDirectory(at: folder(for: scan), withIntermediateDirectories: true)
        try fm.copyItem(at: url, to: modelURL(for: scan))
        try save(scan)
        reload()
        return scan
    }

    func rename(_ scan: Scan, to name: String) {
        var updated = scan
        updated.name = name
        try? save(updated)
        reload()
    }

    func delete(_ scan: Scan) {
        try? fm.removeItem(at: folder(for: scan))
        reload()
    }

    /// Libera spazio: le foto servono solo per la ricostruzione.
    func removeCaptureData(_ scan: Scan) {
        try? fm.removeItem(at: imagesFolder(for: scan))
        try? fm.removeItem(at: checkpointFolder(for: scan))
    }

    private func save(_ scan: Scan) throws {
        let data = try JSONEncoder().encode(scan)
        try data.write(to: metaURL(for: scan), options: .atomic)
    }
}
