import SwiftUI

struct NowPlayingView: View {
    let player: PlaybackStore
    @Environment(\.dismiss) private var dismiss
    @State private var seekPosition: Double?

    var body: some View {
        ScrollView {
            if let track = player.currentTrack {
                VStack(alignment: .leading, spacing: 26) {
                    HStack {
                        Text("Now Playing")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button("Close player", systemImage: "chevron.down") { dismiss() }
                            .labelStyle(.iconOnly)
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .background(panel, in: Circle())
                    }
                    AlbumArtwork(artwork: track.artwork)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(track.displayTitle).font(.largeTitle.bold())
                        Text(track.displayArtist).font(.title3).foregroundStyle(quiet)
                    }
                    progress
                    controls
                }
                .frame(maxWidth: 430)
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .onChange(of: track.id) { seekPosition = nil }
            }
        }
        .background(ink.ignoresSafeArea())
        .buttonStyle(.plain)
    }

    private var progress: some View {
        VStack(spacing: 4) {
            Slider(
                value: Binding(
                    get: { seekPosition ?? player.elapsed },
                    set: { seekPosition = $0 }
                ),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if !editing, let position = seekPosition {
                        player.seek(to: position)
                        seekPosition = nil
                    }
                }
            )
            .tint(lime)
            .accessibilityLabel("Playback position")
            HStack {
                Text(timeLabel(seekPosition ?? player.elapsed))
                Spacer()
                Text(timeLabel(player.duration))
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(quiet)
        }
    }

    private var controls: some View {
        HStack {
            control("Shuffle", symbol: "shuffle", active: player.isShuffled, action: player.toggleShuffle)
            Spacer(minLength: 1)
            control("Previous track", symbol: "backward.fill", action: player.previous)
            Spacer(minLength: 1)
            Button {
                player.togglePlayback()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title.weight(.semibold))
                    .frame(width: 68, height: 68)
                    .foregroundStyle(ink)
                    .background(lime, in: Circle())
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Spacer(minLength: 1)
            control("Next track", symbol: "forward.fill", action: player.next)
            Spacer(minLength: 1)
            control("Repeat", symbol: player.repeatMode == .one ? "repeat.1" : "repeat",
                    active: player.repeatMode != .off, action: player.cycleRepeat)
        }
    }

    private func control(_ title: String, symbol: String, active: Bool = false,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(active ? lime : .white)
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(title)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func timeLabel(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }
}
