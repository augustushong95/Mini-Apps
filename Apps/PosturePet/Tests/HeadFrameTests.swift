import CoreMotion
import Foundation
import simd
import Testing
@testable import PosturePet

/// The AirPods axes and signs. These decide whether a real slump reads as a
/// slump, so they're checked three ways: against a physical head model,
/// against Core Motion's own rotation model, and through Core Motion's
/// `CMDeviceMotion` type itself.
struct HeadFrameTests {
    private let angles: [Double] = [-80, -55, -30, -12, -3, 0, 4, 18, 40, 62, 80]

    // MARK: Physical head

    @Test func lookingDownIsNegativePitch() {
        for down in [3.0, 10, 20, 26, 45] {
            let gravity = PhysicalHead.gravity(noseDown: down)
            #expect(gravity.y > 0, "Nose down: the nose axis points partly at the floor")
            #expect(abs(HeadFrame.pitch(fromGravity: gravity) - -down) < 1e-9)
        }
    }

    @Test func lookingUpIsPositivePitch() {
        for up in [3.0, 15, 30] {
            let gravity = PhysicalHead.gravity(noseDown: -up)
            #expect(gravity.y < 0)
            #expect(abs(HeadFrame.pitch(fromGravity: gravity) - up) < 1e-9)
        }
    }

    @Test func tiltingTowardTheRightShoulderIsPositiveRoll() {
        for tilt in [4.0, 14, 30] {
            let right = PhysicalHead.gravity(rightEarDown: tilt)
            #expect(right.x > 0, "Right ear down: the right-ear axis points partly at the floor")
            #expect(abs(HeadFrame.roll(fromGravity: right) - tilt) < 1e-9)

            let left = PhysicalHead.gravity(rightEarDown: -tilt)
            #expect(abs(HeadFrame.roll(fromGravity: left) - -tilt) < 1e-9)
        }
    }

    @Test func aLevelHeadReadsZero() {
        let gravity = PhysicalHead.gravity()
        #expect(abs(gravity.z - -1) < 1e-12)
        #expect(abs(HeadFrame.pitch(fromGravity: gravity)) < 1e-9)
        #expect(abs(HeadFrame.roll(fromGravity: gravity)) < 1e-9)
    }

    @Test func turningTheHeadChangesNothing() {
        for turn in [-90.0, -30, 45, 170] {
            let turned = PhysicalHead.gravity(noseDown: 20, rightEarDown: 10, turnLeft: turn)
            let straight = PhysicalHead.gravity(noseDown: 20, rightEarDown: 10)
            #expect(simd_distance(turned, straight) < 1e-12)
        }
    }

    @Test func pitchIsExactEvenWhileTilted() {
        // A slump with the head also tilted must read the same slump.
        for tilt in [-35.0, -15, 15, 35] {
            for down in [10.0, 20, 30] {
                let gravity = PhysicalHead.gravity(noseDown: down, rightEarDown: tilt)
                #expect(abs(HeadFrame.pitch(fromGravity: gravity) - -down) < 1e-9)
                #expect(abs(HeadFrame.roll(fromGravity: gravity) - tilt) < 1e-9)
            }
        }
    }

    @Test func gravityLengthDoesNotMatter() {
        // Real gravity readings are close to, not exactly, 1 g.
        let gravity = PhysicalHead.gravity(noseDown: 22, rightEarDown: 8)
        for scale in [0.93, 0.98, 1.04, 1.1] {
            #expect(abs(HeadFrame.pitch(fromGravity: gravity * scale) - -22) < 1e-9)
            #expect(abs(HeadFrame.roll(fromGravity: gravity * scale) - 8) < 1e-9)
        }
    }

