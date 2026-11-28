import SwiftUI

@main
struct CommScannerApp: App {
    @StateObject private var audioManager: AudioPlayerManager
    @StateObject private var store: ScannerStore
    @StateObject private var webBridge: WebSessionBridge

    init() {
        let audio = AudioPlayerManager()
        let store = ScannerStore(audioManager: audio)
        let bridge = WebSessionBridge(store: store)
        _audioManager = StateObject(wrappedValue: audio)
        _store = StateObject(wrappedValue: store)
        _webBridge = StateObject(wrappedValue: bridge)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(audioManager)
                .environmentObject(webBridge)
                .preferredColorScheme(.dark)
        }
    }
}
