import AppKit
import CoreMotion
import Observation
import OSLog

/// Owns the app's single source of headphone motion.
///
/// Core Motion allows one update handler per manager, so a second caller of
/// `startDeviceMotionUpdates` would silently replace the first. Everything that
/// wants head motion goes through here instead: it states a `Demand`, and the
/// hub streams while any demand is active and fans samples out to subscribers.
@Observable
final class MotionHub {
    enum Demand: Hashable, CaseIterable {
        case posture, game, calibration, diagnostics

        /// Demands allowed to start motion before the user has answered the
        /// permission prompt. Starting is what shows the prompt, so only the
        /// screens that explain it may do so.
        var mayAskForAccess: Bool {
            self == .calibration || self == .diagnostics
        }
    }

    enum Connection: Equatable {
        case unknown, connected, disconnected
    }

    enum Stream: Equatable {
        /// Not streaming because nothing asked for motion, or it isn't possible.
        case idle
        /// Streaming, inside the warm-up window whose samples are discarded.
        case warmingUp
        case live
        /// Streaming, but no sample for longer than `stallInterval`.
        case stalled
    }

    /// Whether this Mac supports headphone motion at all (or simulated
    /// AirPods are on, in debug builds).
    var isSupported: Bool { isSimulating || hardwareSupported }
    private(set) var authorization: CMAuthorizationStatus
    private(set) var connection: Connection = .unknown
    private(set) var stream: Stream = .idle
    /// The latest error from Core Motion, for display.
    private(set) var lastError: String?
    /// Debug builds: samples come from `debugInject` instead of AirPods.
    private(set) var isSimulating = false

    var isLive: Bool { stream == .live }
    /// The user has allowed motion access. Only onboarding and re-centring
    /// may start motion before this, since starting is what shows the prompt.
    var isAuthorized: Bool { authorization == .authorized }
    var canStream: Bool {
        isSupported && authorization != .denied && authorization != .restricted
    }

    /// Samples older than this many seconds after a start are discarded:
    /// the first readings after (re)connecting jump around.
    @ObservationIgnored let warmUpInterval: TimeInterval = 0.5
    @ObservationIgnored let stallInterval: TimeInterval = 2

    @ObservationIgnored private let source: HeadphoneMotionSource
    @ObservationIgnored private let hardwareSupported: Bool
    /// False in tests and snapshot runs: starting real motion from a process
    /// macOS can't attribute a usage string to gets it terminated.
    @ObservationIgnored private let streamingEnabled: Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var demands: Set<Demand> = []
    @ObservationIgnored private var subscribers: [UUID: (HeadSample) -> Void] = [:]
    /// Whether this hub has updates running on `source`. Tracked here rather
    /// than read from Core Motion, so a start is never repeated or missed.
    @ObservationIgnored private(set) var isStreaming = false
    @ObservationIgnored private var startedAt: Date?
    @ObservationIgnored private(set) var lastSampleAt: Date?
    @ObservationIgnored private var watchdog: Timer?
    @ObservationIgnored private var eventHandlers: [UUID: (Event) -> Void] = [:]

    /// Lifecycle events, for the Sensor Lab and for consumers that reset state.
    enum Event: Equatable {
        case connected, disconnected, started, stopped, stalled, resumed
        case error(String)
    }

    /// - Parameters:
    ///   - source: Where motion comes from: AirPods through Core Motion, or a
    ///     fake in tests.
    ///   - streamingEnabled: False never starts the source.
    ///   - now: The clock used for warm-up and stall timing.
    init(
        source: HeadphoneMotionSource = CoreMotionHeadphones(),
        streamingEnabled: Bool = true,
        now: @escaping () -> Date = { .now }
    ) {
        self.source = source
        self.streamingEnabled = streamingEnabled
        self.now = now
        hardwareSupported = source.isDeviceMotionAvailable
        authorization = source.authorizationStatus()

        source.onConnectionChange = { [weak self] connected in
            if connected {
                self?.didConnect()
            } else {
                self?.didDisconnect()
            }
        }
        if hardwareSupported, streamingEnabled {
            source.startConnectionStatusUpdates()
        }
    }

    // MARK: Demand

    func setDemand(_ demand: Demand, active: Bool) {
        if active {
            demands.insert(demand)
        } else {
            demands.remove(demand)
        }
        reconcile()
    }

    func hasDemand(_ demand: Demand) -> Bool {
        demands.contains(demand)
    }

