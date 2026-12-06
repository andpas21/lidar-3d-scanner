import SwiftUI
import SceneKit
import QuickLook

/// Visualizza il modello 3D, le sue dimensioni (ingombro) e permette di misurare tra due punti.
struct ModelScreen: View {
    let scan: Scan
    let url: URL

    @State private var loaded: LoadedModel?
    @State private var loadError: String?
    @State private var showBox = true
    @State private var measuring = false
    @State private var points: [SIMD3<Float>] = []
    @State private var arPreview = false

    var body: some View {
        ZStack {
            if let loaded {
                SceneViewer(model: loaded, showBox: showBox, measuring: measuring, points: $points)
                    .ignoresSafeArea(edges: .bottom)
                VStack {
                    DimensionsCard(size: loaded.size)
                        .padding(.top, 8)
                    Spacer()
                    measurementPanel
                }
                .padding()
            } else if let loadError {
                ContentUnavailableView("Impossibile aprire il modello", systemImage: "exclamationmark.triangle",
                                       description: Text(loadError))
            } else {
                ProgressView("Caricamento…")
            }
        }
        .navigationTitle(scan.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showBox.toggle() } label: {
                    Image(systemName: showBox ? "cube.transparent.fill" : "cube.transparent")
                }
                Button { arPreview = true } label: { Image(systemName: "arkit") }
                ShareLink(item: url)
            }
        }
        .fullScreenCover(isPresented: $arPreview) {
            QuickLookPreview(url: url) { arPreview = false }.ignoresSafeArea()
        }
        .task {
            do {
                loaded = try LoadedModel(url: url)
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private var measurementPanel: some View {
        VStack(spacing: 10) {
            if measuring {
                Group {
                    switch points.count {
                    case 0: Text("Tocca il primo punto sul modello")
                    case 1: Text("Tocca il secondo punto")
                    default:
                        let d = simd_distance(points[0], points[1])
                        VStack(spacing: 2) {
                            Text(formatLength(d)).font(.largeTitle.bold()).monospacedDigit()
                            let delta = abs(points[1] - points[0])
                            Text("Δx \(formatLength(delta.x))  Δy \(formatLength(delta.y))  Δz \(formatLength(delta.z))")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
            HStack {
                Button {
                    measuring.toggle()
                    points = []
                } label: {
                    Label(measuring ? "Fine misura" : "Misura", systemImage: "ruler")
                }
                .buttonStyle(.borderedProminent)
                if measuring && !points.isEmpty {
                    Button("Azzera") { points = [] }.buttonStyle(.bordered)
                }
            }
            .controlSize(.large)
        }
    }
}

// MARK: - Modello caricato

struct LoadedModel {
    let scene: SCNScene
    let min: SIMD3<Float>
    let max: SIMD3<Float>
    var size: SIMD3<Float> { max - min }

    init(url: URL) throws {
        scene = try SCNScene(url: url, options: nil)
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        scene.rootNode.enumerateHierarchy { node, _ in
            guard node.geometry != nil else { return }
            let (a, b) = node.boundingBox
            for x in [a.x, b.x] { for y in [a.y, b.y] { for z in [a.z, b.z] {
                let w = node.convertPosition(SCNVector3(x, y, z), to: nil)
                let v = SIMD3<Float>(Float(w.x), Float(w.y), Float(w.z))
                lo = simd_min(lo, v)
                hi = simd_max(hi, v)
            }}}
        }
        guard lo.x <= hi.x else {
            throw NSError(domain: "LidarScanner", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Il file non contiene geometria."])
        }
        min = lo
        max = hi
    }
}

// MARK: - Vista SceneKit

private let overlayCategory = 1 << 4
private let overlayName = "__overlay"

struct SceneViewer: UIViewRepresentable {
    let model: LoadedModel
    let showBox: Bool
    let measuring: Bool
    @Binding var points: [SIMD3<Float>]

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = model.scene
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.antialiasingMode = .multisampling4X
        view.backgroundColor = .systemGroupedBackground
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.target = SCNVector3((model.min + model.max) / 2)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        view.addGestureRecognizer(tap)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        context.coordinator.parent = self
        let root = model.scene.rootNode
        root.childNode(withName: overlayName, recursively: false)?.removeFromParentNode()

        let overlay = SCNNode()
        overlay.name = overlayName
        let diagonal = simd_length(model.size)
        let radius = CGFloat(max(diagonal * 0.008, 0.001))

        if showBox {
            overlay.addChildNode(boxNode(min: model.min, max: model.max))
        }
        for p in points {
            let sphere = SCNSphere(radius: radius)
            sphere.firstMaterial?.diffuse.contents = UIColor.systemYellow
            sphere.firstMaterial?.lightingModel = .constant
            let node = SCNNode(geometry: sphere)
            node.simdPosition = p
            overlay.addChildNode(node)
        }
        if points.count == 2 {
            overlay.addChildNode(lineNode(from: points[0], to: points[1], color: .systemYellow))
        }

        overlay.enumerateHierarchy { node, _ in
            node.categoryBitMask = overlayCategory
            node.renderingOrder = 100
            node.geometry?.firstMaterial?.readsFromDepthBuffer = false
        }
        root.addChildNode(overlay)
    }

    private func boxNode(min a: SIMD3<Float>, max b: SIMD3<Float>) -> SCNNode {
        let c: [SIMD3<Float>] = [
            [a.x, a.y, a.z], [b.x, a.y, a.z], [b.x, a.y, b.z], [a.x, a.y, b.z],
            [a.x, b.y, a.z], [b.x, b.y, a.z], [b.x, b.y, b.z], [a.x, b.y, b.z],
        ]
        let edges: [(Int, Int)] = [(0,1),(1,2),(2,3),(3,0),(4,5),(5,6),(6,7),(7,4),(0,4),(1,5),(2,6),(3,7)]
        let node = SCNNode()
        for (i, j) in edges {
            node.addChildNode(lineNode(from: c[i], to: c[j], color: .systemTeal))
        }
        return node
    }

    private func lineNode(from a: SIMD3<Float>, to b: SIMD3<Float>, color: UIColor) -> SCNNode {
        let source = SCNGeometrySource(vertices: [SCNVector3(a), SCNVector3(b)])
        let element = SCNGeometryElement(indices: [UInt16(0), 1], primitiveType: .line)
        let geometry = SCNGeometry(sources: [source], elements: [element])
        geometry.firstMaterial?.diffuse.contents = color
        geometry.firstMaterial?.lightingModel = .constant
        return SCNNode(geometry: geometry)
    }

    final class Coordinator: NSObject {
        var parent: SceneViewer
        init(_ parent: SceneViewer) { self.parent = parent }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard parent.measuring, let view = gesture.view as? SCNView else { return }
            let location = gesture.location(in: view)
            let hits = view.hitTest(location, options: [
                .searchMode: SCNHitTestSearchMode.closest.rawValue,
                .categoryBitMask: ~overlayCategory,
            ])
            guard let hit = hits.first else { return }
            let w = hit.worldCoordinates
            let p = SIMD3<Float>(Float(w.x), Float(w.y), Float(w.z))
            if parent.points.count >= 2 {
                parent.points = [p]
            } else {
                parent.points.append(p)
            }
        }
    }
}

// MARK: - Componenti

struct DimensionsCard: View {
    let size: SIMD3<Float>

    var body: some View {
        HStack(spacing: 18) {
            item("Larghezza", size.x, "arrow.left.and.right")
            item("Altezza", size.y, "arrow.up.and.down")
            item("Profondità", size.z, "arrow.up.left.and.arrow.down.right")
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private func item(_ title: String, _ value: Float, _ icon: String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: icon).font(.caption).foregroundStyle(.teal)
            Text(formatLength(value)).font(.headline).monospacedDigit()
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Le unità del modello sono metri (Object Capture usa il LiDAR per la scala reale).
func formatLength(_ meters: Float) -> String {
    if meters >= 1 { return String(format: "%.2f m", meters) }
    if meters >= 0.1 { return String(format: "%.1f cm", meters * 100) }
    return String(format: "%.0f mm", meters * 1000)
}

/// AR Quick Look: mostra il modello nella stanza a grandezza reale.
struct QuickLookPreview: UIViewControllerRepresentable {
    let url: URL
    let onClose: () -> Void

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        controller.navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { _ in onClose() }
        )
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}
