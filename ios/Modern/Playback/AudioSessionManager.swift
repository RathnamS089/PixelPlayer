import AVFoundation
import Foundation

/// Coordinates `AVAudioSession` configuration, background audio readiness, interruptions, and route changes.
@MainActor
public final class AudioSessionManager {
    public var onInterruptionBegan: (() -> Void)?
    public var onInterruptionEnded: ((_ shouldResume: Bool) -> Void)?
    public var onRouteUnavailable: (() -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var isConfigured = false

    public init() {}

    isolated deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Configures the audio session for background-capable playback and installs interruption/route observers.
    public func configure() throws {
        #if os(iOS) || os(tvOS) || os(visionOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        if !isConfigured {
            installObservers()
            isConfigured = true
        }
        #endif
    }

    /// Activates the playback audio session.
    public func activate() throws {
        #if os(iOS) || os(tvOS) || os(visionOS)
        if !isConfigured {
            try configure()
        }
        try AVAudioSession.sharedInstance().setActive(true, options: [])
        #endif
    }

    /// Deactivates the audio session and notifies other audio apps they may resume.
    public func deactivate() {
        #if os(iOS) || os(tvOS) || os(visionOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        #endif
    }

    /// Removes notification observers cleanly.
    public func tearDown() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        isConfigured = false
    }

    #if os(iOS) || os(tvOS) || os(visionOS)
    private func installObservers() {
        let center = NotificationCenter.default

        let inactiveObserver = center.addObserver(
            forName: AVAudioSession.didBecomeInactiveNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let context = notification.userInfo?[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext
            let isSystemDeactivation = (context?.source ?? .system) == .system
            Task { @MainActor [weak self] in
                guard let self, isSystemDeactivation else { return }
                self.onInterruptionBegan?()
            }
        }

        let resumptionObserver = center.addObserver(
            forName: AVAudioSession.resumptionRecommendationNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let context = notification.userInfo?[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext
            let shouldResume = context?.recommendation == .shouldResume
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.onInterruptionEnded?(shouldResume)
            }
        }

        let routeChangeObserver = center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            let reasonRaw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let reasonRaw,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw) else {
                    return
                }
                if reason == .oldDeviceUnavailable {
                    self.onRouteUnavailable?()
                }
            }
        }

        let resetObserver = center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard self != nil else { return }
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])
            }
        }

        observers = [inactiveObserver, resumptionObserver, routeChangeObserver, resetObserver]
    }
    #endif
}
