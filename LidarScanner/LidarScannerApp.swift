import SwiftUI

@main
struct LidarScannerApp: App {
    @State private var store = ScanStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
        }
    }
}
