# PixelPlayer for iOS 6.1.6

Native Objective-C companion to PixelPlayer, licensed under [GPL-3.0-or-later](../../LICENSE). This is a separate offline player with a circular queue, repeat-one, shuffle, seeking and background audio. The player displays embedded cover art when available. No recordings are distributed.

## Device

Use a Mac and Xcode with an armv7 iOS SDK and runtime support for iOS 6.1, for example Xcode 5.1.1. From this folder run `make`. The unsigned bundle is at `build/iphoneos/PixelPlayer.app`. For a stock device, use a matching provisioning profile, bundle identifier and Apple signing identity in a compatible Xcode environment. This build path requires an older toolchain and has not been tested here.

On Xcode 27.2, `./experimental.sh` builds `build/experimental/PixelPlayer-experimental.ipa` for evaluation on a device configured to run ad hoc signed applications. It compiles against current headers with a 6.1 deployment target, then links with a handwritten list of assumed system exports because the SDK no longer includes armv7 libraries. The linker marks the output as SDK 6.1 for legacy runtime behavior. The signature has SHA-1 and SHA-256 hashes and no provisioning profile. The package is **unverified on hardware**. Signature acceptance, symbol availability and playback need testing. It cannot be installed as-is on a stock device.

## Modern simulator smoke test

With a simulator already booted, replace `booted` with the device UUID if several are running.

```sh
make SDK=iphonesimulator
xcrun simctl install booted build/iphonesimulator/PixelPlayer.app
xcrun simctl launch booted org.pixelplayer.legacy
xcrun simctl get_app_container booted org.pixelplayer.legacy data
```

Copy local files into the printed container's Documents folder. On a device use iTunes File Sharing for PixelPlayer. Tap Rescan. Tap the track title in the mini-player to open Now Playing. Swipe left or right on the cover to skip tracks, or swipe down to return to the library. The player lists files by filename and searches nested folders for MP3, M4A, AAC, WAV, AIFF, AIF and CAF. Codec support depends on the device. Protected tracks and the system Music database are outside this version.

To check playback, add two short unprotected files, select one, pause, resume and seek. Check that Next wraps at the end, Prev returns to the other file and Repeat one restarts the current file. Remove both files and rescan to check the empty state.

For an optional simulator-only assertion test, use an isolated container containing exactly two silent WAV files longer than two seconds. Launch with `xcrun simctl launch --terminate-running-process booted org.pixelplayer.legacy -LegacySmokeTest`. The test checks discovery, play/pause, seeking, both queue boundaries and the repeat callback. A successful run leaves the first file playing on repeat.

For an automated run, execute `./smoke.sh SIMULATOR_UUID` with Python 3 installed. It uses a separate smoke app, generates two silent WAVs in its empty Documents directory and saves `build/legacy.png` on success. Remove the fixture app after testing with `xcrun simctl uninstall SIMULATOR_UUID org.pixelplayer.legacy.smoke`.
