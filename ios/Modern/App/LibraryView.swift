import SwiftUI

struct LibraryView: View {
    private enum Destination: String, CaseIterable {
        case home = "Home", search = "Search", library = "Library"

        var icon: String {
            switch self {
            case .home: "house"
            case .search: "magnifyingglass"
            case .library: "square.stack"
            }
        }
    }

    private enum Category: String, CaseIterable {
        case songs = "Songs", albums = "Albums", artists = "Artists"

        func groupName(for track: Track) -> String {
            switch self {
            case .songs: track.displayTitle
            case .albums: track.displayAlbum
            case .artists: track.displayArtist
            }
        }
    }

    @State var player: PlaybackStore
    @State private var destination = Destination.library
    @State private var category = Category.songs
    @State private var selectedGroup: String?
    @State private var ascending = true
    @State private var importing = false
    @State private var showingPlayer = false
    @State private var search = ""
    @State private var pickerError: String?
    @State private var didLoad = false

    private var sortedTracks: [Track] {
        player.tracks.sorted {
            let order = $0.displayTitle.localizedStandardCompare($1.displayTitle)
            if order == .orderedSame { return $0.id.uuidString < $1.id.uuidString }
            return order == (ascending ? .orderedAscending : .orderedDescending)
        }
    }

    private var groupedTracks: [String: [Track]] {
        Dictionary(grouping: sortedTracks, by: category.groupName(for:))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                switch destination {
                case .home: home
                case .search: searchPage
                case .library: library
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
            .frame(maxWidth: 580)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .foregroundStyle(PixelColors.text)
        .buttonStyle(.plain)
        .background {
            LinearGradient(colors: [PixelColors.playerControl, PixelColors.ink, PixelColors.ink],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            await player.reloadLibrary()
            #if DEBUG
            await PlaybackSmokeFixture.installIfRequested(into: player)
            if ProcessInfo.processInfo.arguments.contains("--preview-now-playing"),
               let track = sortedTracks.first {
                player.play(track, in: sortedTracks)
                showingPlayer = true
            }
            #endif
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 6) {
                if let track = player.currentTrack { miniPlayer(track) }
                navigation
            }
            .frame(maxWidth: 580)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(PixelColors.ink)
        }
        .fullScreenCover(isPresented: $showingPlayer) {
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

    private var library: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                heading("Library")
                Spacer()
                if !player.tracks.isEmpty {
                    Button { importing = true } label: {
                        Image(systemName: "plus")
                            .font(.headline)
                            .frame(width: 46, height: 46)
                            .background(PixelColors.chip, in: Circle())
                    }
                    .disabled(player.isImporting)
                    .accessibilityLabel("Import audio")
                }
            }

            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Category.allCases, id: \.self) { item in
                        Button {
                            category = item
                            selectedGroup = nil
                        } label: {
                            Text(item.rawValue.uppercased())
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                                .foregroundStyle(category == item ? PixelColors.ink : PixelColors.text)
                                .background(category == item ? PixelColors.gold : PixelColors.ink, in: Capsule())
                        }
                        .accessibilityAddTraits(category == item ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)

            if player.tracks.isEmpty {
                emptyLibrary
            } else {
                libraryActions
                if let selectedGroup {
                    Button {
                        self.selectedGroup = nil
                    } label: {
                        Label(selectedGroup, systemImage: "chevron.left")
                            .font(.headline)
                            .foregroundStyle(PixelColors.gold)
                    }
                    let tracks = groupedTracks[selectedGroup] ?? []
                    songRows(tracks)
                } else if category == .songs {
                    songRows(sortedTracks)
                } else {
                    groups
                }
            }
        }
    }

