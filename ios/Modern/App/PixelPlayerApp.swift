import SwiftUI

@main
struct PixelPlayerApp: App {
    private let player: PlaybackStore

    init() {
        #if DEBUG
        if let testLibrary = ProcessInfo.processInfo.environment["PIXELPLAYER_TEST_LIBRARY"] {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(testLibrary)
            player = PlaybackStore(directoryURL: directory, isolatedForTesting: true)
            return
        }
        #endif
        player = PlaybackStore()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView(player: player)
                .preferredColorScheme(.dark)
        }
    }
}
