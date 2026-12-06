import Foundation
import SceneKit
import simd

/// Converte un modello (USDZ, ecc.) in STL binario per la stampa 3D.
///
/// - Unità: millimetri (lo standard dei programmi di slicing come Cura, PrusaSlicer, Bambu Studio).
/// - Assi: il modello USDZ ha Y verso l'alto, l'STL viene ruotato con Z verso l'alto
///   e appoggiato sul piano (z minima = 0), centrato su X/Y.
enum STLExporter {
    enum ExportError: LocalizedError {
        case noTriangles
        var errorDescription: String? { "Il modello non contiene triangoli da esportare." }
    }

    /// Esporta il file e restituisce il numero di triangoli scritti.
    @discardableResult
    static func export(modelURL: URL, to destination: URL, scale: Float = 1000) throws -> Int {
        let scene = try SCNScene(url: modelURL, options: nil)
        var triangles: [SIMD3<Float>] = [] // 3 vertici per triangolo
        collect(node: scene.rootNode, into: &triangles)
        guard !triangles.isEmpty else { throw ExportError.noTriangles }

        // Y-up (metri) → Z-up (millimetri): (x, y, z) → (x, -z, y)
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for i in triangles.indices {
            let v = triangles[i]
            let p = SIMD3<Float>(v.x, -v.z, v.y) * scale
            triangles[i] = p
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        let offset = SIMD3<Float>((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, lo.z)

        let count = triangles.count / 3
        var data = Data(capacity: 84 + count * 50)
        var header = Data("LiDAR Scanner STL export (mm, Z-up)".utf8)
        header.count = 80
        data.append(header)
        append(UInt32(count), to: &data)

        for t in 0..<count {
            let a = triangles[t * 3] - offset
            let b = triangles[t * 3 + 1] - offset
            let c = triangles[t * 3 + 2] - offset
            let n = cross(b - a, c - a)
            let len = simd_length(n)
            append(len > 0 ? n / len : .zero, to: &data)
            append(a, to: &data)
            append(b, to: &data)
            append(c, to: &data)
            append(UInt16(0), to: &data)
        }

        try data.write(to: destination, options: .atomic)
        return count
    }

    // MARK: - Lettura geometria SceneKit

    private static func collect(node: SCNNode, into triangles: inout [SIMD3<Float>]) {
        if let geometry = node.geometry,
           let source = geometry.sources(for: .vertex).first {
            let transform = node.simdWorldTransform
            let vertices = readVertices(source).map { v -> SIMD3<Float> in
                let w = transform * SIMD4<Float>(v, 1)
                return SIMD3<Float>(w.x, w.y, w.z)
            }
            for element in geometry.elements {
                appendTriangles(of: element, vertices: vertices, into: &triangles)
            }
        }
        for child in node.childNodes {
            collect(node: child, into: &triangles)
        }
    }

    private static func readVertices(_ source: SCNGeometrySource) -> [SIMD3<Float>] {
        let count = source.vectorCount
        let stride = source.dataStride
        let offset = source.dataOffset
        let bpc = source.bytesPerComponent
        guard source.componentsPerVector >= 3, bpc == 4 || bpc == 8 else { return [] }

        var result: [SIMD3<Float>] = []
        result.reserveCapacity(count)
        source.data.withUnsafeBytes { raw in
            for i in 0..<count {
                let base = offset + i * stride
                guard base + bpc * 3 <= raw.count else { break }
                if bpc == 4 {
                    result.append(SIMD3<Float>(
                        raw.loadUnaligned(fromByteOffset: base, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: base + 4, as: Float.self),
                        raw.loadUnaligned(fromByteOffset: base + 8, as: Float.self)))
                } else {
                    result.append(SIMD3<Float>(
                        Float(raw.loadUnaligned(fromByteOffset: base, as: Double.self)),
                        Float(raw.loadUnaligned(fromByteOffset: base + 8, as: Double.self)),
                        Float(raw.loadUnaligned(fromByteOffset: base + 16, as: Double.self))))
                }
            }
        }
        return result
    }

    private static func appendTriangles(of element: SCNGeometryElement,
                                        vertices: [SIMD3<Float>],
                                        into triangles: inout [SIMD3<Float>]) {
        let indices = readIndices(element)
        func vertex(_ i: Int) -> SIMD3<Float>? {
            let index = indices.isEmpty ? i : (i < indices.count ? indices[i] : -1)
            return vertices.indices.contains(index) ? vertices[index] : nil
        }

        switch element.primitiveType {
        case .triangles:
            for t in 0..<element.primitiveCount {
                guard let a = vertex(t * 3), let b = vertex(t * 3 + 1), let c = vertex(t * 3 + 2) else { continue }
                triangles.append(contentsOf: [a, b, c])
            }
        case .triangleStrip:
            for t in 0..<element.primitiveCount {
                guard let a = vertex(t), let b = vertex(t + 1), let c = vertex(t + 2) else { continue }
                // Nelle strip l'ordine si alterna per mantenere la stessa orientazione
                triangles.append(contentsOf: t % 2 == 0 ? [a, b, c] : [b, a, c])
            }
        default:
            break // linee e punti non servono per la stampa
        }
    }

    private static func readIndices(_ element: SCNGeometryElement) -> [Int] {
        let bpi = element.bytesPerIndex
        guard !element.data.isEmpty, [1, 2, 4].contains(bpi) else { return [] }
        let count = element.data.count / bpi
        var result: [Int] = []
        result.reserveCapacity(count)
        element.data.withUnsafeBytes { raw in
            for i in 0..<count {
                switch bpi {
                case 1: result.append(Int(raw.load(fromByteOffset: i, as: UInt8.self)))
                case 2: result.append(Int(raw.loadUnaligned(fromByteOffset: i * 2, as: UInt16.self)))
                default: result.append(Int(raw.loadUnaligned(fromByteOffset: i * 4, as: UInt32.self)))
                }
            }
        }
        return result
    }

    // MARK: - Scrittura little-endian

    private static func append(_ v: SIMD3<Float>, to data: inout Data) {
        append(v.x.bitPattern, to: &data)
        append(v.y.bitPattern, to: &data)
        append(v.z.bitPattern, to: &data)
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }
}