    /// Re-reads the authorization status, which the user can change in
    /// System Settings at any time.
    func refreshAuthorization() {
        guard !isSimulating else { return }
        updateAuthorization()
        reconcile()
    }

    // MARK: Subscribing

    /// Calls `handler` on the main actor for every live sample until the
    /// returned token is cancelled or released.
    func subscribe(_ handler: @escaping (HeadSample) -> Void) -> MotionSubscription {
        let id = UUID()
        subscribers[id] = handler
        return MotionSubscription { [weak self] in self?.subscribers[id] = nil }
    }

    func observeEvents(_ handler: @escaping (Event) -> Void) -> MotionSubscription {
        let id = UUID()
        eventHandlers[id] = handler
        return MotionSubscription { [weak self] in self?.eventHandlers[id] = nil }
    }

    // MARK: Streaming

    /// Whether the current demands should have motion running.
    var wantsStream: Bool {
        guard canStream, !demands.isEmpty else { return false }
        return isAuthorized || demands.contains(where: \.mayAskForAccess)
    }

    private func reconcile() {
        guard streamingEnabled, !isSimulating else { return }
        if wantsStream, !isStreaming {
            start()
        } else if !wantsStream, isStreaming {
            stop()
        }
    }

    private func start() {
        lastError = nil
        startedAt = now()
        lastSampleAt = nil
        stream = .warmingUp
        isStreaming = true
        source.startUpdates { [weak self] sample, errorMessage in
            self?.receive(sample, errorMessage: errorMessage)
        }
        startWatchdog()
        emit(.started)
    }

    private func stop() {
        stopSource()
        stream = .idle
        emit(.stopped)
    }

    /// Stops updates and the watchdog, without changing `stream`.
    private func stopSource() {
        if isStreaming {
            source.stopUpdates()
            isStreaming = false
        }
        watchdog?.invalidate()
        watchdog = nil
        startedAt = nil
    }

    /// Stops and starts again, which is the reliable way to pick motion back
    /// up after headphones reconnect.
    private func restart() {
        stopSource()
        if wantsStream {
            start()
        } else {
            stream = .idle
        }
    }

    private func receive(_ sample: HeadSample?, errorMessage: String?) {
        // Updates stopped after this was queued: drop it.
        guard isStreaming else { return }
        if let errorMessage {
            lastError = errorMessage
            updateAuthorization()
            emit(.error(errorMessage))
            if !wantsStream {
                stop()
            }
            return
        }
        guard let sample, let startedAt else { return }

        if authorization == .notDetermined {
            // The first sample means the user just allowed access.
            updateAuthorization()
        }
        let time = now()
        guard time.timeIntervalSince(startedAt) >= warmUpInterval else { return }

        lastSampleAt = time
        if stream != .live {
            let wasStalled = stream == .stalled
            stream = .live
            if wasStalled { emit(.resumed) }
        }
        for subscriber in subscribers.values {
            subscriber(sample)
        }
    }

    private func updateAuthorization() {
        // Observers are notified on every assignment, so only assign changes.
        let status = source.authorizationStatus()
        if status != authorization {
            authorization = status
        }
    }

    private func startWatchdog() {
        watchdog?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForStall() }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        watchdog = timer
    }

    /// Marks the stream stalled when samples stop arriving (AirPods taken
    /// out of the ears, out of range, or asleep). Runs every second.
    func checkForStall() {
        guard stream == .live, let lastSampleAt else { return }
        if now().timeIntervalSince(lastSampleAt) > stallInterval {
            stream = .stalled
            emit(.stalled)
        }
    }

    // MARK: Connection

    private func didConnect() {
        connection = .connected
        emit(.connected)
        guard streamingEnabled, !isSimulating else { return }
        // Headphones that reconnect (reseated, or back from an iPhone) need a
        // fresh start, and their first readings are discarded again.
        restart()
    }

    private func didDisconnect() {
        connection = .disconnected
        if stream != .idle {
            stream = .stalled
        }
        emit(.disconnected)
    }

    private func emit(_ event: Event) {
        Logger.motion.debug("Motion event: \(String(describing: event), privacy: .public)")
        for handler in eventHandlers.values {
            handler(event)
        }
    }
}

