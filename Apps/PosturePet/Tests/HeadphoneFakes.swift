import CoreMotion
import Foundation
import simd
@testable import PosturePet

// MARK: - A head in the world

/// What AirPods on a real head report, worked out from first principles and
/// independent of the app's `HeadFrame` formulas: the AirPods' axes (x to the
/// right ear, y out of the nose, z out of the crown) are rotated with the
/// head in world space, and gravity is read off them.
nonisolated enum PhysicalHead {
    /// - Parameters:
    ///   - noseDown: Degrees the nose drops (looking down); negative looks up.
    ///   - rightEarDown: Degrees the right ear drops toward the right
    ///     shoulder; negative tilts left.
    ///   - turnLeft: Degrees the head turns left; gravity ignores it.
    static func gravity(noseDown: Double = 0, rightEarDown: Double = 0, turnLeft: Double = 0) -> SIMD3<Double> {
        let toRadians = Double.pi / 180
        // Tilting turns about the nose axis, nodding about the ear axis,
        // turning about the vertical.
        let tilt = simd_quatd(angle: rightEarDown * toRadians, axis: [0, 1, 0])
        let nod = simd_quatd(angle: -noseDown * toRadians, axis: [1, 0, 0])
        let turn = simd_quatd(angle: turnLeft * toRadians, axis: [0, 0, 1])
        let head = turn * nod * tilt

        let worldDown = SIMD3<Double>(0, 0, -1)
        let rightEar = head.act([1, 0, 0])
        let nose = head.act([0, 1, 0])
        let crown = head.act([0, 0, 1])
        return SIMD3(simd_dot(worldDown, rightEar), simd_dot(worldDown, nose), simd_dot(worldDown, crown))
    }

    static func sample(
        noseDown: Double = 0,
        rightEarDown: Double = 0,
        at time: TimeInterval,
        sensor: HeadSample.Sensor = .left
    ) -> HeadSample {
        HeadSample(
            timestamp: time,
            gravity: gravity(noseDown: noseDown, rightEarDown: rightEarDown),
            rotationRate: .zero,
            attitude: .zero,
            sensor: sensor
        )
    }
}

/// Core Motion's attitude model: `R = Rz(yaw) · Rx(pitch) · Ry(roll)` with
/// right-handed rotations, and gravity is world-down seen from the device,
/// `Rᵀ · (0, 0, −1)`. Built from matrices so it doesn't share code with
/// `HeadFrame.gravity`.
nonisolated enum CoreMotionModel {
    static func gravity(pitch: Double, roll: Double, yaw: Double) -> SIMD3<Double> {
        let rx = double3x3(rows: [
            [1, 0, 0],
            [0, cos(pitch), -sin(pitch)],
            [0, sin(pitch), cos(pitch)],
        ])
        let ry = double3x3(rows: [
            [cos(roll), 0, sin(roll)],
            [0, 1, 0],
            [-sin(roll), 0, cos(roll)],
        ])
        let rz = double3x3(rows: [
            [cos(yaw), -sin(yaw), 0],
            [sin(yaw), cos(yaw), 0],
            [0, 0, 1],
        ])
        let attitude = rz * rx * ry
        return attitude.transpose * SIMD3(0, 0, -1)
    }
}

// MARK: - Fake headphones

/// The hub's clock, moved by hand.
final class TestClock {
    var now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}

/// Stands in for `CMHeadphoneMotionManager`: tests connect and disconnect
/// it, change the permission, and deliver samples or errors.
final class FakeHeadphones: HeadphoneMotionSource {
    var isDeviceMotionAvailable: Bool
    var status: CMAuthorizationStatus
    var onConnectionChange: ((Bool) -> Void)?

    private(set) var connectionUpdatesStarted = false
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private var handler: (@MainActor (HeadSample?, String?) -> Void)?

    init(available: Bool = true, status: CMAuthorizationStatus = .authorized) {
        isDeviceMotionAvailable = available
        self.status = status
    }

