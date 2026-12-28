import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @State var player: PlaybackStore
    @State private var importing = false
    @State private var showingPlayer = false
    @State private var search = ""
    @State private var pickerError: String?
    @State private var didLoad = false

    private var visibleTracks: [Track] {
        guard !search.isEmpty else { return player.tracks }
        return player.tracks.filter {
            $0.title.localizedCaseInsensitiveContains(search) ||
            $0.artist.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    if player.tracks.isEmpty {
                        emptyLibrary
                    } else {
                        trackList
                    }
                }
                .frame(maxWidth: 600)
                .padding(.horizontal, 24)
                .padding(.top, 22)
                .padding(.bottom, 28)
                .frame(maxWidth: .infinity)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(ink.ignoresSafeArea())
        .task {
            guard !didLoad else { return }
            didLoad = true
            await player.reloadLibrary()
            #if DEBUG
            await PlaybackSmokeFixture.installIfRequested(into: player)
            #endif
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let track = player.currentTrack {
                miniPlayer(track)
                    .frame(maxWidth: 600)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(ink)
            }
        }
        .sheet(isPresented: $showingPlayer) {
            NowPlayingView(player: player)
        }
        .fileImporter(
            isPresented: $importing,
            allowedContentTypes: PlaybackStore.supportedPickerContentTypes,
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                Task {
                    let result = await player.importFiles(urls)
                    if !result.failedFiles.isEmpty {
                        pickerError = result.failedFiles.map { "\($0.fileName) — \($0.reason)" }
                            .joined(separator: "\n")
                    } else if result.imported.isEmpty, result.skippedDuplicates > 0 {
                        pickerError = "These files are already in your library."
                    }
                }
            case .failure(let error):
                pickerError = error.localizedDescription
            }
        }
        .alert("Audio Error", isPresented: Binding(
            get: { pickerError != nil || player.errorMessage != nil },
            set: { presenting in
                if !presenting {
                    pickerError = nil
                    player.clearError()
                }
            }
        )) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(pickerError ?? player.errorMessage ?? "")
        }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Label("PixelPlayer", systemImage: "waveform")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(lime)
                Text("Library")
                    .font(.system(size: 49, weight: .bold, design: .rounded))
                    .tracking(-2.5)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 12)
            if !player.tracks.isEmpty {
                Button { importing = true } label: {
                    Image(systemName: "plus")
                        .font(.title3.weight(.semibold))
                        .frame(width: 48, height: 48)
                        .background(lime, in: Circle())
                        .foregroundStyle(ink)
                }
                .buttonStyle(.plain)
                .disabled(player.isImporting)
                .accessibilityLabel("Import audio")
            }
        }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 22) {
            AlbumArtwork()
                .frame(maxWidth: 260)
            VStack(spacing: 8) {
                Text("Your library is empty")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Import audio from Files to listen offline.")
                    .font(.subheadline)
                    .foregroundStyle(quiet)
                    .multilineTextAlignment(.center)
            }
            Button {
                importing = true
            } label: {
                Label(player.isImporting ? "Importing audio…" : "Import audio", systemImage: "plus")
                    .font(.headline)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .foregroundStyle(ink)
                    .background(lime, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(player.isImporting)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(panel, in: .rect(cornerRadius: 32))
    }

    private var trackList: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField("Search songs or artists", text: $search)
                    .foregroundStyle(.white)
                    .submitLabel(.search)
                if !search.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly)
                }
            }
            .foregroundStyle(quiet)
            .padding(14)
            .background(panel, in: .rect(cornerRadius: 16))

            Text("Songs")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            if visibleTracks.isEmpty {
                Text("No matching songs").foregroundStyle(quiet)
            }
            LazyVStack(spacing: 8) {
                ForEach(visibleTracks) { track in
                    Button {
                        player.play(track)
                    } label: {
                        HStack(spacing: 13) {
                            AlbumArtwork(artwork: track.artwork, cornerRadius: 9)
                                .frame(width: 48, height: 48)
                            trackText(track)
                            Spacer()
                            Image(systemName: player.currentTrack?.id == track.id && player.isPlaying
                                  ? "waveform" : "play.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(lime)
                                .accessibilityHidden(true)
                        }
                        .padding(10)
                        .padding(.trailing, 7)
                        .background(panel, in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("songRow")
                }
            }
        }
    }

    private func trackText(_ track: Track) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(track.displayTitle).font(.headline).lineLimit(1)
            Text(track.displayArtist).font(.subheadline).foregroundStyle(quiet).lineLimit(1)
        }
    }

    private func miniPlayer(_ track: Track) -> some View {
        HStack(spacing: 10) {
            Button {
                showingPlayer = true
            } label: {
                HStack(spacing: 12) {
                    AlbumArtwork(artwork: track.artwork, cornerRadius: 9)
                        .frame(width: 42, height: 42)
                    trackText(track)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Now playing, \(track.displayTitle)")
            Button {
                player.togglePlayback()
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title3.weight(.semibold))
                    .frame(width: 46, height: 46)
                    .foregroundStyle(lime)
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            .accessibilityIdentifier("miniPlayback")
        }
        .buttonStyle(.plain)
        .padding(9)
        .background(panel, in: .rect(cornerRadius: 19))
        .overlay(alignment: .top) {
            if player.duration > 0 {
                GeometryReader { geometry in
                    Capsule()
                        .fill(lime)
                        .frame(width: geometry.size.width * min(max(player.elapsed / player.duration, 0), 1),
                               height: 2)
                }
                .frame(height: 2)
                .padding(.horizontal, 17)
                .accessibilityHidden(true)
            }
        }
    }
}
