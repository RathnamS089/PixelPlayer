#if DEBUG
import Foundation

enum PlaybackSmokeFixture {
    @MainActor
    static func installIfRequested(into library: PlaybackStore) async {
        guard ProcessInfo.processInfo.arguments.contains("--seed-playback-test") else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let fixtures = [("Playback Check A", 12), ("Playback Check B", 16)]
            let urls = try fixtures.map { name, seconds in
                let url = folder.appendingPathComponent(name).appendingPathExtension("wav")
                try silence(seconds: seconds).write(to: url)
                return url
            }
            await library.importFiles(urls)
        } catch {
            assertionFailure("Unable to create test audio: \(error)")
        }
    }

    private static func silence(seconds: Int) -> Data {
        let sampleRate: UInt32 = 8_000
        let audioBytes = sampleRate * UInt32(seconds) * 2
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: "RIFF".utf8)
        append(audioBytes + 36)
        data.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(1)) // Mono
        append(sampleRate)
        append(sampleRate * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: "data".utf8)
        append(audioBytes)
        data.append(Data(count: Int(audioBytes)))
        return data
    }
}
#endif
