# LiDAR 3D Scanner

App iOS (SwiftUI) per **scansionare oggetti in 3D** con il LiDAR dell'iPhone, **visualizzarli a schermo** e **misurarli**.

## Funzioni

- 📷 **Scansione guidata** con *Object Capture* di Apple: il LiDAR dà la scala reale, quindi le misure sono in centimetri veri.
- 🧊 **Ricostruzione del modello 3D sul telefono** (file `.usdz`), senza server.
- 🔄 **Visualizzatore 3D**: ruota, zooma e sposta il modello con le dita.
- 📏 **Dimensioni automatiche**: larghezza × altezza × profondità (ingombro) con riquadro visibile.
- 📐 **Misura punto-punto**: tocca due punti sul modello per vedere la distanza (e Δx/Δy/Δz).
- 🪄 **AR Quick Look**: posiziona il modello nella stanza a grandezza naturale.
- 📤 **Condividi / esporta** l'USDZ; i file sono anche nell'app *File* (cartella dell'app → `Scans`).
- 📥 **Importa** un USDZ esistente per visualizzarlo e misurarlo (funziona anche senza LiDAR).

## Requisiti

- iPhone/iPad **con LiDAR** (iPhone 12 Pro o successivi "Pro", iPad Pro 2020+) con **iOS 17+**
- Mac con **Xcode 15+** per installare l'app sul telefono

## Installazione sul tuo iPhone

```bash
brew install xcodegen
git clone https://github.com/andpas21/lidar-3d-scanner.git
cd lidar-3d-scanner
xcodegen generate
open LidarScanner.xcodeproj
```

In Xcode:
1. Seleziona il target **LidarScanner** → *Signing & Capabilities* → scegli il tuo **Team** (basta un Apple ID gratuito). Se serve, cambia il *Bundle Identifier*.
2. Collega l'iPhone, selezionalo come destinazione e premi **▶︎ Run**.
3. Sull'iPhone: *Impostazioni → Generali → VPN e gestione dispositivo* → autorizza il tuo profilo sviluppatore (solo la prima volta). Su iOS 16+ attiva anche la *Modalità sviluppatore*.

## Come fare una buona scansione

1. Metti l'oggetto su una superficie libera e ben illuminata, con spazio per girargli intorno.
2. Tocca **+** → inquadra l'oggetto → **Continua** → regola il riquadro → **Avvia cattura**.
3. Gira lentamente attorno all'oggetto finché il cerchio è completo. Per risultati migliori fai 2–3 giri ad altezze diverse (**Nuovo giro**) o **Capovolgi** l'oggetto per catturare il fondo.
4. **Termina e crea modello**: la ricostruzione richiede qualche minuto.
5. Si apre il visualizzatore con le dimensioni; tocca **Misura** e poi due punti sul modello.

> Oggetti trasparenti, riflettenti o molto sottili vengono ricostruiti male: è un limite della fotogrammetria.

## Struttura del codice

| File | Cosa fa |
|---|---|
| `LidarScanner/CaptureScreen.swift` | Cattura con `ObjectCaptureSession` e ricostruzione con `PhotogrammetrySession` |
| `LidarScanner/ModelScreen.swift` | Visualizzatore SceneKit, ingombro, misure, AR Quick Look |
| `LidarScanner/ScanStore.swift` | Salvataggio delle scansioni in `Documents/Scans/<id>/` |
| `LidarScanner/ContentView.swift` | Elenco scansioni, nuova scansione, importazione |
| `project.yml` | Definizione del progetto per [XcodeGen](https://github.com/yonaskolb/XcodeGen) |

La GitHub Action in `.github/workflows/build.yml` compila l'app a ogni push.