    var isRunning: Bool { handler != nil }

    func authorizationStatus() -> CMAuthorizationStatus { status }

    func startConnectionStatusUpdates() {
        connectionUpdatesStarted = true
    }

    func startUpdates(_ handler: @escaping @MainActor (HeadSample?, String?) -> Void) {
        startCount += 1
        self.handler = handler
    }

    func stopUpdates() {
        stopCount += 1
        handler = nil
    }

    func deliver(_ sample: HeadSample) {
        handler?(sample, nil)
    }

    func fail(_ message: String) {
        handler?(nil, message)
    }

    func connect() { onConnectionChange?(true) }
    func disconnect() { onConnectionChange?(false) }
}

/// Fake AirPods on a physical head, wired to a real `MotionHub`: moves the
/// hub's clock and the samples' timestamps together, 25 samples a second.
final class AirPodsSession {
    let headphones: FakeHeadphones
    let clock = TestClock()
    let hub: MotionHub
    private(set) var sampleTime: TimeInterval = 50_000

    init(status: CMAuthorizationStatus = .authorized, available: Bool = true) {
        headphones = FakeHeadphones(available: available, status: status)
        let clock = clock
        hub = MotionHub(source: headphones, now: { clock.now })
    }

    /// Holds the head still for `seconds`, streaming as AirPods would.
    func hold(noseDown: Double = 0, rightEarDown: Double = 0, seconds: Double, sensor: HeadSample.Sensor = .left) {
        let step = 0.04
        var elapsed = 0.0
        while elapsed < seconds {
            clock.advance(step)
            sampleTime += step
            elapsed += step
            headphones.deliver(PhysicalHead.sample(noseDown: noseDown, rightEarDown: rightEarDown, at: sampleTime, sensor: sensor))
        }
    }

    /// Stops any streaming so the hub's watchdog timer ends with the test.
    func end() {
        for demand in MotionHub.Demand.allCases {
            hub.setDemand(demand, active: false)
        }
    }
}

// MARK: - Fake Core Motion objects

nonisolated final class FakeAttitude: CMAttitude, @unchecked Sendable {
    private let angles: SIMD3<Double>

    init(pitch: Double, roll: Double, yaw: Double) {
        angles = SIMD3(pitch, roll, yaw)
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    override var pitch: Double { angles.x }
    override var roll: Double { angles.y }
    override var yaw: Double { angles.z }
}

nonisolated final class FakeDeviceMotion: CMDeviceMotion, @unchecked Sendable {
    private let fakeTimestamp: TimeInterval
    private let fakeAttitude: FakeAttitude
    private let fakeGravity: CMAcceleration
    private let fakeRotationRate: CMRotationRate
    private let fakeLocation: CMDeviceMotion.SensorLocation

    init(
        timestamp: TimeInterval,
        pitch: Double,
        roll: Double,
        yaw: Double,
        rotationRate: CMRotationRate = CMRotationRate(x: 0, y: 0, z: 0),
        location: CMDeviceMotion.SensorLocation
    ) {
        fakeTimestamp = timestamp
        fakeAttitude = FakeAttitude(pitch: pitch, roll: roll, yaw: yaw)
        let g = CoreMotionModel.gravity(pitch: pitch, roll: roll, yaw: yaw)
        fakeGravity = CMAcceleration(x: g.x, y: g.y, z: g.z)
        fakeRotationRate = rotationRate
        fakeLocation = location
        super.init()
    }

    required init?(coder: NSCoder) { nil }

    override var timestamp: TimeInterval { fakeTimestamp }
    override var attitude: CMAttitude { fakeAttitude }
    override var gravity: CMAcceleration { fakeGravity }
    override var rotationRate: CMRotationRate { fakeRotationRate }
    override var sensorLocation: CMDeviceMotion.SensorLocation { fakeLocation }
}
