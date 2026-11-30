import CoreMotion
import Foundation
import Testing
@testable import PosturePet

/// `MotionHub` over fake headphones: every path real AirPods can take
/// (permission, warm-up, stalls, taking them out, errors) runs through the
/// same code the app uses. Only the thin `CoreMotionHeadphones` pass-through
/// is left out.
@Suite(.serialized)
struct MotionHubTests {
    /// A hub, its fake headphones, and everything it reports.
    private final class Harness {
        let session: AirPodsSession
        var events: [MotionHub.Event] = []
        var received: [HeadSample] = []
        private var tokens: [MotionSubscription] = []

        init(status: CMAuthorizationStatus = .authorized, available: Bool = true) {
            session = AirPodsSession(status: status, available: available)
            tokens.append(hub.observeEvents { [unowned self] in events.append($0) })
            tokens.append(hub.subscribe { [unowned self] in received.append($0) })
        }

        var hub: MotionHub { session.hub }
        var headphones: FakeHeadphones { session.headphones }
        var clock: TestClock { session.clock }

        /// Moves past the warm-up and delivers one sample.
        func goLive() {
            clock.advance(hub.warmUpInterval + 0.01)
            session.hold(seconds: 0.04)
        }
    }

    // MARK: Demand

    @Test func nothingStreamsWithoutDemand() {
        let h = Harness()
        #expect(!h.headphones.isRunning)
        #expect(h.hub.stream == .idle)
        #expect(h.headphones.connectionUpdatesStarted, "Connection changes are watched from launch")
    }

    @Test func streamsWhileAnyDemandIsActive() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        h.hub.setDemand(.game, active: true)
        #expect(h.headphones.isRunning)
        #expect(h.headphones.startCount == 1, "One Core Motion stream, shared")
        #expect(h.hub.stream == .warmingUp)

