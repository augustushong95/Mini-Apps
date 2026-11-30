import CoreMotion
import Foundation

/// One headphone motion reading, copied out of `CMDeviceMotion` the moment it
/// arrives so it can cross isolation boundaries (`CMDeviceMotion` isn't Sendable).
///
/// Posture uses gravity only: it's absolute, so it survives the yaw re-centre
/// that happens when Spatial Audio playback starts. Raw samples are never
/// stored or logged.
///
/// See `HeadFrame` for the axes and sign conventions.
nonisolated struct HeadSample: Sendable, Equatable {
    enum Sensor: Sendable, Equatable {
        case unknown, left, right
    }

    /// Seconds since boot, from Core Motion.
    var timestamp: TimeInterval
    /// Gravity in the headphone's frame, in g.
    var gravity: SIMD3<Double>
    /// Rotation rate in radians per second.
    var rotationRate: SIMD3<Double>
    /// Attitude from Core Motion as (pitch, roll, yaw), in radians. Yaw drifts
    /// and re-centres, so this is for diagnostics only.
    var attitude: SIMD3<Double>
    var sensor: Sensor

    /// Head pitch from gravity, in degrees: negative is looking down,
    /// positive is looking up. Equals Core Motion's `attitude.pitch`.
    var gravityPitch: Double {
        HeadFrame.pitch(fromGravity: gravity)
    }

    /// Head roll from gravity, in degrees: positive is tilting toward the
    /// right shoulder. Equals Core Motion's `attitude.roll`.
    var gravityRoll: Double {
        HeadFrame.roll(fromGravity: gravity)
    }
}

extension HeadSample {
    nonisolated init(_ motion: CMDeviceMotion) {
        timestamp = motion.timestamp
        gravity = SIMD3(motion.gravity.x, motion.gravity.y, motion.gravity.z)
        rotationRate = SIMD3(motion.rotationRate.x, motion.rotationRate.y, motion.rotationRate.z)
        attitude = SIMD3(motion.attitude.pitch, motion.attitude.roll, motion.attitude.yaw)
        sensor = switch motion.sensorLocation {
        case .headphoneLeft: .left
        case .headphoneRight: .right
        default: .unknown
        }
    }
}

extension HeadSample {
    /// The sample real headphones report for a head held at `pitch` and
    /// `roll` degrees (negative pitch looks down, positive roll tilts right),
    /// for tests, previews and the debug posture simulator.
    nonisolated static func synthetic(
        pitch: Double,
        roll: Double,
        yaw: Double = 0,
        timestamp: TimeInterval,
        sensor: Sensor = .left
    ) -> HeadSample {
        let p = pitch * .pi / 180
        let r = roll * .pi / 180
        return HeadSample(
            timestamp: timestamp,
            gravity: HeadFrame.gravity(pitch: p, roll: r),
            rotationRate: .zero,
            attitude: SIMD3(p, r, yaw * .pi / 180),
            sensor: sensor
        )
    }
}

/// The headphone's axes, as Core Motion reports them for AirPods:
///
/// - x points toward the right ear,
/// - y points forward, out of the face,
/// - z points up, out of the crown.
///
/// Core Motion composes attitude as `Rz(yaw) · Rx(pitch) · Ry(roll)`, so pitch
/// is a nod (positive raises the chin) and roll is a sideways tilt (positive
/// lowers the right ear). Gravity is the world's "down" seen from the
/// headphones, which works out to
///
///     gravity = (cos pitch · sin roll, −sin pitch, −cos pitch · cos roll)
///
/// Looking down therefore makes `gravity.y` positive. That matches the frame
/// AirPods report on real devices and the convention other AirPods apps use
/// (`attitude.pitch` negative when looking down, `attitude.roll` positive
/// toward the right shoulder). `HeadFrameTests` checks these formulas against
/// a full rotation-matrix model.
nonisolated enum HeadFrame {
    /// Gravity, in g, for a head at the given pitch and roll in radians.
    static func gravity(pitch: Double, roll: Double) -> SIMD3<Double> {
        SIMD3(cos(pitch) * sin(roll), -sin(pitch), -cos(pitch) * cos(roll))
    }

    /// Pitch in degrees. Exact for any roll, and unaffected by gravity's
    /// length (it's normalised first).
    static func pitch(fromGravity g: SIMD3<Double>) -> Double {
        let length = (g * g).sum().squareRoot()
        guard length > 0.1 else { return 0 }
        return degrees(asin(min(1, max(-1, -g.y / length))))
    }

    /// Roll in degrees. Exact for any pitch short of straight up or down.
    static func roll(fromGravity g: SIMD3<Double>) -> Double {
        guard abs(g.x) + abs(g.z) > 1e-9 else { return 0 }
        return degrees(atan2(g.x, -g.z))
    }
}

nonisolated func degrees(_ radians: Double) -> Double {
    radians * 180 / .pi
}
