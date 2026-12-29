import SwiftUI

struct NowPlayingView: View {
    let player: PlaybackStore
    @Environment(\.dismiss) private var dismiss
    @State private var seekPosition: Double?
    @State private var showingQueue = false

    var body: some View {
        ScrollView {
            if let track = player.currentTrack {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    AlbumArtwork(artwork: track.artwork, cornerRadius: 16)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(track.displayTitle).font(.title2.weight(.bold)).lineLimit(2)
                        Text(track.displayArtist).font(.subheadline).foregroundStyle(PixelColors.gold.opacity(0.76))
                    }
                    .padding(.top, 8)
                    progress(track)
                    transport
                    modes
                }
                .frame(maxWidth: 420)
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
                .onChange(of: track.id) { seekPosition = nil }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(PixelColors.player.ignoresSafeArea())
        .foregroundStyle(PixelColors.gold)
        .buttonStyle(.plain)
        .sheet(isPresented: $showingQueue) {
            queue
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            Button("Close player", systemImage: "chevron.down") { dismiss() }
                .labelStyle(.iconOnly)
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(PixelColors.playerControl, in: Circle())
            Text("Now Playing")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button("Queue", systemImage: "music.note.list") { showingQueue = true }
                .labelStyle(.iconOnly)
                .font(.headline)
                .frame(width: 48, height: 44)
                .background(PixelColors.playerControl, in: .rect(cornerRadius: 16))
        }
    }

    private func progress(_ track: Track) -> some View {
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
            .tint(PixelColors.gold)
            .accessibilityLabel("Playback position")
            HStack {
                Text((seekPosition ?? player.elapsed).playbackFormatted)
                Spacer()
                Text(track.fileExtension.uppercased())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(PixelColors.playerControl, in: Capsule())
                Spacer()
                Text(player.duration.playbackFormatted)
            }
            .font(.caption2.monospacedDigit().weight(.medium))
        }
    }

    private var transport: some View {
        HStack(spacing: 6) {
            transportButton("Previous track", symbol: "backward.end.fill", action: player.previous)
            transportButton(player.isPlaying ? "Pause" : "Play",
                            symbol: player.isPlaying ? "pause.fill" : "play.fill",
                            primary: true, action: player.togglePlayback)
            transportButton("Next track", symbol: "forward.end.fill", action: player.next)
        }
    }

    private func transportButton(_ label: String, symbol: String, primary: Bool = false,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font((primary ? Font.title : .title3).weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 68)
                .foregroundStyle(PixelColors.ink)
                .background(primary ? PixelColors.green : PixelColors.gold,
                            in: .rect(cornerRadius: primary ? 24 : 34))
        }
        .accessibilityLabel(label)
    }

    private var modes: some View {
        HStack(spacing: 5) {
            modeButton("Shuffle", symbol: "shuffle", active: player.isShuffled, action: player.toggleShuffle)
            modeButton(player.repeatMode.label, symbol: player.repeatMode.systemImageName,
                       active: player.repeatMode != .off, action: player.cycleRepeat)
        }
        .padding(5)
        .frame(maxWidth: 272)
        .background(PixelColors.ink, in: Capsule())
        .frame(maxWidth: .infinity)
    }

    private func modeButton(_ label: String, symbol: String, active: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(active ? PixelColors.ink : PixelColors.text)
                .background(active ? PixelColors.gold : PixelColors.surface, in: Capsule())
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var queue: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(player.queue.enumerated()), id: \.offset) { index, track in
                        Button {
                            player.playQueueEntry(at: index)
                            showingQueue = false
                        } label: {
                            HStack(spacing: 12) {
                                AlbumArtwork(artwork: track.artwork, cornerRadius: 9)
                                    .frame(width: 46)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(track.displayTitle).font(.headline)
                                    Text(track.displayArtist).font(.caption)
                                        .foregroundStyle(PixelColors.muted)
                                }
                                Spacer()
                                if player.currentIndex == index {
                                    Image(systemName: "waveform").foregroundStyle(PixelColors.gold)
                                }
                            }
                            .padding(10)
                            .background(PixelColors.surface, in: .rect(cornerRadius: 16))
                        }
                        .foregroundStyle(PixelColors.text)
                    }
                }
                .padding(16)
            }
            .background(PixelColors.ink.ignoresSafeArea())
            .navigationTitle("Queue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showingQueue = false }.tint(PixelColors.gold)
                }
            }
        }
    }
}
