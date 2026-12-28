# PixelPlayer for iOS

This GPLv3 fork adds two native offline players alongside the upstream Android app.

| Target | Build | Audio library |
| --- | --- | --- |
| iOS 27 | SwiftUI, Xcode 27 and XcodeGen | Import local audio through Files |
| iOS 6.1.6 | Objective-C, UIKit and an SDK/toolchain with ARMv7 support | Copy local audio through iTunes File Sharing, then tap Rescan |

## iOS 27

From the repository root:

```sh
xcodegen generate --spec ios/Modern/project.yml
open ios/Modern/PixelPlayer.xcodeproj
```

Select the **PixelPlayer** scheme and an iOS 27 simulator, then run. Use **Import audio** to choose files or a folder. Tap a song to play it and tap the bottom player to open Now Playing. The app stores a copy of imported files in its own library. For a physical device, select it and set a signing team in the app target.

To run the simulator tests:

```sh
xcodebuild test -project ios/Modern/PixelPlayer.xcodeproj -scheme PixelPlayer \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

The smoke tests generate silent WAV fixtures in an isolated test library. The fixture code is available in debug builds.

## iOS 6.1.6

See [the legacy build instructions](Legacy/README.md) for the ARMv7 build and simulator preview.

## Graphify

Create or refresh the local repository knowledge graph:

```sh
uv tool install graphifyy
graphify codex install --project
graphify update .
graphify query "How do the iOS players import and play local audio?"
```

The generated graph and HTML are in `graphify-out/`. The AST update runs locally. Repeat it after source changes.

## Port scope

The iOS targets cover local file playback. Upstream Android features such as Navidrome, Jellyfin, internet radio, synced lyrics and advanced DSP are outside the current port.