    @Test func impossibleReadingsGiveZeroNotNaN() {
        for gravity in [SIMD3<Double>.zero, SIMD3(0, 0.01, 0), SIMD3(0, -1, 0), SIMD3(0, 1, 0)] {
            let pitch = HeadFrame.pitch(fromGravity: gravity)
            let roll = HeadFrame.roll(fromGravity: gravity)
            #expect(pitch.isFinite && roll.isFinite)
        }
        #expect(HeadFrame.pitch(fromGravity: .zero) == 0)
        #expect(HeadFrame.roll(fromGravity: SIMD3(0, 1, 0)) == 0)
        // Over-long readings can't push asin out of range.
        #expect(HeadFrame.pitch(fromGravity: SIMD3(0, 5, 0)) == -90)
    }

    // MARK: Core Motion's model

    @Test func gravityMatchesCoreMotionsRotationModel() {
        for pitch in angles {
            for roll in angles {
                for yaw in [-120.0, 0, 75] {
                    let p = pitch * .pi / 180, r = roll * .pi / 180, y = yaw * .pi / 180
                    let model = CoreMotionModel.gravity(pitch: p, roll: r, yaw: y)
                    #expect(simd_distance(model, HeadFrame.gravity(pitch: p, roll: r)) < 1e-12)
                }
            }
        }
    }

    @Test func anglesFromGravityEqualCoreMotionsAttitude() {
        // So "pitch" here means exactly what Core Motion's attitude.pitch
        // means: the value other AirPods apps read, negative looking down.
        for pitch in angles {
            for roll in angles {
                let gravity = CoreMotionModel.gravity(pitch: pitch * .pi / 180, roll: roll * .pi / 180, yaw: 0.4)
                #expect(abs(HeadFrame.pitch(fromGravity: gravity) - pitch) < 1e-9)
                #expect(abs(HeadFrame.roll(fromGravity: gravity) - roll) < 1e-9)
            }
        }
    }

    @Test func physicalHeadAndCoreMotionAgree() {
        // Nose down is negative Core Motion pitch; right ear down is positive roll.
        for down in [-30.0, 0, 20] {
            for tilt in [-20.0, 0, 25] {
                let physical = PhysicalHead.gravity(noseDown: down, rightEarDown: tilt)
                let model = CoreMotionModel.gravity(pitch: -down * .pi / 180, roll: tilt * .pi / 180, yaw: 0)
                #expect(simd_distance(physical, model) < 1e-12)
            }
        }
    }

    // MARK: Samples

    @Test func simulatedSamplesAreWhatRealAirPodsSend() {
        // Every simulated test (engine, games, demo) builds samples this way,
        // so they must match the physical head, not just the formulas.
        for pitch in [-26.0, -10, 0, 12] {
            for roll in [-14.0, 0, 14] {
                let synthetic = HeadSample.synthetic(pitch: pitch, roll: roll, timestamp: 0)
                let physical = PhysicalHead.gravity(noseDown: -pitch, rightEarDown: roll)
                #expect(simd_distance(synthetic.gravity, physical) < 1e-12)
                #expect(abs(synthetic.gravityPitch - pitch) < 1e-9)
                #expect(abs(synthetic.gravityRoll - roll) < 1e-9)
            }
        }
    }

    @Test func coreMotionReadingsAreCopiedFieldByField() {
        let pitch = -0.35, roll = 0.12, yaw = 1.1
        let motion = FakeDeviceMotion(
            timestamp: 1234.5,
            pitch: pitch, roll: roll, yaw: yaw,
            rotationRate: CMRotationRate(x: 0.1, y: -0.2, z: 0.3),
            location: .headphoneRight
        )
        let sample = HeadSample(motion)

        #expect(sample.timestamp == 1234.5)
        #expect(sample.gravity == SIMD3(motion.gravity.x, motion.gravity.y, motion.gravity.z))
        #expect(sample.attitude == SIMD3(pitch, roll, yaw), "Stored as (pitch, roll, yaw)")
        #expect(sample.rotationRate == SIMD3(0.1, -0.2, 0.3))
        #expect(sample.sensor == .right)
        // Gravity-derived angles agree with Core Motion's own attitude.
        #expect(abs(sample.gravityPitch - degrees(pitch)) < 1e-9)
        #expect(abs(sample.gravityRoll - degrees(roll)) < 1e-9)
    }