    private var libraryActions: some View {
        HStack {
            Button {
                playShuffled(groupedTracks[selectedGroup ?? ""] ?? sortedTracks)
            } label: {
                Label("Shuffle", systemImage: "shuffle")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 17)
                    .frame(height: 44)
                    .foregroundStyle(PixelColors.green)
                    .background(PixelColors.greenSurface, in: Capsule())
            }
            Spacer()
            Button {
                ascending.toggle()
            } label: {
                Image(systemName: "line.3.horizontal.decrease")
                    .rotationEffect(ascending ? .zero : .degrees(180))
                    .frame(width: 44, height: 44)
                    .background(PixelColors.chip, in: Circle())
            }
            .accessibilityLabel("Sort by title")
            .accessibilityValue(ascending ? "Ascending" : "Descending")
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your\nMix")
                        .font(.system(size: 62, weight: .semibold, design: .rounded))
                        .tracking(-3)
                        .lineSpacing(-12)
                        .accessibilityAddTraits(.isHeader)
                    Text("Shuffle your local library")
                        .font(.subheadline)
                        .foregroundStyle(PixelColors.muted)
                }
                Spacer(minLength: 8)
                Button {
                    playShuffled(sortedTracks)
                } label: {
                    Image(systemName: "shuffle")
                        .font(.title2.weight(.semibold))
                        .frame(width: 72, height: 72)
                        .foregroundStyle(PixelColors.green)
                        .background(PixelColors.greenSurface, in: Circle())
                }
                .disabled(player.tracks.isEmpty)
                .accessibilityLabel("Play Your Mix")
            }
            .padding(.top, 30)
            if player.tracks.isEmpty {
                emptyLibrary
            } else {
                let featured = Array(sortedTracks.prefix(5))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                    ForEach(featured) { track in
                        Button {
                            player.play(track, in: sortedTracks)
                        } label: {
                            AlbumArtwork(artwork: track.artwork, cornerRadius: 27)
                        }
                        .accessibilityLabel(track.displayTitle)
                    }
                }
            }
        }
    }

    private var searchPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            heading("Search")
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField("Songs, albums or artists", text: $search)
                    .submitLabel(.search)
                if !search.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }
                        .labelStyle(.iconOnly)
                }
            }
            .padding(14)
            .background(PixelColors.surface, in: Capsule())

            if player.tracks.isEmpty {
                emptyLibrary
            } else {
                let tracks = search.isEmpty ? sortedTracks : sortedTracks.filter {
                    [$0.displayTitle, $0.displayArtist, $0.displayAlbum].contains {
                        $0.localizedCaseInsensitiveContains(search)
                    }
                }
                if tracks.isEmpty {
                    Text("No matching songs").foregroundStyle(PixelColors.muted)
                } else {
                    songRows(tracks)
                }
            }
        }
    }

    private var emptyLibrary: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note")
                .font(.largeTitle)
                .foregroundStyle(PixelColors.gold)
                .accessibilityHidden(true)
            Text("Your library is empty").font(.title3.weight(.semibold))
            Text("Import audio from Files to listen offline.")
                .font(.subheadline)
                .foregroundStyle(PixelColors.muted)
                .multilineTextAlignment(.center)
            Button {
                importing = true
            } label: {
                Label(player.isImporting ? "Importing audio…" : "Import audio", systemImage: "plus")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .frame(minHeight: 44)
                    .foregroundStyle(PixelColors.ink)
                    .background(PixelColors.gold, in: Capsule())
            }
            .disabled(player.isImporting)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(PixelColors.surface, in: .rect(cornerRadius: 26))
    }

    private var groups: some View {
        let grouped = groupedTracks
        let names = grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return LazyVStack(spacing: 7) {
            ForEach(names, id: \.self) { name in
                if let tracks = grouped[name], let first = tracks.first {
                    Button {
                        selectedGroup = name
                    } label: {
                        HStack(spacing: 13) {
                            AlbumArtwork(artwork: first.artwork, cornerRadius: 10)
                                .frame(width: 46)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("\(tracks.count) songs").font(.caption).foregroundStyle(PixelColors.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").accessibilityHidden(true)
                        }
                        .padding(10)
                        .background(PixelColors.surface, in: .rect(cornerRadius: 19))
                    }
                }
            }
        }
    }

    private func songRows(_ tracks: [Track]) -> some View {
        LazyVStack(spacing: 7) {
            ForEach(tracks) { track in
                let current = player.currentTrack?.id == track.id
                HStack(spacing: 0) {
                    Button {
                        player.play(track, in: tracks)
                    } label: {
                        HStack(spacing: 13) {
                            AlbumArtwork(artwork: track.artwork, cornerRadius: 10)
                                .frame(width: 46)
                            songText(track, highlighted: current)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("songRow")
                    Menu {
                        Button("Play next", systemImage: "text.insert") { player.playNext(track) }
                        Button("Add to queue", systemImage: "text.append") { player.appendToQueue(track) }
                    } label: {
                        Image(systemName: "ellipsis")
                            .rotationEffect(.degrees(90))
                            .font(.subheadline.weight(.bold))
                            .frame(width: 44, height: 44)
                            .background {
                                Circle().fill(PixelColors.chip).frame(width: 30, height: 30)
                            }
                    }
                    .accessibilityLabel("Options for \(track.displayTitle)")
                    .padding(.trailing, 6)
                }
                .background(current ? PixelColors.chip : PixelColors.surface, in: .rect(cornerRadius: 19))
            }
        }
    }

    private func songText(_ track: Track, highlighted: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(track.displayTitle)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(highlighted ? PixelColors.gold : PixelColors.text)
                .lineLimit(1)
            Text(track.displayArtist).font(.caption).foregroundStyle(PixelColors.muted).lineLimit(1)
        }
    }

    private func miniPlayer(_ track: Track) -> some View {
        HStack(spacing: 3) {
            Button {
                showingPlayer = true
            } label: {
                HStack(spacing: 10) {
                    AlbumArtwork(artwork: track.artwork, cornerRadius: 21).frame(width: 42)
                    songText(track, highlighted: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Now playing, \(track.displayTitle)")

            miniControl("Previous track", icon: "backward.end.fill", action: player.previous)
            miniControl(player.isPlaying ? "Pause" : "Play",
                        icon: player.isPlaying ? "pause.fill" : "play.fill",
                        primary: true, action: player.togglePlayback)
                .accessibilityIdentifier("miniPlayback")
            miniControl("Next track", icon: "forward.end.fill", action: player.next)
        }
        .padding(8)
        .background(PixelColors.player, in: .rect(cornerRadius: 22))
    }

    private func miniControl(_ label: String, icon: String, primary: Bool = false,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .frame(width: 42, height: 44)
                .background {
                    Circle().fill(primary ? PixelColors.gold : PixelColors.playerControl)
                        .frame(width: 36, height: 36)
                }
                .foregroundStyle(primary ? PixelColors.ink : PixelColors.gold)
        }
        .accessibilityLabel(label)
    }

    private var navigation: some View {
        HStack(spacing: 0) {
            ForEach(Destination.allCases, id: \.self) { item in
                Button {
                    destination = item
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .frame(width: 53, height: 29)
                            .background(destination == item ? PixelColors.chip : .clear, in: Capsule())
                        Text(item.rawValue).font(.caption2)
                    }
                    .foregroundStyle(destination == item ? PixelColors.gold : PixelColors.muted)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                }
                .accessibilityAddTraits(destination == item ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
        .background(PixelColors.surface, in: .rect(cornerRadius: 22))
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 42, weight: .semibold, design: .rounded))
            .tracking(-1.4)
            .foregroundStyle(PixelColors.gold)
            .accessibilityAddTraits(.isHeader)
    }

    private func playShuffled(_ tracks: [Track]) {
        guard let first = tracks.randomElement() else { return }
        player.setShuffle(true)
        player.play(first, in: tracks)
    }
}