        h.hub.setDemand(.posture, active: false)
        #expect(h.headphones.isRunning, "The game still wants it")
        h.hub.setDemand(.game, active: false)
        #expect(!h.headphones.isRunning)
        #expect(h.hub.stream == .idle)
        #expect(h.events == [.started, .stopped])
    }

    @Test func repeatedDemandDoesNotRestart() {
        let h = Harness()
        for _ in 0..<5 {
            h.hub.setDemand(.posture, active: true)
            h.hub.refreshAuthorization()
        }
        #expect(h.headphones.startCount == 1)
    }

    // MARK: Permission

    @Test func onlyCalibrationMayAskForAccess() {
        let h = Harness(status: .notDetermined)
        h.hub.setDemand(.posture, active: true)
        h.hub.setDemand(.game, active: true)
        #expect(!h.headphones.isRunning, "Starting shows the prompt, so posture and games never do")

        h.hub.setDemand(.calibration, active: true)
        #expect(h.headphones.isRunning, "Onboarding's AirPods step and Re-centre do")
    }

    @Test func allowingAccessIsPickedUpFromTheFirstSample() {
        let h = Harness(status: .notDetermined)
        h.hub.setDemand(.calibration, active: true)
        h.headphones.status = .authorized
        h.goLive()
        #expect(h.hub.isAuthorized)
        #expect(h.hub.isLive)
        #expect(h.received.count == 1)
    }

    @Test func refusingAccessStopsTheStream() {
        let h = Harness(status: .notDetermined)
        h.hub.setDemand(.calibration, active: true)
        h.headphones.status = .denied
        h.headphones.fail("Motion access denied")

        #expect(h.hub.authorization == .denied)
        #expect(h.hub.lastError == "Motion access denied")
        #expect(!h.headphones.isRunning)
        #expect(h.hub.stream == .idle)
        #expect(h.events == [.started, .error("Motion access denied"), .stopped])
    }

    @Test func deniedOrRestrictedNeverStreams() {
        for status in [CMAuthorizationStatus.denied, .restricted] {
            let h = Harness(status: status)
            for demand in MotionHub.Demand.allCases {
                h.hub.setDemand(demand, active: true)
            }
            #expect(!h.hub.canStream)
            #expect(h.headphones.startCount == 0)
        }
    }

    @Test func turningAccessOffInSystemSettingsStopsAndOnResumes() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        #expect(h.headphones.isRunning)

        h.headphones.status = .denied
        h.hub.refreshAuthorization()
        #expect(!h.headphones.isRunning)

        h.headphones.status = .authorized
        h.hub.refreshAuthorization()
        #expect(h.headphones.isRunning)
        #expect(h.headphones.startCount == 2)
    }

    @Test func aMacWithoutHeadphoneMotionNeverStreams() {
        let h = Harness(available: false)
        h.hub.setDemand(.calibration, active: true)
        #expect(!h.hub.isSupported)
        #expect(!h.headphones.isRunning)
        #expect(!h.headphones.connectionUpdatesStarted)
    }

    @Test func streamingDisabledNeverTouchesTheHeadphones() {
        let headphones = FakeHeadphones()
        let hub = MotionHub(source: headphones, streamingEnabled: false)
        hub.setDemand(.calibration, active: true)
        headphones.connect()
        #expect(headphones.startCount == 0)
        #expect(!headphones.connectionUpdatesStarted)
        #expect(hub.connection == .connected)
    }

    // MARK: Samples

    @Test func warmUpReadingsAreDropped() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        h.session.hold(seconds: h.hub.warmUpInterval - 0.05)
        #expect(h.received.isEmpty)
        #expect(h.hub.stream == .warmingUp)

        h.session.hold(seconds: 0.2)
        #expect(!h.received.isEmpty)
        #expect(h.hub.stream == .live)
    }

    @Test func samplesReachEverySubscriberUntilCancelled() {
        let h = Harness()
        var second = 0
        let token = h.hub.subscribe { _ in second += 1 }
        h.hub.setDemand(.posture, active: true)
        h.goLive()
        #expect(second == 1)

        token.cancel()
        h.session.hold(seconds: 0.2)
        #expect(second == 1)
        #expect(h.received.count > 1)
    }

    @Test func releasingASubscriptionCancelsIt() {
        let h = Harness()
        var count = 0
        var token: MotionSubscription? = h.hub.subscribe { _ in count += 1 }
        h.hub.setDemand(.posture, active: true)
        h.goLive()
        token = nil
        h.session.hold(seconds: 0.2)
        #expect(count == 1)
        _ = token
    }

    @Test func readingsQueuedAfterStoppingAreDropped() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        h.goLive()
        let count = h.received.count
        h.hub.setDemand(.posture, active: false)
        // A fake that keeps calling after stop: the hub ignores it.
        h.headphones.deliver(PhysicalHead.sample(at: 1))
        #expect(h.received.count == count)
    }

    @Test func aPassingErrorKeepsStreaming() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        h.goLive()
        h.headphones.fail("Temporary glitch")
        #expect(h.headphones.isRunning)
        #expect(h.hub.lastError == "Temporary glitch")
        h.session.hold(seconds: 0.1)
        #expect(h.hub.isLive)
    }

    // MARK: Stalls and connection

    @Test func silenceIsAStallAndSamplesResumeIt() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        h.goLive()

        h.clock.advance(h.hub.stallInterval - 0.5)
        h.hub.checkForStall()
        #expect(h.hub.isLive, "A short gap isn't a stall")

        h.clock.advance(1)
        h.hub.checkForStall()
        #expect(h.hub.stream == .stalled)
        #expect(h.events.last == .stalled)

        h.session.hold(seconds: 0.04)
        #expect(h.hub.isLive)
        #expect(h.events.last == .resumed)
    }

    @Test func takingAirPodsOutAndPuttingThemBack() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        h.goLive()

        h.headphones.disconnect()
        #expect(h.hub.connection == .disconnected)
        #expect(h.hub.stream == .stalled)
        #expect(h.events.last == .disconnected)

        let before = h.received.count
        h.headphones.connect()
        #expect(h.hub.connection == .connected)
        #expect(h.headphones.stopCount == 1 && h.headphones.startCount == 2, "Restarted fresh")
        #expect(h.hub.stream == .warmingUp)
        h.session.hold(seconds: 0.3)
        #expect(h.received.count == before, "New warm-up readings are dropped")
        h.session.hold(seconds: 0.4)
        #expect(h.hub.isLive)
    }

    @Test func connectingWithNothingToDoStaysIdle() {
        let h = Harness()
        h.headphones.connect()
        #expect(h.hub.connection == .connected)
        #expect(h.hub.stream == .idle)
        #expect(!h.headphones.isRunning)
        h.headphones.disconnect()
        #expect(h.hub.stream == .idle, "Nothing was streaming, so nothing stalls")
    }

    // MARK: Simulation

    #if DEBUG
    @Test func simulatedAirPodsTakeOverAndHandBack() {
        let h = Harness()
        h.hub.setDemand(.posture, active: true)
        h.goLive()

        h.hub.debugStartSimulation()
        #expect(!h.headphones.isRunning, "Real motion pauses")
        h.headphones.connect()
        #expect(h.headphones.startCount == 1, "and real AirPods connecting don't restart it")
        h.hub.debugInject(.synthetic(pitch: -10, roll: 0, timestamp: 1))
        #expect(h.received.last?.gravityPitch ?? 0 < -9)

        h.hub.debugStopSimulation()
        #expect(h.headphones.isRunning, "Real motion resumes for the demand")
        #expect(h.headphones.startCount == 2)
    }
    #endif

    // MARK: End to end

    /// The whole first-run path with AirPods, through the same code real
    /// AirPods drive: permission prompt, calibration, then a real slump.
    @Test func realAirPodsPathFromOnboardingToASlump() {
        let airPods = AirPodsSession(status: .notDetermined)
        defer { airPods.end() }
        let rig = TestRig(onboarded: false, motion: airPods.hub)
        defer { rig.cleanUp() }
        let engine = rig.engine!

        engine.tick()
        #expect(!airPods.headphones.isRunning, "No prompt before onboarding asks")

        // Onboarding's AirPods step starts motion; macOS asks; the user allows.
        engine.beginCalibration()
        #expect(airPods.headphones.isRunning)
        airPods.headphones.status = .authorized
        airPods.headphones.connect()
        airPods.hold(seconds: 3)
        #expect(airPods.hub.isAuthorized)
        #expect(engine.captureBaseline())
        engine.endCalibration()
        engine.completeOnboarding(name: "Mochi")
        #expect(airPods.hub.hasDemand(.posture))
        #expect(airPods.headphones.isRunning)

        airPods.hold(seconds: 3)
        #expect(engine.posture.state == .upright)

        // Looking up at a tall monitor is never a slump.
        airPods.hold(noseDown: -24, seconds: 150)
        #expect(engine.posture.state == .upright)

        // Head down at a laptop for over two minutes is.
        airPods.hold(noseDown: 26, rightEarDown: 6, seconds: 130)
        #expect(engine.posture.state == .slouching)
        #expect(engine.mood == .slumped)
        #expect(engine.pose.uprightness < 0.25)

        // Sitting back up recovers.
        airPods.hold(seconds: 6)
        #expect(engine.posture.state == .upright)

        // Taking the AirPods out forgets posture rather than guessing.
        airPods.headphones.disconnect()
        #expect(engine.posture.state == .unknown)
        airPods.headphones.connect()
        airPods.hold(seconds: 2)
        #expect(engine.posture.state == .upright)
    }
}