    @Test func sensorLocationsMapToBuds() {
        let cases: [(CMDeviceMotion.SensorLocation, HeadSample.Sensor)] = [
            (.headphoneLeft, .left), (.headphoneRight, .right), (.default, .unknown),
        ]
        for (location, sensor) in cases {
            let motion = FakeDeviceMotion(timestamp: 0, pitch: 0, roll: 0, yaw: 0, location: location)
            #expect(HeadSample(motion).sensor == sensor)
        }
    }

    // MARK: What the signs drive

    @Test func lookingDownLongEnoughIsASlumpLookingUpNeverIs() {
        let baseline = PostureBaseline(pitch: 0, roll: 0, capturedAt: .now)
        var down = PostureClassifier(baseline: baseline, sensitivity: .normal)
        var up = PostureClassifier(baseline: baseline, sensitivity: .normal)
        var time = 0.0
        var upEverSlumped = false
        while time < 130 {
            down.update(PhysicalHead.sample(noseDown: 26, at: time))
            up.update(PhysicalHead.sample(noseDown: -26, at: time))
            upEverSlumped = upEverSlumped || up.reading.state == .slouching
            time += 0.04
        }
        #expect(down.reading.state == .slouching)
        #expect(down.reading.pitch < -25)
        #expect(down.reading.mirror?.uprightness ?? 1 < 0.1, "Mochi squashes")
        #expect(!upEverSlumped)
        #expect(up.reading.state == .upright)
    }

    @Test func aRealTiltLeansMochiTheSameWay() {
        var c = PostureClassifier(baseline: PostureBaseline(pitch: 0, roll: 0, capturedAt: .now), sensitivity: .normal)
        for step in 0..<100 {
            c.update(PhysicalHead.sample(rightEarDown: 14, at: Double(step) * 0.04))
        }
        #expect(c.reading.state == .upright)
        #expect(c.reading.mirror?.tilt ?? 0 > 12)
    }

    @Test func gameControlsFollowTheHead() {
        let range = MotionRange.default
        var mapper = HeadInputMapper(neutralPitch: 0, neutralRoll: 0, range: range)

        let lookUp = PhysicalHead.sample(noseDown: -range.up, at: 0)
        #expect(mapper.map(pitch: lookUp.gravityPitch, roll: lookUp.gravityRoll).lift == 1)

        let tiltRight = PhysicalHead.sample(rightEarDown: range.right, at: 0)
        #expect(mapper.map(pitch: tiltRight.gravityPitch, roll: tiltRight.gravityRoll).steer == 1)

        let tiltLeft = PhysicalHead.sample(rightEarDown: -range.left, at: 0)
        #expect(mapper.map(pitch: tiltLeft.gravityPitch, roll: tiltLeft.gravityRoll).steer == -1)

        let nod = PhysicalHead.sample(noseDown: range.down, at: 0)
        #expect(mapper.map(pitch: nod.gravityPitch, roll: nod.gravityRoll).hop, "A nod down hops")
    }

    #if DEBUG
    @Test func sensorLabConfirmsTheseSigns() {
        let level = PhysicalHead.sample(at: 0)
        let down = PhysicalHead.sample(noseDown: 20, at: 1)
        let right = PhysicalHead.sample(rightEarDown: 15, at: 2)
        typealias Check = SensorLabRecorder.AxisCheck
        #expect(Check(change: level.gravityPitch - down.gravityPitch) == .confirmed)
        #expect(Check(change: right.gravityRoll - level.gravityRoll) == .confirmed)
        #expect(Check(change: down.gravityPitch - level.gravityPitch) == .flipped)
        #expect(Check(change: 2) == .tooSmall)
    }
    #endif
}