#if DEBUG
extension MotionHub {
    /// Pretends a pair of AirPods is connected and allowed, so the whole
    /// pipeline (posture, mood, nudges, games, calibration) can be tested and
    /// demonstrated without a headset. Real motion is stopped meanwhile.
    func debugStartSimulation() {
        guard !isSimulating else { return }
        stopSource()
        isSimulating = true
        authorization = .authorized
        connection = .connected
        stream = .live
        emit(.connected)
    }

    /// Delivers one simulated sample to every subscriber, as AirPods would.
    func debugInject(_ sample: HeadSample) {
        guard isSimulating else { return }
        lastSampleAt = now()
        if stream != .live {
            stream = .live
        }
        for subscriber in subscribers.values {
            subscriber(sample)
        }
    }

    /// Takes the simulated AirPods out: listeners see a disconnect.
    func debugStopSimulation() {
        guard isSimulating else { return }
        isSimulating = false
        authorization = source.authorizationStatus()
        connection = .disconnected
        stream = .idle
        emit(.disconnected)
        refreshAuthorization()
    }
}
#endif

// MARK: - Source

/// What `MotionHub` needs from the headphones. The app uses
/// `CoreMotionHeadphones`; tests use a fake that plays scripted sessions.
protocol HeadphoneMotionSource: AnyObject {
    var isDeviceMotionAvailable: Bool { get }
    func authorizationStatus() -> CMAuthorizationStatus
    /// Called on the main actor with `true` when headphones connect and
    /// `false` when they disconnect.
    var onConnectionChange: ((Bool) -> Void)? { get set }
    func startConnectionStatusUpdates()
    /// Calls `handler` on the main actor with each sample, or with an error
    /// message, until `stopUpdates()`.
    func startUpdates(_ handler: @escaping @MainActor (HeadSample?, String?) -> Void)
    func stopUpdates()
}

/// AirPods and Beats head motion through `CMHeadphoneMotionManager`. A thin
/// pass-through: all the logic lives in `MotionHub`, where it's tested.
final class CoreMotionHeadphones: HeadphoneMotionSource {
    var onConnectionChange: ((Bool) -> Void)?

    private let manager = CMHeadphoneMotionManager()
    private let delegateProxy = MotionDelegateProxy()

    init() {
        delegateProxy.onConnect = { [weak self] in self?.onConnectionChange?(true) }
        delegateProxy.onDisconnect = { [weak self] in self?.onConnectionChange?(false) }
        manager.delegate = delegateProxy
    }

    var isDeviceMotionAvailable: Bool { manager.isDeviceMotionAvailable }

    func authorizationStatus() -> CMAuthorizationStatus {
        CMHeadphoneMotionManager.authorizationStatus()
    }

    func startConnectionStatusUpdates() {
        manager.startConnectionStatusUpdates()
    }

    func startUpdates(_ handler: @escaping @MainActor (HeadSample?, String?) -> Void) {
        manager.startDeviceMotionUpdates(to: .main) { motion, error in
            // Copied here: CMDeviceMotion isn't Sendable.
            let sample = motion.map(HeadSample.init)
            let message = error.map { ($0 as NSError).localizedDescription }
            // Delivered on the main queue, so this is a check, not a hop.
            MainActor.assumeIsolated { handler(sample, message) }
        }
    }

    func stopUpdates() {
        manager.stopDeviceMotionUpdates()
    }
}

/// Cancels a `MotionHub` subscription when cancelled or released.
/// Owned by main-actor objects only, so it's always released on the main thread.
final class MotionSubscription {
    private var cancelAction: (@MainActor () -> Void)?

    init(_ cancel: @escaping @MainActor () -> Void) {
        cancelAction = cancel
    }

    func cancel() {
        cancelAction?()
        cancelAction = nil
    }

    deinit {
        if let cancelAction {
            MainActor.assumeIsolated { cancelAction() }
        }
    }
}

/// Receives Core Motion's delegate callbacks, which can arrive on any thread,
/// and forwards them to the main actor in order.
private nonisolated final class MotionDelegateProxy: NSObject, CMHeadphoneMotionManagerDelegate, @unchecked Sendable {
    // Set once on the main actor before the delegate is installed.
    var onConnect: (@MainActor () -> Void)?
    var onDisconnect: (@MainActor () -> Void)?

    func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { onConnect?() }
        }
    }

    func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { [self] in
            MainActor.assumeIsolated { onDisconnect?() }
        }
    }
}

extension Logger {
    static let motion = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PosturePet", category: "Motion")
    static let app = Logger(subsystem: Bundle.main.bundleIdentifier ?? "PosturePet", category: "App")
}
