import Foundation
import Observation

/// Una scansione salvata in Documents/Scans/<id>/
struct Scan: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case object, room }

    let id: UUID
    var name: String
    let date: Date
    /// nil nelle scansioni create prima dell'introduzione delle stanze (= oggetto)
    var kind: Kind?

    var isRoom: Bool { kind == .room }
}

/// Misure di una stanza ricavate da RoomPlan, salvate in room.json.
struct RoomSummary: Codable {
    struct Element: Codable, Identifiable {
        var id = UUID()
        let name: String
        /// larghezza, altezza, profondità in metri
        let width: Float
        let height: Float
        let depth: Float
    }

    var floorArea: Float?
    var walls: [Element]
    var doors: [Element]
    var windows: [Element]
    var openings: [Element]
    var objects: [Element]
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
    private func roomSummaryURL(for scan: Scan) -> URL { folder(for: scan).appendingPathComponent("room.json") }

    func roomSummary(for scan: Scan) -> RoomSummary? {
        guard let data = try? Data(contentsOf: roomSummaryURL(for: scan)) else { return nil }
        return try? JSONDecoder().decode(RoomSummary.self, from: data)
    }

    func saveRoomSummary(_ summary: RoomSummary, for scan: Scan) throws {
        try JSONEncoder().encode(summary).write(to: roomSummaryURL(for: scan), options: .atomic)
    }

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

    func createScan(kind: Scan.Kind) throws -> Scan {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        let prefix = kind == .room ? "Stanza" : "Oggetto"
        let scan = Scan(id: UUID(), name: "\(prefix) \(formatter.string(from: Date()))", date: Date(), kind: kind)
        try fm.createDirectory(at: folder(for: scan), withIntermediateDirectories: true)
        if kind == .object {
            try fm.createDirectory(at: imagesFolder(for: scan), withIntermediateDirectories: true)
            try fm.createDirectory(at: checkpointFolder(for: scan), withIntermediateDirectories: true)
        }
        try save(scan)
        reload()
        return scan
    }

    /// Importa un file USDZ esterno (es. da File) per visualizzarlo e misurarlo.
    func importModel(from url: URL) throws -> Scan {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let scan = Scan(id: UUID(), name: url.deletingPathExtension().lastPathComponent, date: Date(), kind: .object)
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
