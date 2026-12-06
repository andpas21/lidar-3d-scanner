import SwiftUI
import RealityKit
import RoomPlan
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(ScanStore.self) private var store

    @State private var activeCapture: Scan?
    @State private var activeRoomCapture: Scan?
    @State private var path: [Scan] = []
    @State private var showImporter = false
    @State private var showUnsupported = false
    @State private var errorMessage: String?
    @State private var renaming: Scan?
    @State private var newName = ""

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.scans.isEmpty {
                    ContentUnavailableView {
                        Label("Nessuna scansione", systemImage: "cube.transparent")
                    } description: {
                        Text("Tocca + per scansionare un oggetto o una stanza con il LiDAR, oppure importa un file USDZ.")
                    }
                } else {
                    scanList
                }
            }
            .navigationTitle("Scansioni 3D")
            .navigationDestination(for: Scan.self) { scan in
                ModelScreen(scan: scan, url: store.modelURL(for: scan),
                            roomSummary: scan.isRoom ? store.roomSummary(for: scan) : nil)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showImporter = true } label: { Image(systemName: "square.and.arrow.down") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { startObjectScan() } label: { Label("Scansiona oggetto", systemImage: "cube") }
                        Button { startRoomScan() } label: { Label("Scansiona stanza", systemImage: "house") }
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
        }
        .fullScreenCover(item: $activeCapture) { scan in
            CaptureScreen(scan: scan) { finished in
                activeCapture = nil
                store.reload()
                if finished { path = [scan] }
            }
        }
        .fullScreenCover(item: $activeRoomCapture) { scan in
            RoomCaptureScreen(scan: scan) { saved in
                activeRoomCapture = nil
                store.reload()
                if saved { path = [scan] }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.usdz]) { result in
            do {
                let scan = try store.importModel(from: result.get())
                path = [scan]
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        .alert("Dispositivo non supportato", isPresented: $showUnsupported) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("La scansione richiede un iPhone o iPad con sensore LiDAR (es. iPhone 12 Pro o successivi) e iOS 17. Puoi comunque importare e misurare file USDZ.")
        }
        .alert("Errore", isPresented: .constant(errorMessage != nil)) {
            Button("OK", role: .cancel) { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
        .alert("Rinomina", isPresented: .constant(renaming != nil)) {
            TextField("Nome", text: $newName)
            Button("Annulla", role: .cancel) { renaming = nil }
            Button("Salva") {
                if let scan = renaming { store.rename(scan, to: newName) }
                renaming = nil
            }
        }
    }

    private var scanList: some View {
        List {
            ForEach(store.scans) { scan in
                let ready = store.hasModel(scan)
                Button {
                    if ready { path = [scan] } else { activeCapture = scan }
                } label: {
                    HStack {
                        Image(systemName: ready ? (scan.isRoom ? "house.fill" : "cube.fill") : "exclamationmark.triangle")
                            .font(.title2)
                            .foregroundStyle(ready ? Color.accentColor : .orange)
                            .frame(width: 36)
                        VStack(alignment: .leading) {
                            Text(scan.name).font(.headline)
                            Text(ready ? scan.date.formatted(date: .abbreviated, time: .shortened)
                                       : "Incompleta – tocca per riprendere")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .foregroundStyle(.primary)
                .swipeActions {
                    Button(role: .destructive) { store.delete(scan) } label: { Label("Elimina", systemImage: "trash") }
                    Button { newName = scan.name; renaming = scan } label: { Label("Rinomina", systemImage: "pencil") }
                }
            }
        }
    }

    private func startObjectScan() {
        guard ObjectCaptureSession.isSupported else {
            showUnsupported = true
            return
        }
        do {
            activeCapture = try store.createScan(kind: .object)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startRoomScan() {
        guard RoomCaptureSession.isSupported else {
            showUnsupported = true
            return
        }
        do {
            activeRoomCapture = try store.createScan(kind: .room)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
