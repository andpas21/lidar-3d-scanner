import SwiftUI
import RealityKit

/// Gestisce la cattura guidata (ObjectCaptureSession, usa il LiDAR per la scala)
/// e la ricostruzione del modello 3D sul dispositivo (PhotogrammetrySession).
@MainActor
@Observable
final class CaptureModel {
    enum Phase {
        case capturing
        case reconstructing(Double)
        case done
        case failed(String)
    }

    var phase: Phase = .capturing
    private(set) var session: ObjectCaptureSession?

    private let images: URL
    private let checkpoint: URL
    private let output: URL
    private var stateTask: Task<Void, Never>?
    private var reconstructionTask: Task<Void, Never>?

    init(images: URL, checkpoint: URL, output: URL) {
        self.images = images
        self.checkpoint = checkpoint
        self.output = output
    }

    func start() {
        guard session == nil, case .capturing = phase else { return }

        // Scansione interrotta ma con foto già scattate: ricostruisci direttamente.
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: images.path)) ?? []
        if existing.count >= 10 {
            reconstruct()
            return
        }
        try? FileManager.default.removeItem(at: images)
        try? FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: checkpoint, withIntermediateDirectories: true)

        let session = ObjectCaptureSession()
        var configuration = ObjectCaptureSession.Configuration()
        configuration.checkpointDirectory = checkpoint
        session.start(imagesDirectory: images, configuration: configuration)
        self.session = session

        stateTask = Task { [weak self] in
            for await state in session.stateUpdates {
                guard let self else { return }
                switch state {
                case .completed:
                    // Rilasciare la sessione di cattura prima della ricostruzione libera memoria.
                    self.session = nil
                    self.reconstruct()
                    return
                case .failed(let error):
                    self.session = nil
                    self.phase = .failed(error.localizedDescription)
                    return
                default:
                    break
                }
            }
        }
    }

    func cancel() {
        session?.cancel()
        session = nil
        stateTask?.cancel()
        reconstructionTask?.cancel()
    }

    private func reconstruct() {
        phase = .reconstructing(0)
        let images = images, checkpoint = checkpoint, output = output

        reconstructionTask = Task { [weak self] in
            do {
                var configuration = PhotogrammetrySession.Configuration()
                configuration.checkpointDirectory = checkpoint
                let photogrammetry = try PhotogrammetrySession(input: images, configuration: configuration)
                try photogrammetry.process(requests: [.modelFile(url: output, detail: .reduced)])

                for try await event in photogrammetry.outputs {
                    guard let self else { return }
                    if Task.isCancelled {
                        photogrammetry.cancel()
                        return
                    }
                    switch event {
                    case .requestProgress(_, let fraction):
                        self.phase = .reconstructing(fraction)
                    case .requestError(_, let error):
                        self.phase = .failed(error.localizedDescription)
                    case .processingComplete:
                        if FileManager.default.fileExists(atPath: output.path) {
                            self.phase = .done
                        } else if case .reconstructing = self.phase {
                            self.phase = .failed("Il modello non è stato generato.")
                        }
                    case .processingCancelled:
                        self.phase = .failed("Ricostruzione annullata.")
                    default:
                        break
                    }
                }
            } catch {
                self?.phase = .failed(error.localizedDescription)
            }
        }
    }
}

struct CaptureScreen: View {
    @Environment(ScanStore.self) private var store
    @State private var model: CaptureModel
    let scan: Scan
    /// true se il modello è stato creato
    let onClose: (Bool) -> Void

    init(scan: Scan, onClose: @escaping (Bool) -> Void) {
        self.scan = scan
        self.onClose = onClose
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let folder = docs.appendingPathComponent("Scans/\(scan.id.uuidString)", isDirectory: true)
        _model = State(initialValue: CaptureModel(
            images: folder.appendingPathComponent("Images", isDirectory: true),
            checkpoint: folder.appendingPathComponent("Checkpoint", isDirectory: true),
            output: folder.appendingPathComponent("model.usdz")
        ))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.phase {
            case .capturing:
                if let session = model.session {
                    ObjectCaptureView(session: session)
                        .ignoresSafeArea()
                    CaptureOverlay(session: session) {
                        model.cancel()
                        onClose(false)
                    }
                } else {
                    ProgressView().tint(.white)
                }

            case .reconstructing(let fraction):
                VStack(spacing: 20) {
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 60))
                        .symbolEffect(.pulse)
                    Text("Creazione del modello 3D…").font(.title3.bold())
                    ProgressView(value: fraction).frame(width: 240)
                    Text("\(Int(fraction * 100))%").monospacedDigit()
                    Text("Tieni l'app aperta. Può richiedere alcuni minuti.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button("Annulla", role: .cancel) {
                        model.cancel()
                        onClose(false)
                    }
                    .buttonStyle(.bordered)
                }
                .foregroundStyle(.white)
                .padding()

            case .done:
                ProgressView().tint(.white)
                    .onAppear {
                        store.removeCaptureData(scan)
                        onClose(true)
                    }

            case .failed(let message):
                VStack(spacing: 16) {
                    Image(systemName: "xmark.octagon").font(.system(size: 50)).foregroundStyle(.red)
                    Text("Scansione non riuscita").font(.title3.bold())
                    Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Chiudi") { onClose(false) }.buttonStyle(.borderedProminent)
                }
                .foregroundStyle(.white)
                .padding()
            }
        }
        .onAppear { model.start() }
        .statusBarHidden()
    }
}

/// Pulsanti sovrapposti alla vista di cattura, in base allo stato della sessione.
private struct CaptureOverlay: View {
    @ObservedObject var session: ObjectCaptureSession
    let onCancel: () -> Void

    var body: some View {
        VStack {
            HStack {
                Button("Annulla", action: onCancel)
                    .buttonStyle(.bordered)
                Spacer()
                if case .capturing = session.state {
                    Text("\(session.numberOfShotsTaken) foto")
                        .monospacedDigit()
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                }
            }
            .padding()

            Spacer()

            hint
                .font(.callout)
                .multilineTextAlignment(.center)
                .padding(10)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal)

            controls
                .padding(.bottom, 30)
                .padding(.top, 10)
        }
        .tint(.white)
    }

    @ViewBuilder private var hint: some View {
        switch session.state {
        case .ready:
            Text("Inquadra l'oggetto al centro dello schermo.")
        case .detecting:
            Text("Regola il riquadro attorno all'oggetto, poi avvia la cattura.")
        case .capturing:
            if session.userCompletedScanPass {
                Text("Giro completato! Fai un altro giro da un'altezza diversa, capovolgi l'oggetto oppure termina.")
            } else {
                Text("Muoviti lentamente attorno all'oggetto finché il cerchio è completo.")
            }
        case .finishing:
            Text("Salvataggio delle foto…")
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var controls: some View {
        switch session.state {
        case .ready:
            Button("Continua") { _ = session.startDetecting() }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        case .detecting:
            HStack(spacing: 16) {
                Button("Reimposta") { session.resetDetection() }
                    .buttonStyle(.bordered)
                Button("Avvia cattura") { session.startCapturing() }
                    .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        case .capturing:
            if session.userCompletedScanPass {
                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        Button("Nuovo giro") { session.beginNewScanPass() }
                        Button("Capovolgi") { session.beginNewScanPassAfterFlip() }
                    }
                    .buttonStyle(.bordered)
                    Button("Termina e crea modello") { session.finish() }
                        .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
            } else {
                Button("Termina") { session.finish() }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(session.numberOfShotsTaken < 10)
            }
        case .finishing:
            ProgressView()
        default:
            EmptyView()
        }
    }
}
