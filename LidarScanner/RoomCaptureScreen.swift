import SwiftUI
import RoomPlan
import simd

/// Scansione di una stanza intera con RoomPlan (richiede LiDAR).
/// Il risultato è un modello USDZ parametrico (pareti, porte, finestre, mobili) in metri
/// più un riepilogo delle misure salvato in room.json.
struct RoomCaptureScreen: View {
    @Environment(ScanStore.self) private var store
    let scan: Scan
    /// true se la stanza è stata salvata
    let onClose: (Bool) -> Void

    @State private var isScanning = true
    @State private var result: CapturedRoom?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            RoomCaptureContainer(isScanning: $isScanning) { room, error in
                if let room {
                    result = room
                } else {
                    errorMessage = error?.localizedDescription ?? "Elaborazione della stanza non riuscita."
                }
            }
            .ignoresSafeArea()

            VStack {
                HStack {
                    Button("Annulla") { close(saved: false) }
                        .buttonStyle(.bordered)
                    Spacer()
                    if isScanning {
                        Button("Fine") { isScanning = false }
                            .buttonStyle(.borderedProminent)
                    }
                }
                .padding()

                Spacer()

                if isScanning {
                    Text("Muoviti lentamente lungo la stanza inquadrando pareti, porte, finestre e mobili. Tocca Fine quando hai coperto tutto.")
                        .font(.callout)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .padding()
                } else if result != nil {
                    Button { save() } label: {
                        Label("Salva stanza", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.bottom, 30)
                } else if errorMessage == nil {
                    ProgressView("Elaborazione…")
                        .padding()
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                        .padding(.bottom, 30)
                }
            }
            .tint(.white)
        }
        .statusBarHidden()
        .alert("Errore", isPresented: .constant(errorMessage != nil)) {
            Button("OK") { close(saved: false) }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func save() {
        guard let room = result else { return }
        do {
            try room.export(to: store.modelURL(for: scan), exportOptions: .parametric)
            try store.saveRoomSummary(RoomSummary(room), for: scan)
            close(saved: true)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func close(saved: Bool) {
        isScanning = false
        if !saved { store.delete(scan) }
        onClose(saved)
    }
}

// MARK: - Vista RoomPlan

private struct RoomCaptureContainer: UIViewRepresentable {
    @Binding var isScanning: Bool
    let onResult: (CapturedRoom?, Error?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onResult: onResult) }

    func makeUIView(context: Context) -> RoomCaptureView {
        let view = RoomCaptureView(frame: .zero)
        view.delegate = context.coordinator
        view.captureSession.run(configuration: RoomCaptureSession.Configuration())
        return view
    }

    func updateUIView(_ view: RoomCaptureView, context: Context) {
        context.coordinator.onResult = onResult
        if !isScanning && !context.coordinator.stopped {
            context.coordinator.stopped = true
            view.captureSession.stop()
        }
    }

    static func dismantleUIView(_ view: RoomCaptureView, coordinator: Coordinator) {
        if !coordinator.stopped {
            coordinator.stopped = true
            view.captureSession.stop()
        }
    }

    @objc(RoomCaptureCoordinator)
    final class Coordinator: NSObject, RoomCaptureViewDelegate {
        var onResult: (CapturedRoom?, Error?) -> Void
        var stopped = false

        init(onResult: @escaping (CapturedRoom?, Error?) -> Void) {
            self.onResult = onResult
        }

        // RoomCaptureViewDelegate eredita da NSCoding
        required init?(coder: NSCoder) { nil }
        func encode(with coder: NSCoder) {}

        func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
            true
        }

        func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
            onResult(error == nil ? processedResult : nil, error)
        }
    }
}

// MARK: - Riepilogo misure

extension RoomSummary {
    init(_ room: CapturedRoom) {
        func elements(_ surfaces: [CapturedRoom.Surface], name: String) -> [Element] {
            surfaces.enumerated().map { i, s in
                Element(name: "\(name) \(i + 1)", width: s.dimensions.x, height: s.dimensions.y, depth: s.dimensions.z)
            }
        }

        walls = elements(room.walls, name: "Parete")
        doors = elements(room.doors, name: "Porta")
        windows = elements(room.windows, name: "Finestra")
        openings = elements(room.openings, name: "Apertura")
        objects = room.objects.map { o in
            Element(name: Self.italianName(for: o.category),
                    width: o.dimensions.x, height: o.dimensions.y, depth: o.dimensions.z)
        }

        // Area del pavimento: somma delle aree dei poligoni (formula del vettore area, vale in 3D).
        let area = room.floors.reduce(Float(0)) { total, floor in
            let c = floor.polygonCorners
            if c.count >= 3 {
                var sum = SIMD3<Float>.zero
                for i in c.indices { sum += cross(c[i], c[(i + 1) % c.count]) }
                return total + simd_length(sum) / 2
            }
            return total + floor.dimensions.x * floor.dimensions.y
        }
        floorArea = area > 0 ? area : nil
    }

    private static func italianName(for category: CapturedRoom.Object.Category) -> String {
        let key = String(describing: category)
        let names: [String: String] = [
            "storage": "Mobile", "refrigerator": "Frigorifero", "stove": "Piano cottura",
            "bed": "Letto", "sink": "Lavandino", "washerDryer": "Lavatrice",
            "toilet": "WC", "bathtub": "Vasca", "oven": "Forno", "dishwasher": "Lavastoviglie",
            "table": "Tavolo", "sofa": "Divano", "chair": "Sedia", "fireplace": "Camino",
            "television": "TV", "stairs": "Scale",
        ]
        return names[key] ?? key.capitalized
    }
}
