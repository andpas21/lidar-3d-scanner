# LiDAR 3D Scanner

## 🌐 Webapp (senza Xcode)

**Apri da iPhone: https://andpas21.github.io/lidar-3d-scanner/**

Una versione web che funziona direttamente in Safari, senza installare nulla. In Safari tocca *Condividi → Aggiungi alla schermata Home* per usarla come un'app (funziona anche offline).

I browser non possono accedere al LiDAR, quindi la scansione si fa con un'app gratuita dall'App Store (es. *Scaniverse*, *3d Scanner App*, *Polycam*: modalità LiDAR per gli oggetti, modalità Stanza per gli ambienti). Si esporta il modello in GLB, OBJ, USDZ, STL o PLY e lo si apre nella webapp, che offre:

- visualizzatore 3D (ruota, zoom, sposta con le dita)
- dimensioni automatiche (larghezza × altezza × profondità) con riquadro d'ingombro
- misure punto-punto multiple, con Δx/Δy/Δz
- **calibrazione**: se il modello non è in scala, misuri un tratto noto e inserisci la lunghezza reale
- scelta delle unità del file (m, cm, mm, pollici) e rotazione per raddrizzare il modello
- esportazione **STL per la stampa 3D** (mm, Z in alto), GLB e USDZ
- vista **AR** a grandezza reale (AR Quick Look su iPhone/iPad)
- libreria dei modelli salvata sul dispositivo

Il codice è nella cartella [`docs/`](docs/) (HTML + JavaScript con [three.js](https://threejs.org), nessuna compilazione).

## 📱 App iOS nativa

App iOS (SwiftUI) per **scansionare oggetti e stanze in 3D** con il LiDAR dell'iPhone, **visualizzarli a schermo** e **misurarli**.

### Funzioni

- 📷 **Scansione guidata** con *Object Capture* di Apple: il LiDAR dà la scala reale, quindi le misure sono in centimetri veri.
- 🧊 **Ricostruzione del modello 3D sul telefono** (file `.usdz`), senza server.
- 🏠 **Scansione di stanze intere** con *RoomPlan*: pareti, porte, finestre e arredi riconosciuti automaticamente, con superficie del pavimento e misure di ogni elemento.
- 🖨️ **Esportazione STL per la stampa 3D**: in millimetri, asse Z verso l'alto e appoggiato sul piano, pronto per Cura, PrusaSlicer, Bambu Studio, ecc.
- 🔄 **Visualizzatore 3D**: ruota, zooma e sposta il modello con le dita.
- 📏 **Dimensioni automatiche**: larghezza × altezza × profondità (ingombro) con riquadro visibile.
- 📐 **Misura punto-punto**: tocca due punti sul modello per vedere la distanza (e Δx/Δy/Δz).
- 🪄 **AR Quick Look**: posiziona il modello nella stanza a grandezza naturale.
- 📤 **Condividi / esporta** in USDZ o STL; i file sono anche nell'app *File* (cartella dell'app → `Scans`).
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

## Come fare una buona scansione di un oggetto

1. Metti l'oggetto su una superficie libera e ben illuminata, con spazio per girargli intorno.
2. Tocca **+ → Scansiona oggetto** → inquadra l'oggetto → **Continua** → regola il riquadro → **Avvia cattura**.
3. Gira lentamente attorno all'oggetto finché il cerchio è completo. Per risultati migliori fai 2–3 giri ad altezze diverse (**Nuovo giro**) o **Capovolgi** l'oggetto per catturare il fondo.
4. **Termina e crea modello**: la ricostruzione richiede qualche minuto.
5. Si apre il visualizzatore con le dimensioni; tocca **Misura** e poi due punti sul modello.

## Scansione di una stanza

1. Tocca **+ → Scansiona stanza**.
2. Muoviti lentamente lungo il perimetro inquadrando pareti, porte, finestre e mobili (le linee bianche mostrano ciò che è stato riconosciuto).
3. Tocca **Fine**, controlla l'anteprima e poi **Salva stanza**.
4. Nel visualizzatore il pulsante 📋 mostra superficie e misure di pareti, porte, finestre e arredi; puoi anche misurare punto-punto.

## Stampa 3D

Dal visualizzatore tocca **Condividi → STL per stampa 3D** e salva il file in *File* o mandalo con AirDrop al computer.
L'STL è in millimetri in scala reale: per stampare un modellino ridotto imposta la scala nello slicer (es. 10% per una stanza in scala 1:10).
I modelli di Object Capture sono a superficie chiusa; se lo slicer segnala errori, riparali con la funzione "Ripara" dello slicer o con Meshmixer.

> Oggetti trasparenti, riflettenti o molto sottili vengono ricostruiti male: è un limite della fotogrammetria.

## Struttura del codice

| File | Cosa fa |
|---|---|
| `LidarScanner/CaptureScreen.swift` | Cattura con `ObjectCaptureSession` e ricostruzione con `PhotogrammetrySession` |
| `LidarScanner/RoomCaptureScreen.swift` | Scansione stanze con RoomPlan e riepilogo misure |
| `LidarScanner/ModelScreen.swift` | Visualizzatore SceneKit, ingombro, misure, AR Quick Look, dettagli stanza |
| `LidarScanner/STLExporter.swift` | Conversione del modello in STL binario |
| `LidarScanner/ScanStore.swift` | Salvataggio delle scansioni in `Documents/Scans/<id>/` |
| `LidarScanner/ContentView.swift` | Elenco scansioni, nuova scansione, importazione |
| `project.yml` | Definizione del progetto per [XcodeGen](https://github.com/yonaskolb/XcodeGen) |

La GitHub Action in `.github/workflows/build.yml` compila l'app a ogni push.
